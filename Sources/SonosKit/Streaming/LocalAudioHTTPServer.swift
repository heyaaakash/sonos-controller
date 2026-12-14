import Foundation
import Network
import AppKit

/// Local HTTP server serving live 48 kHz WAV audio and artwork over Wi-Fi to Sonos speakers.
public actor LocalAudioHTTPServer {
    private var listener: NWListener?
    private var boundPort: UInt16 = 0
    private let hub: AudioBroadcastHub
    private var activeClients: [UUID: NWConnection] = [:]
    private var hostedFiles: [String: URL] = [:]
    private var dynamicArtworkData: Data?
    private var logHandler: (@Sendable (DiagnosticEvent) -> Void)?
    private lazy var artworkPNGData: Data = Self.generateStreamArtworkPNG()

    public init(hub: AudioBroadcastHub) {
        self.hub = hub
    }

    public func setLogHandler(_ handler: (@Sendable (DiagnosticEvent) -> Void)?) {
        self.logHandler = handler
    }

    public func start() async throws -> UInt16 {
        if listener != nil, boundPort != 0 { return boundPort }

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        let newListener = try NWListener(using: params, on: .any)
        let queue = DispatchQueue(label: "sonos.http.audio")

        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            final class Box: @unchecked Sendable { var resumed = false }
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
                Task { await self?.handleConnection(connection) }
            }

            newListener.start(queue: queue)
        }

        self.listener = newListener
        self.boundPort = port
        logHandler?(DiagnosticEvent(category: "Stream", message: "HTTP WAV streamer listening on port \(port)"))
        return port
    }

    public func setDynamicArtwork(_ data: Data?) {
        self.dynamicArtworkData = data
    }

    public func registerLocalFile(_ fileURL: URL) async throws -> (path: String, mimeType: String) {
        _ = try await start()
        let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)
        let ext = fileURL.pathExtension.lowercased()
        let safeExt = ext.isEmpty ? "mp3" : ext
        let path = "/files/\(token).\(safeExt)"
        hostedFiles[path] = fileURL
        return (path, Self.mimeType(forExtension: safeExt))
    }

    public func stop() {
        for (subID, conn) in activeClients {
            hub.unsubscribe(subID)
            conn.cancel()
        }
        activeClients.removeAll()
        listener?.cancel()
        listener = nil
        boundPort = 0
    }

    public func activeClientCount() -> Int {
        activeClients.count
    }

    private func handleConnection(_ connection: NWConnection) {
        let queue = DispatchQueue(label: "sonos.http.client")
        connection.start(queue: queue)

        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, error in
            guard let self, error == nil, let data,
                  let requestText = String(data: data, encoding: .utf8) else {
                connection.cancel()
                return
            }

            let firstLine = requestText.components(separatedBy: "\r\n").first ?? ""
            let parts = firstLine.split(separator: " ")
            guard parts.count >= 2 else {
                connection.cancel()
                return
            }
            let method = String(parts[0]).uppercased()
            let path = String(parts[1])
            let rangeHeader = requestText
                .components(separatedBy: "\r\n")
                .first(where: { $0.lowercased().hasPrefix("range:") })?
                .dropFirst("range:".count)
                .trimmingCharacters(in: .whitespaces)

            Task {
                await self.routeRequest(method: method, path: path, rangeHeader: rangeHeader, connection: connection)
            }
        }
    }

    private func routeRequest(method: String, path: String, rangeHeader: String?, connection: NWConnection) {
        if path.hasPrefix("/files/"), let fileURL = hostedFiles[path] {
            serveLocalFile(fileURL, method: method, rangeHeader: rangeHeader, connection: connection)
            return
        }

        if path.hasPrefix("/artwork.png") || path.hasPrefix("/artwork.jpg") {
            let imgData = dynamicArtworkData ?? artworkPNGData
            let contentType = dynamicArtworkData != nil ? "image/jpeg" : "image/png"
            let headers = [
                "HTTP/1.1 200 OK",
                "Content-Type: \(contentType)",
                "Content-Length: \(imgData.count)",
                "Cache-Control: no-cache, no-store",
                "Connection: close",
                "",
                ""
            ].joined(separator: "\r\n")
            var payload = Data(headers.utf8)
            if method != "HEAD" { payload.append(imgData) }
            connection.send(content: payload, completion: .contentProcessed { _ in
                connection.cancel()
            })
            return
        }

        if path.hasPrefix("/stream.wav") {
            let bitDepth = hub.currentBitDepth()
            let wavHeader = WAVStreamBuilder.makeStreamingHeader(
                sampleRate: 48_000,
                channels: 2,
                bitsPerSample: UInt16(bitDepth.rawValue)
            )
            let headers = [
                "HTTP/1.1 200 OK",
                "Content-Type: audio/wav",
                "Accept-Ranges: none",
                "Cache-Control: no-store, no-cache",
                "transferMode.dlna.org: Streaming",
                "contentFeatures.dlna.org: DLNA.ORG_PN=LPCM;DLNA.ORG_OP=00;DLNA.ORG_CI=0",
                "Connection: close",
                "",
                ""
            ].joined(separator: "\r\n")

            if method == "HEAD" {
                connection.send(content: Data(headers.utf8), completion: .contentProcessed { _ in
                    connection.cancel()
                })
                return
            }

            var initial = Data(headers.utf8)
            initial.append(wavHeader)

            logHandler?(DiagnosticEvent(category: "Stream", message: "Sonos speaker connected to /stream.wav (\(bitDepth.rawValue)-bit)"))

            let sendQueue = DispatchQueue(label: "sonos.http.stream.\(UUID().uuidString)")
            final class TokenBox: @unchecked Sendable { var id: UUID? }
            let tokenBox = TokenBox()
            let token = hub.subscribe { [weak self] chunk in
                let server = self
                sendQueue.async {
                    connection.send(content: chunk, completion: .contentProcessed { sendError in
                        if sendError != nil, let activeID = tokenBox.id {
                            Task { await server?.disconnectClient(subID: activeID) }
                        }
                    })
                }
            }
            tokenBox.id = token
            activeClients[token] = connection

            connection.stateUpdateHandler = { [weak self] state in
                switch state {
                case .failed, .cancelled:
                    Task { await self?.disconnectClient(subID: token) }
                default:
                    break
                }
            }

            let initialPayload = initial
            let server = self
            sendQueue.async {
                connection.send(content: initialPayload, completion: .contentProcessed { sendError in
                    if sendError != nil {
                        Task { await server.disconnectClient(subID: token) }
                    }
                })
            }
            return
        }

        let notFound = Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
        connection.send(content: notFound, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func disconnectClient(subID: UUID) {
        hub.unsubscribe(subID)
        if let conn = activeClients.removeValue(forKey: subID) {
            conn.cancel()
        }
    }

    private func serveLocalFile(_ fileURL: URL, method: String, rangeHeader: String?, connection: NWConnection) {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let totalSize = (attrs[.size] as? NSNumber)?.int64Value, totalSize > 0,
              let handle = try? FileHandle(forReadingFrom: fileURL) else {
            let notFound = Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
            connection.send(content: notFound, completion: .contentProcessed { _ in connection.cancel() })
            return
        }

        let mime = Self.mimeType(forExtension: fileURL.pathExtension.lowercased())
        var start: Int64 = 0
        var end: Int64 = totalSize - 1
        var isPartial = false

        if let rangeHeader, rangeHeader.lowercased().hasPrefix("bytes=") {
            let spec = rangeHeader.dropFirst("bytes=".count)
            let bounds = spec.split(separator: "-", omittingEmptySubsequences: false)
            if bounds.count == 2 {
                if let s = Int64(bounds[0]) {
                    start = min(max(0, s), totalSize - 1)
                    isPartial = true
                }
                if !bounds[1].isEmpty, let e = Int64(bounds[1]) {
                    end = min(max(start, e), totalSize - 1)
                }
            }
        }

        let contentLength = max(0, end - start + 1)
        var headerLines = [
            isPartial ? "HTTP/1.1 206 Partial Content" : "HTTP/1.1 200 OK",
            "Content-Type: \(mime)",
            "Accept-Ranges: bytes",
            "Content-Length: \(contentLength)",
            "Connection: close"
        ]
        if isPartial {
            headerLines.append("Content-Range: bytes \(start)-\(end)/\(totalSize)")
        }
        headerLines.append("")
        headerLines.append("")

        let headerData = Data(headerLines.joined(separator: "\r\n").utf8)
        if method == "HEAD" {
            try? handle.close()
            connection.send(content: headerData, completion: .contentProcessed { _ in connection.cancel() })
            return
        }

        logHandler?(DiagnosticEvent(category: "Stream", message: "Serving local file: \(fileURL.lastPathComponent) (\(contentLength) bytes)"))
        let startOffset = start
        let sendQueue = DispatchQueue(label: "sonos.file.stream.\(UUID().uuidString)")
        sendQueue.async {
            connection.send(content: headerData, completion: .contentProcessed { err in
                if err != nil {
                    try? handle.close()
                    connection.cancel()
                    return
                }
                Self.pumpFileChunks(handle: handle, offset: startOffset, remaining: contentLength, connection: connection, queue: sendQueue)
            })
        }
    }

    private static func pumpFileChunks(
        handle: FileHandle,
        offset: Int64,
        remaining: Int64,
        connection: NWConnection,
        queue: DispatchQueue
    ) {
        if remaining <= 0 {
            try? handle.close()
            connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                connection.cancel()
            })
            return
        }

        do {
            try handle.seek(toOffset: UInt64(offset))
            let chunkSize = Int(min(131_072, remaining))
            let chunk = try handle.read(upToCount: chunkSize) ?? Data()
            if chunk.isEmpty {
                try? handle.close()
                connection.cancel()
                return
            }
            connection.send(content: chunk, completion: .contentProcessed { err in
                if err != nil {
                    try? handle.close()
                    connection.cancel()
                    return
                }
                queue.async {
                    pumpFileChunks(
                        handle: handle,
                        offset: offset + Int64(chunk.count),
                        remaining: remaining - Int64(chunk.count),
                        connection: connection,
                        queue: queue
                    )
                }
            })
        } catch {
            try? handle.close()
            connection.cancel()
        }
    }

    public static func mimeType(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "mp3": return "audio/mpeg"
        case "flac": return "audio/flac"
        case "wav": return "audio/wav"
        case "m4a", "mp4": return "audio/mp4"
        case "aac": return "audio/aac"
        case "aiff", "aif": return "audio/aiff"
        case "ogg", "opus": return "audio/ogg"
        default: return "application/octet-stream"
        }
    }

    private static func generateStreamArtworkPNG() -> Data {
        let size = NSSize(width: 512, height: 512)
        let image = NSImage(size: size)
        image.lockFocus()
        let rect = NSRect(origin: .zero, size: size)
        let gradient = NSGradient(colors: [
            NSColor(calibratedRed: 0.11, green: 0.15, blue: 0.28, alpha: 1.0),
            NSColor(calibratedRed: 0.22, green: 0.42, blue: 0.85, alpha: 1.0)
        ])
        gradient?.draw(in: rect, angle: -45)

        if let symbol = NSImage(systemSymbolName: "hifispeaker.2.fill", accessibilityDescription: nil) {
            let config = NSImage.SymbolConfiguration(pointSize: 220, weight: .semibold)
            let configured = symbol.withSymbolConfiguration(config) ?? symbol
            NSColor.white.withAlphaComponent(0.95).set()
            let symSize = configured.size
            let drawRect = NSRect(
                x: (size.width - symSize.width) / 2,
                y: (size.height - symSize.height) / 2,
                width: symSize.width,
                height: symSize.height
            )
            configured.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        }

        image.unlockFocus()

        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            return Data()
        }
        return png
    }
}

