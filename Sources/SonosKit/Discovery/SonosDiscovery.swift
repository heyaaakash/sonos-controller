import Foundation
import Network
import Darwin

/// Multi-method local Sonos discovery: SSDP multicast, Bonjour (_sonos._tcp), direct IP, and subnet scan.
public actor SonosDiscovery {
    private let serviceClient: SonosServiceClient
    private var logHandler: (@Sendable (DiagnosticEvent) -> Void)?

    public init(serviceClient: SonosServiceClient = SonosServiceClient()) {
        self.serviceClient = serviceClient
    }

    public func setLogHandler(_ handler: (@Sendable (DiagnosticEvent) -> Void)?) {
        self.logHandler = handler
    }

    /// Discovers Sonos speakers via SSDP + Bonjour concurrently, then resolves full ZoneGroupTopology.
    public func discover(timeoutSeconds: TimeInterval = 2.5, seedIPs: [String] = []) async -> (speakers: [SonosSpeaker], groups: [SonosGroup]) {
        var candidateIPs = Set(seedIPs.filter { !$0.isEmpty })

        async let ssdpLocations = runSSDP(timeoutSeconds: timeoutSeconds)
        async let bonjourIPs = runBonjourDiscovery(timeoutSeconds: min(timeoutSeconds, 2.0))

        let (locations, mdnsIPs) = await (ssdpLocations, bonjourIPs)
        for loc in locations {
            if let host = URL(string: loc)?.host {
                candidateIPs.insert(host)
            }
        }
        for ip in mdnsIPs {
            candidateIPs.insert(ip)
        }

        logHandler?(DiagnosticEvent(category: "Discovery", message: "Candidates: \(candidateIPs.sorted().joined(separator: ", "))"))
        return await resolveTopology(fromIPs: Array(candidateIPs))
    }

    /// Scans the active `/24` Wi-Fi subnet on TCP port 1400 as a fallback when multicast/SSDP is filtered.
    public func scanLocalSubnet() async -> (speakers: [SonosSpeaker], groups: [SonosGroup]) {
        guard let localIP = NetworkInterfaces.bestLocalIP(forTargetIP: nil) else {
            return ([], [])
        }
        let parts = localIP.split(separator: ".")
        guard parts.count == 4 else { return ([], []) }
        let prefix = "\(parts[0]).\(parts[1]).\(parts[2])"
        logHandler?(DiagnosticEvent(category: "Discovery", message: "Scanning \(prefix).1-254 on port 1400..."))

        var foundIPs: [String] = []
        await withTaskGroup(of: String?.self) { group in
            for host in 1...254 {
                let ip = "\(prefix).\(host)"
                if ip == localIP { continue }
                group.addTask {
                    await Self.probeSonosPort(ip: ip, port: 1400, timeout: 0.45) ? ip : nil
                }
            }
            for await hit in group {
                if let hit { foundIPs.append(hit) }
            }
        }
        logHandler?(DiagnosticEvent(category: "Discovery", message: "Subnet scan hits: \(foundIPs.joined(separator: ", "))"))
        return await resolveTopology(fromIPs: foundIPs)
    }

    /// Probes a single IP directly and resolves the whole Sonos household topology from it.
    public func probeIP(_ ip: String) async -> (speakers: [SonosSpeaker], groups: [SonosGroup]) {
        await resolveTopology(fromIPs: [ip])
    }

    private func resolveTopology(fromIPs ips: [String]) async -> (speakers: [SonosSpeaker], groups: [SonosGroup]) {
        var knownByUUID: [String: SonosSpeaker] = [:]

        await withTaskGroup(of: SonosSpeaker?.self) { group in
            for ip in ips {
                group.addTask { [serviceClient] in
                    guard let url = URL(string: "http://\(ip):1400/xml/device_description.xml") else { return nil }
                    guard let data = try? await serviceClient.soap.fetchData(url: url) else { return nil }
                    return XMLHelpers.parseDeviceDescription(data, ip: ip, port: 1400)
                }
            }
            for await speaker in group {
                if let speaker {
                    knownByUUID[speaker.uuid] = speaker
                }
            }
        }

        // Query ZoneGroupTopology from the first responsive speaker to discover all rooms in the household.
        var groups: [SonosGroup] = []
        for speaker in knownByUUID.values {
            if let topologyGroups = try? await serviceClient.getZoneGroups(from: speaker, knownSpeakers: knownByUUID),
               !topologyGroups.isEmpty {
                groups = topologyGroups
                break
            }
        }

        // Enrich any speakers discovered via topology that weren't in the initial SSDP reply.
        let topologySpeakers = groups.flatMap(\.members)
        let missingIPs = Set(topologySpeakers.map(\.ip)).subtracting(knownByUUID.values.map(\.ip))
        if !missingIPs.isEmpty {
            await withTaskGroup(of: SonosSpeaker?.self) { group in
                for ip in missingIPs {
                    group.addTask { [serviceClient] in
                        guard let url = URL(string: "http://\(ip):1400/xml/device_description.xml") else { return nil }
                        guard let data = try? await serviceClient.soap.fetchData(url: url) else { return nil }
                        return XMLHelpers.parseDeviceDescription(data, ip: ip, port: 1400)
                    }
                }
                for await speaker in group {
                    if let speaker {
                        knownByUUID[speaker.uuid] = speaker
                    }
                }
            }
            // Re-merge enriched device metadata into groups.
            groups = groups.map { grp in
                let mergedMembers = grp.members.map { member -> SonosSpeaker in
                    guard let rich = knownByUUID[member.uuid] else { return member }
                    var updated = member
                    updated.modelName = rich.modelName
                    updated.modelNumber = rich.modelNumber
                    updated.displayName = rich.displayName
                    updated.softwareVersion = rich.softwareVersion
                    updated.swGen = rich.swGen
                    updated.isSoundbar = rich.isSoundbar || member.htSatChanMapSet != nil
                    updated.supportsLineIn = rich.supportsLineIn
                    return updated
                }
                return SonosGroup(groupID: grp.groupID, coordinatorUUID: grp.coordinatorUUID, members: mergedMembers)
            }
        }

        let allSpeakers = groups.isEmpty ? Array(knownByUUID.values) : groups.flatMap(\.members)
        return (allSpeakers, groups)
    }

    // MARK: - SSDP M-SEARCH

    private func runSSDP(timeoutSeconds: TimeInterval) async -> Set<String> {
        let interfaces = NetworkInterfaces.activeIPv4Interfaces()
        let bindIPs = interfaces.isEmpty ? ["0.0.0.0"] : interfaces.map(\.address)

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                final class LocationSetBox: @unchecked Sendable {
                    var locations = Set<String>()
                    let lock = NSLock()
                }
                let box = LocationSetBox()
                let group = DispatchGroup()

                for localIP in bindIPs {
                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        let found = Self.sendSSDPSearch(localIP: localIP, timeoutSeconds: timeoutSeconds)
                        box.lock.lock()
                        box.locations.formUnion(found)
                        box.lock.unlock()
                        group.leave()
                    }
                }

                group.wait()
                continuation.resume(returning: box.locations)
            }
        }
    }

    private static func sendSSDPSearch(localIP: String, timeoutSeconds: TimeInterval) -> Set<String> {
        var foundLocations = Set<String>()
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return foundLocations }
        defer { close(fd) }

        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var ttl: UInt8 = 4
        setsockopt(fd, IPPROTO_IP, IP_MULTICAST_TTL, &ttl, socklen_t(MemoryLayout<UInt8>.size))

        var timeout = timeval(
            tv_sec: Int(timeoutSeconds),
            tv_usec: Int32((timeoutSeconds - Double(Int(timeoutSeconds))) * 1_000_000)
        )
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        if localIP != "0.0.0.0" {
            var ifaceAddr = in_addr()
            if inet_pton(AF_INET, localIP, &ifaceAddr) == 1 {
                setsockopt(fd, IPPROTO_IP, IP_MULTICAST_IF, &ifaceAddr, socklen_t(MemoryLayout<in_addr>.size))
            }
            var bindAddr = sockaddr_in()
            bindAddr.sin_family = sa_family_t(AF_INET)
            bindAddr.sin_port = 0
            bindAddr.sin_addr = ifaceAddr
            _ = withUnsafePointer(to: &bindAddr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }

        var destAddr = sockaddr_in()
        destAddr.sin_family = sa_family_t(AF_INET)
        destAddr.sin_port = UInt16(1900).bigEndian
        inet_pton(AF_INET, "239.255.255.250", &destAddr.sin_addr)

        let searchTargets = [
            "urn:schemas-upnp-org:device:ZonePlayer:1",
            "ssdp:all"
        ]
        for st in searchTargets {
            let payload = "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\nST: \(st)\r\n\r\n"
            let bytes = Array(payload.utf8)
            _ = bytes.withUnsafeBytes { buf in
                withUnsafePointer(to: &destAddr) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(fd, buf.baseAddress, buf.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
        }

        let deadline = Date().addingTimeInterval(timeoutSeconds)
        var buffer = [UInt8](repeating: 0, count: 4096)
        while Date() < deadline {
            let n = recv(fd, &buffer, buffer.count, 0)
            if n <= 0 { break }
            if let text = String(bytes: buffer[0..<n], encoding: .utf8),
               text.localizedCaseInsensitiveContains("ZonePlayer") || text.localizedCaseInsensitiveContains("Sonos") {
                for line in text.components(separatedBy: "\r\n") {
                    if line.lowercased().hasPrefix("location:") {
                        let loc = line.dropFirst("location:".count).trimmingCharacters(in: .whitespaces)
                        foundLocations.insert(loc)
                    }
                }
            }
        }

        return foundLocations
    }

    // MARK: - Bonjour (_sonos._tcp)

    private func runBonjourDiscovery(timeoutSeconds: TimeInterval) async -> Set<String> {
        await withCheckedContinuation { continuation in
            let browser = NWBrowser(for: .bonjour(type: "_sonos._tcp", domain: "local."), using: .tcp)
            let queue = DispatchQueue(label: "sonos.bonjour")
            final class State: @unchecked Sendable {
                var ips = Set<String>()
                var finished = false
                let lock = NSLock()
            }
            let state = State()

            browser.browseResultsChangedHandler = { results, _ in
                for result in results {
                    let conn = NWConnection(to: result.endpoint, using: .tcp)
                    conn.stateUpdateHandler = { connState in
                        if case .ready = connState,
                           let remote = conn.currentPath?.remoteEndpoint,
                           case .hostPort(let host, _) = remote {
                            let hostStr = "\(host)".split(separator: "%").first.map(String.init) ?? ""
                            if !hostStr.isEmpty && !hostStr.contains(":") {
                                state.lock.lock()
                                state.ips.insert(hostStr)
                                state.lock.unlock()
                            }
                            conn.cancel()
                        } else if case .failed = connState {
                            conn.cancel()
                        }
                    }
                    conn.start(queue: queue)
                }
            }
            browser.start(queue: queue)

            queue.asyncAfter(deadline: .now() + timeoutSeconds) {
                browser.cancel()
                state.lock.lock()
                let ips = state.ips
                let already = state.finished
                state.finished = true
                state.lock.unlock()
                if !already {
                    continuation.resume(returning: ips)
                }
            }
        }
    }

    private static func probeSonosPort(ip: String, port: UInt16, timeout: TimeInterval) async -> Bool {
        await withCheckedContinuation { continuation in
            let fd = socket(AF_INET, SOCK_STREAM, 0)
            guard fd >= 0 else {
                continuation.resume(returning: false)
                return
            }
            let flags = fcntl(fd, F_GETFL, 0)
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)

            var addr = sockaddr_in()
            addr.sin_family = sa_family_t(AF_INET)
            addr.sin_port = port.bigEndian
            inet_pton(AF_INET, ip, &addr.sin_addr)

            let res = withUnsafePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            if res == 0 {
                close(fd)
                continuation.resume(returning: true)
                return
            }
            if errno != EINPROGRESS {
                close(fd)
                continuation.resume(returning: false)
                return
            }

            DispatchQueue.global(qos: .utility).async {
                var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                let ready = poll(&pfd, 1, Int32(timeout * 1000))
                var ok = false
                if ready > 0 && (pfd.revents & Int16(POLLOUT)) != 0 {
                    var err: Int32 = 0
                    var len = socklen_t(MemoryLayout<Int32>.size)
                    if getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &len) == 0 && err == 0 {
                        ok = true
                    }
                }
                close(fd)
                continuation.resume(returning: ok)
            }
        }
    }
}

