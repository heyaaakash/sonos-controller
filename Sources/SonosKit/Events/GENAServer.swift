import Foundation
import Network

public enum GENAEvent: Sendable {
    case zoneGroupTopologyChanged(speakerUUID: String, zoneGroupStateXML: String)
    case avTransportChanged(speakerUUID: String, lastChangeXML: String)
    case renderingControlChanged(speakerUUID: String, lastChangeXML: String)
    case groupRenderingControlChanged(speakerUUID: String, tags: [String: String])
    case alarmClockChanged(speakerUUID: String)
}

/// Lightweight UPnP GENA HTTP listener receiving real-time NOTIFY callbacks from Sonos speakers.
public actor GENAServer {
    private var listener: NWListener?
    private var port: UInt16 = 0
    private var subscriptions: [String: SubscriptionRecord] = [:]
    private var eventHandler: (@Sendable (GENAEvent) -> Void)?
    private var logHandler: (@Sendable (DiagnosticEvent) -> Void)?
    private let session: URLSession

    private struct SubscriptionRecord: Sendable {
        let sid: String
        let speakerIP: String
        let speakerUUID: String
        let service: SonosServiceDescriptor
        var expiresAt: Date
    }

    public init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4.0
        self.session = URLSession(configuration: config)
    }

    public func setHandlers(
        onEvent: @escaping @Sendable (GENAEvent) -> Void,
        onLog: (@Sendable (DiagnosticEvent) -> Void)? = nil
    ) {
        self.eventHandler = onEvent
        self.logHandler = onLog
    }

    public func startIfNeeded() async throws -> UInt16 {
        if listener != nil, port != 0 { return port }

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        let newListener = try NWListener(using: params, on: .any)
        let queue = DispatchQueue(label: "sonos.gena.listener")

        let boundPort: UInt16 = try await withCheckedThrowingContinuation { continuation in
            final class Box: @unchecked Sendable {
                var resumed = false
            }
            let box = Box()

            newListener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if !box.resumed {
                        box.resumed = true
                        continuation.resume(returning: newListener.port?.rawValue ?? 0)
                    }
                case .failed(let error):
                    if !box.resumed {
                        box.resumed = true
                        continuation.resume(throwing: error)
                    }
                default:
                    break
                }
            }

            newListener.newConnectionHandler = { [weak self] connection in
                self?.handleIncomingConnection(connection)
            }
            newListener.start(queue: queue)
        }

        self.listener = newListener
        self.port = boundPort
        logHandler?(DiagnosticEvent(category: "GENA", message: "Listening for UPnP events on port \(boundPort)"))
        return boundPort
    }

    public func stop() async {
        for sub in subscriptions.values {
            await unsubscribe(sub)
        }
        subscriptions.removeAll()
        listener?.cancel()
        listener = nil
        port = 0
    }

    public func subscribe(speaker: SonosSpeaker, service: SonosServiceDescriptor) async {
        guard let listenPort = try? await startIfNeeded(),
              let localIP = NetworkInterfaces.bestLocalIP(forTargetIP: speaker.ip) else {
            return
        }

        let key = "\(speaker.uuid)|\(service.shortName)"
        if let existing = subscriptions[key], existing.expiresAt.timeIntervalSinceNow > 120 {
            return
        }

        let callbackURL = "http://\(localIP):\(listenPort)/notify/\(speaker.uuid)/\(service.shortName)"
        let eventURL = speaker.baseURL.appendingPathComponent(service.eventPath.trimmingCharacters(in: CharacterSet(charactersIn: "/")))

        var request = URLRequest(url: eventURL)
        request.httpMethod = "SUBSCRIBE"
        request.setValue("<\(callbackURL)>", forHTTPHeaderField: "CALLBACK")
        request.setValue("upnp:event", forHTTPHeaderField: "NT")
        request.setValue("Second-1800", forHTTPHeaderField: "TIMEOUT")

        do {
            let (_, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let sid = http.value(forHTTPHeaderField: "SID") else {
                return
            }
            subscriptions[key] = SubscriptionRecord(
                sid: sid,
                speakerIP: speaker.ip,
                speakerUUID: speaker.uuid,
                service: service,
                expiresAt: Date().addingTimeInterval(1800)
            )
            logHandler?(DiagnosticEvent(category: "GENA", message: "Subscribed \(speaker.roomName) \(service.shortName)"))
        } catch {
            // Silently tolerate; polling fallback keeps state fresh if firewall blocks inbound events.
        }
    }

    private func unsubscribe(_ sub: SubscriptionRecord) async {
        guard let url = URL(string: "http://\(sub.speakerIP):1400\(sub.service.eventPath)") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "UNSUBSCRIBE"
        req.setValue(sub.sid, forHTTPHeaderField: "SID")
        _ = try? await session.data(for: req)
    }

    private final class GENAAccumulator: @unchecked Sendable {
        var data = Data()
        var expectedTotalBytes: Int?
    }

    private nonisolated func handleIncomingConnection(_ connection: NWConnection) {
        let queue = DispatchQueue(label: "sonos.gena.conn")
        connection.start(queue: queue)
        receiveNextChunk(on: connection, acc: GENAAccumulator())
    }

    private nonisolated func receiveNextChunk(
        on connection: NWConnection,
        acc: GENAAccumulator
    ) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] chunk, _, isComplete, error in
            if let chunk {
                acc.data.append(chunk)
                if acc.expectedTotalBytes == nil,
                   let headerEnd = acc.data.range(of: Data("\r\n\r\n".utf8)),
                   let headerText = String(data: acc.data[..<headerEnd.lowerBound], encoding: .utf8) {
                    var contentLength = 0
                    for line in headerText.components(separatedBy: "\r\n") {
                        if line.lowercased().hasPrefix("content-length:") {
                            contentLength = Int(line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)) ?? 0
                        }
                    }
                    acc.expectedTotalBytes = headerEnd.upperBound + contentLength
                }
            }

            let readyToProcess: Bool = {
                if let expected = acc.expectedTotalBytes {
                    return acc.data.count >= expected
                }
                return isComplete || error != nil
            }()

            if readyToProcess {
                let payload = acc.data
                let okResp = Data("HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
                connection.send(content: okResp, completion: .contentProcessed { _ in
                    connection.cancel()
                })
                Task { await self?.processNotifyPayload(payload) }
            } else if !isComplete && error == nil {
                self?.receiveNextChunk(on: connection, acc: acc)
            } else {
                connection.cancel()
            }
        }
    }

    private func processNotifyPayload(_ data: Data) {
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)),
              let headerText = String(data: data[..<headerEnd.lowerBound], encoding: .utf8) else {
            return
        }
        let firstLine = headerText.components(separatedBy: "\r\n").first ?? ""
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2 else { return }
        let pathParts = parts[1].split(separator: "/").map(String.init)
        guard pathParts.count >= 3, pathParts[0] == "notify" else { return }

        let speakerUUID = pathParts[1]
        let serviceName = pathParts[2]
        let bodyData = data[headerEnd.upperBound...]
        let tags = XMLHelpers.parseFlatTags(from: bodyData)

        switch serviceName {
        case SonosServiceDescriptor.zoneGroupTopology.shortName:
            if let zgXML = tags["ZoneGroupState"] {
                eventHandler?(.zoneGroupTopologyChanged(speakerUUID: speakerUUID, zoneGroupStateXML: zgXML))
            }
        case SonosServiceDescriptor.avTransport.shortName:
            if let lastChange = tags["LastChange"] {
                eventHandler?(.avTransportChanged(speakerUUID: speakerUUID, lastChangeXML: lastChange))
            }
        case SonosServiceDescriptor.renderingControl.shortName:
            if let lastChange = tags["LastChange"] {
                eventHandler?(.renderingControlChanged(speakerUUID: speakerUUID, lastChangeXML: lastChange))
            }
        case SonosServiceDescriptor.groupRenderingControl.shortName:
            eventHandler?(.groupRenderingControlChanged(speakerUUID: speakerUUID, tags: tags))
        case SonosServiceDescriptor.alarmClock.shortName:
            eventHandler?(.alarmClockChanged(speakerUUID: speakerUUID))
        default:
            break
        }
    }
}

