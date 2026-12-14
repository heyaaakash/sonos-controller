import Foundation

/// Thread-safe async SOAP 1.1 client for Sonos UPnP control endpoints on port 1400.
public actor SOAPClient {
    private let session: URLSession
    private var logHandler: (@Sendable (DiagnosticEvent) -> Void)?

    public init(timeout: TimeInterval = 6.0) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout + 2
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)
    }

    public func setLogHandler(_ handler: (@Sendable (DiagnosticEvent) -> Void)?) {
        self.logHandler = handler
    }

    public func invoke(
        speaker: SonosSpeaker,
        service: SonosServiceDescriptor,
        action: String,
        arguments: [(String, String)] = []
    ) async throws -> [String: String] {
        try await invoke(
            baseURL: speaker.baseURL,
            service: service,
            action: action,
            arguments: arguments
        )
    }

    public func invoke(
        baseURL: URL,
        service: SonosServiceDescriptor,
        action: String,
        arguments: [(String, String)] = []
    ) async throws -> [String: String] {
        let controlURL = baseURL.appendingPathComponent(service.controlPath.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
        let bodyXML = XMLHelpers.buildSOAPEnvelope(
            serviceType: service.serviceType,
            action: action,
            arguments: arguments
        )

        var request = URLRequest(url: controlURL)
        request.httpMethod = "POST"
        request.setValue("text/xml; charset=\"utf-8\"", forHTTPHeaderField: "Content-Type")
        request.setValue("\"\(service.serviceType)#\(action)\"", forHTTPHeaderField: "SOAPACTION")
        request.httpBody = bodyXML.data(using: .utf8)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            logHandler?(DiagnosticEvent(category: "SOAP", message: "\(action) -> network error: \(error.localizedDescription)"))
            throw SonosError.networkError(error.localizedDescription)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw SonosError.invalidResponse("Non-HTTP response")
        }

        let tags = XMLHelpers.parseFlatTags(from: data)
        if httpResponse.statusCode >= 400 {
            let code = Int(tags["errorCode"] ?? "") ?? httpResponse.statusCode
            let desc = tags["errorDescription"] ?? tags["faultstring"] ?? HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode)
            logHandler?(DiagnosticEvent(category: "SOAP", message: "\(action) -> fault \(code): \(desc)"))
            throw SonosError.soapFault(code: code, message: desc)
        }

        logHandler?(DiagnosticEvent(category: "SOAP", message: "\(baseURL.host ?? "") \(service.shortName).\(action) OK"))
        return tags
    }

    public func fetchData(url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            throw SonosError.networkError("HTTP \(http.statusCode)")
        }
        return data
    }
}

public struct SonosServiceDescriptor: Sendable {
    public let shortName: String
    public let serviceType: String
    public let controlPath: String
    public let eventPath: String

    public init(shortName: String, serviceType: String, controlPath: String, eventPath: String) {
        self.shortName = shortName
        self.serviceType = serviceType
        self.controlPath = controlPath
        self.eventPath = eventPath
    }

    public static let avTransport = SonosServiceDescriptor(
        shortName: "AVTransport",
        serviceType: "urn:schemas-upnp-org:service:AVTransport:1",
        controlPath: "/MediaRenderer/AVTransport/Control",
        eventPath: "/MediaRenderer/AVTransport/Event"
    )

    public static let renderingControl = SonosServiceDescriptor(
        shortName: "RenderingControl",
        serviceType: "urn:schemas-upnp-org:service:RenderingControl:1",
        controlPath: "/MediaRenderer/RenderingControl/Control",
        eventPath: "/MediaRenderer/RenderingControl/Event"
    )

    public static let groupRenderingControl = SonosServiceDescriptor(
        shortName: "GroupRenderingControl",
        serviceType: "urn:schemas-upnp-org:service:GroupRenderingControl:1",
        controlPath: "/MediaRenderer/GroupRenderingControl/Control",
        eventPath: "/MediaRenderer/GroupRenderingControl/Event"
    )

    public static let groupManagement = SonosServiceDescriptor(
        shortName: "GroupManagement",
        serviceType: "urn:schemas-upnp-org:service:GroupManagement:1",
        controlPath: "/MediaRenderer/GroupManagement/Control",
        eventPath: "/MediaRenderer/GroupManagement/Event"
    )

    public static let zoneGroupTopology = SonosServiceDescriptor(
        shortName: "ZoneGroupTopology",
        serviceType: "urn:schemas-upnp-org:service:ZoneGroupTopology:1",
        controlPath: "/ZoneGroupTopology/Control",
        eventPath: "/ZoneGroupTopology/Event"
    )

    public static let deviceProperties = SonosServiceDescriptor(
        shortName: "DeviceProperties",
        serviceType: "urn:schemas-upnp-org:service:DeviceProperties:1",
        controlPath: "/DeviceProperties/Control",
        eventPath: "/DeviceProperties/Event"
    )

    public static let contentDirectory = SonosServiceDescriptor(
        shortName: "ContentDirectory",
        serviceType: "urn:schemas-upnp-org:service:ContentDirectory:1",
        controlPath: "/MediaServer/ContentDirectory/Control",
        eventPath: "/MediaServer/ContentDirectory/Event"
    )

    public static let alarmClock = SonosServiceDescriptor(
        shortName: "AlarmClock",
        serviceType: "urn:schemas-upnp-org:service:AlarmClock:1",
        controlPath: "/AlarmClock/Control",
        eventPath: "/AlarmClock/Event"
    )

    public static let audioIn = SonosServiceDescriptor(
        shortName: "AudioIn",
        serviceType: "urn:schemas-upnp-org:service:AudioIn:1",
        controlPath: "/MediaRenderer/AudioIn/Control",
        eventPath: "/MediaRenderer/AudioIn/Event"
    )

    public static let queue = SonosServiceDescriptor(
        shortName: "Queue",
        serviceType: "urn:schemas-rinconnetworks-com:service:Queue:1",
        controlPath: "/MediaRenderer/Queue/Control",
        eventPath: "/MediaRenderer/Queue/Event"
    )
}

