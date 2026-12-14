import Foundation
import Darwin

public struct LocalIPv4Interface: Sendable, Hashable {
    public let name: String
    public let address: String
    public let netmask: String

    public init(name: String, address: String, netmask: String) {
        self.name = name
        self.address = address
        self.netmask = netmask
    }

    public var isWiFiOrEthernet: Bool {
        name.hasPrefix("en")
    }
}

public enum NetworkInterfaces {
    /// Returns active non-loopback IPv4 interfaces, prioritizing `en0` / `en*`.
    public static func activeIPv4Interfaces() -> [LocalIPv4Interface] {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else {
            return []
        }
        defer { freeifaddrs(ifaddr) }

        var results: [LocalIPv4Interface] = []
        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isRunning = (flags & IFF_RUNNING) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0

            if isUp && isRunning && !isLoopback,
               let addr = current.pointee.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: current.pointee.ifa_name)
                var ipBuffer = [UInt8](repeating: 0, count: Int(INET_ADDRSTRLEN))
                var addrIn = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
                inet_ntop(AF_INET, &addrIn, &ipBuffer, socklen_t(INET_ADDRSTRLEN))
                let ipString = String(decoding: ipBuffer.prefix(while: { $0 != 0 }), as: UTF8.self)

                var maskString = "255.255.255.0"
                if let netmask = current.pointee.ifa_netmask {
                    var maskBuffer = [UInt8](repeating: 0, count: Int(INET_ADDRSTRLEN))
                    var maskIn = netmask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
                    inet_ntop(AF_INET, &maskIn, &maskBuffer, socklen_t(INET_ADDRSTRLEN))
                    maskString = String(decoding: maskBuffer.prefix(while: { $0 != 0 }), as: UTF8.self)
                }

                if !ipString.hasPrefix("169.254.") {
                    results.append(LocalIPv4Interface(name: name, address: ipString, netmask: maskString))
                }
            }
            ptr = current.pointee.ifa_next
        }

        return results.sorted { lhs, rhs in
            if lhs.name == "en0" && rhs.name != "en0" { return true }
            if rhs.name == "en0" && lhs.name != "en0" { return false }
            if lhs.isWiFiOrEthernet != rhs.isWiFiOrEthernet { return lhs.isWiFiOrEthernet }
            return lhs.name < rhs.name
        }
    }

    /// Picks the best local IPv4 address on the same subnet as `targetIP`, or the primary Wi-Fi IPv4.
    public static func bestLocalIP(forTargetIP targetIP: String?) -> String? {
        let interfaces = activeIPv4Interfaces()
        if let targetIP {
            let targetPrefix = targetIP.split(separator: ".").prefix(3).joined(separator: ".")
            if let sameSubnet = interfaces.first(where: { $0.address.hasPrefix(targetPrefix + ".") }) {
                return sameSubnet.address
            }
        }
        return interfaces.first?.address
    }
}

