import Foundation

public enum XMLHelpers {
    public static func escape(_ value: String) -> String {
        var out = value
        out = out.replacingOccurrences(of: "&", with: "&amp;")
        out = out.replacingOccurrences(of: "<", with: "&lt;")
        out = out.replacingOccurrences(of: ">", with: "&gt;")
        out = out.replacingOccurrences(of: "\"", with: "&quot;")
        out = out.replacingOccurrences(of: "'", with: "&apos;")
        return out
    }

    public static func unescape(_ value: String) -> String {
        var out = value
        out = out.replacingOccurrences(of: "&lt;", with: "<")
        out = out.replacingOccurrences(of: "&gt;", with: ">")
        out = out.replacingOccurrences(of: "&quot;", with: "\"")
        out = out.replacingOccurrences(of: "&apos;", with: "'")
        out = out.replacingOccurrences(of: "&amp;", with: "&")
        return out
    }

    public static func buildSOAPEnvelope(
        serviceType: String,
        action: String,
        arguments: [(String, String)]
    ) -> String {
        let argsXML = arguments.map { key, val in
            "<\(key)>\(escape(val))</\(key)>"
        }.joined()
        return """
        <?xml version="1.0" encoding="utf-8"?>
        <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">
          <s:Body>
            <u:\(action) xmlns:u="\(serviceType)">\(argsXML)</u:\(action)>
          </s:Body>
        </s:Envelope>
        """
    }

    /// Parses simple flat tag values from a SOAP XML response body.
    public static func parseFlatTags(from data: Data) -> [String: String] {
        let parser = FlatTagParser()
        return parser.parse(data: data)
    }

    /// Parses Sonos ZoneGroupState XML into groups and member speaker descriptors.
    public static func parseZoneGroupState(_ xml: String, existingSpeakers: [String: SonosSpeaker] = [:]) -> [SonosGroup] {
        guard let data = xml.data(using: .utf8) else { return [] }
        let parser = ZoneGroupStateParser(existingSpeakers: existingSpeakers)
        return parser.parse(data: data)
    }

    /// Parses DIDL-Lite XML (track metadata or ContentDirectory Browse result).
    public static func parseDIDLLite(_ xml: String) -> [ContentItem] {
        var trimmed = xml.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "NOT_IMPLEMENTED" else {
            return []
        }
        if trimmed.hasPrefix("&lt;") {
            trimmed = unescape(trimmed)
        }
        guard let data = trimmed.data(using: .utf8) else {
            return []
        }
        let parser = DIDLLiteParser()
        return parser.parse(data: data)
    }

    public static func parseTrackMetadata(from didlXML: String) -> TrackMetadata {
        guard let first = parseDIDLLite(didlXML).first else {
            return TrackMetadata(rawDIDL: didlXML)
        }
        return TrackMetadata(
            title: first.title,
            artist: first.artist,
            album: first.album,
            albumArtURI: first.albumArtURI,
            streamContent: first.streamContent,
            uri: first.uri,
            didlClass: first.didlClass,
            rawDIDL: didlXML
        )
    }

    /// Builds a valid DIDL-Lite XML block for live HTTP audio streams (Mac System Audio).
    public static func buildStreamDIDL(
        title: String,
        artist: String = "Mac System Audio",
        album: String = "Local Wi-Fi Stream",
        streamURL: String,
        artURL: String?,
        mimeType: String = "audio/wav"
    ) -> String {
        let artTag = artURL.map { "<upnp:albumArtURI>\(escape($0))</upnp:albumArtURI>" } ?? ""
        let protocolInfo = "http-get:*:\(mimeType):*"
        return """
        <DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" xmlns:r="urn:schemas-rinconnetworks-com:metadata-1-0/" xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/">
          <item id="-1" parentID="-1" restricted="true">
            <dc:title>\(escape(title))</dc:title>
            <dc:creator>\(escape(artist))</dc:creator>
            <upnp:album>\(escape(album))</upnp:album>
            \(artTag)
            <res protocolInfo="\(protocolInfo)">\(escape(streamURL))</res>
            <upnp:class>object.item.audioItem.audioBroadcast</upnp:class>
          </item>
        </DIDL-Lite>
        """
    }

    public static func parseAlarms(_ xml: String) -> [SonosAlarm] {
        guard let data = xml.data(using: .utf8) else { return [] }
        let parser = AlarmListParser()
        return parser.parse(data: data)
    }

    public static func parseDeviceDescription(_ data: Data, ip: String, port: Int = 1400) -> SonosSpeaker? {
        let parser = DeviceDescriptionParser(ip: ip, port: port)
        return parser.parse(data: data)
    }

    public static func parseTimeStringToSeconds(_ time: String) -> Int {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 3 else { return 0 }
        return parts[0] * 3600 + parts[1] * 60 + parts[2]
    }

    public static func formatSecondsToTimeString(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        let h = clamped / 3600
        let m = (clamped % 3600) / 60
        let s = clamped % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }
}

// MARK: - Private XMLParser Delegates

private final class FlatTagParser: NSObject, XMLParserDelegate {
    private var result: [String: String] = [:]
    private var stack: [String] = []
    private var buffer = ""

    func parse(data: Data) -> [String: String] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return result
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        stack.append(local)
        buffer = ""
        if let val = attributeDict["val"] ?? attributeDict["Value"], !local.isEmpty {
            result[local] = val
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        buffer += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, result[local] == nil {
            result[local] = trimmed
        }
        _ = stack.popLast()
        buffer = ""
    }
}

private final class ZoneGroupStateParser: NSObject, XMLParserDelegate {
    private let existingSpeakers: [String: SonosSpeaker]
    private var groups: [SonosGroup] = []
    private var currentGroupID: String = ""
    private var currentCoordinatorUUID: String = ""
    private var currentMembers: [SonosSpeaker] = []

    init(existingSpeakers: [String: SonosSpeaker]) {
        self.existingSpeakers = existingSpeakers
    }

    func parse(data: Data) -> [SonosGroup] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return groups
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        switch local {
        case "ZoneGroup":
            currentGroupID = attributeDict["ID"] ?? ""
            currentCoordinatorUUID = attributeDict["Coordinator"] ?? ""
            currentMembers = []
        case "ZoneGroupMember", "Satellite":
            guard let uuid = attributeDict["UUID"], !uuid.isEmpty else { return }
            let location = attributeDict["Location"] ?? ""
            let url = URL(string: location)
            let ip = url?.host ?? existingSpeakers[uuid]?.ip ?? ""
            let port = url?.port ?? existingSpeakers[uuid]?.port ?? 1400
            let roomName = attributeDict["ZoneName"] ?? existingSpeakers[uuid]?.roomName ?? "Sonos"
            let invisible = (attributeDict["Invisible"] == "1") || (local == "Satellite")
            let swVersion = attributeDict["SoftwareVersion"] ?? existingSpeakers[uuid]?.softwareVersion ?? ""
            let swGen = Int(attributeDict["SWGen"] ?? "") ?? existingSpeakers[uuid]?.swGen ?? 2
            let channelMap = attributeDict["ChannelMapSet"]
            let htSatMap = attributeDict["HTSatChanMapSet"]
            let hasSub = (htSatMap?.contains("SW") == true)
            let hasSurrounds = (htSatMap?.contains("LR") == true || htSatMap?.contains("RR") == true)
            let existing = existingSpeakers[uuid]
            let isSoundbar = existing?.isSoundbar == true || (htSatMap != nil) ||
                ["Beam", "Arc", "Playbar", "Playbase", "Ray"].contains(where: { existing?.modelName.localizedCaseInsensitiveContains($0) == true })
            let speaker = SonosSpeaker(
                uuid: uuid,
                ip: ip,
                port: port,
                roomName: roomName,
                modelName: existing?.modelName ?? "Sonos Speaker",
                modelNumber: existing?.modelNumber ?? "",
                displayName: existing?.displayName ?? roomName,
                softwareVersion: swVersion,
                swGen: swGen,
                isInvisible: invisible,
                isCoordinator: uuid == currentCoordinatorUUID,
                coordinatorUUID: currentCoordinatorUUID,
                groupID: currentGroupID,
                channelMapSet: channelMap,
                htSatChanMapSet: htSatMap,
                hasSubBonded: hasSub,
                hasSurroundsBonded: hasSurrounds,
                isSoundbar: isSoundbar,
                supportsLineIn: existing?.supportsLineIn ?? false,
                supportsAirPlay: existing?.supportsAirPlay ?? true
            )
            if !ip.isEmpty && !currentMembers.contains(where: { $0.uuid == uuid }) {
                currentMembers.append(speaker)
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        if local == "ZoneGroup" && !currentMembers.isEmpty {
            groups.append(SonosGroup(
                groupID: currentGroupID,
                coordinatorUUID: currentCoordinatorUUID,
                members: currentMembers
            ))
        }
    }
}

private final class DIDLLiteParser: NSObject, XMLParserDelegate {
    private var items: [ContentItem] = []
    private var inItem = false
    private var isContainer = false
    private var currentID = ""
    private var currentParentID = ""
    private var currentTitle = ""
    private var currentArtist = ""
    private var currentAlbum = ""
    private var currentArt: String?
    private var currentStreamContent = ""
    private var currentURI = ""
    private var currentClass = ""
    private var buffer = ""

    func parse(data: Data) -> [ContentItem] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return items
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        buffer = ""
        if local == "item" || local == "container" {
            inItem = true
            isContainer = (local == "container")
            currentID = attributeDict["id"] ?? UUID().uuidString
            currentParentID = attributeDict["parentID"] ?? ""
            currentTitle = ""
            currentArtist = ""
            currentAlbum = ""
            currentArt = nil
            currentStreamContent = ""
            currentURI = ""
            currentClass = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inItem { buffer += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        guard inItem else { return }
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        let val = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        switch local {
        case "title":
            if currentTitle.isEmpty { currentTitle = val }
        case "creator", "artist":
            if currentArtist.isEmpty { currentArtist = val }
        case "album":
            if currentAlbum.isEmpty { currentAlbum = val }
        case "albumArtURI":
            if currentArt == nil, !val.isEmpty { currentArt = val }
        case "streamContent":
            if currentStreamContent.isEmpty, !val.isEmpty { currentStreamContent = val }
        case "res":
            if currentURI.isEmpty { currentURI = val }
        case "class":
            currentClass = val
        case "item", "container":
            var resolvedTitle = currentTitle
            var resolvedArtist = currentArtist
            if !currentStreamContent.isEmpty {
                let parts = currentStreamContent.components(separatedBy: " - ")
                if parts.count >= 2 {
                    if resolvedArtist.isEmpty { resolvedArtist = parts[0].trimmingCharacters(in: .whitespaces) }
                    resolvedTitle = parts.dropFirst().joined(separator: " - ").trimmingCharacters(in: .whitespaces)
                } else if resolvedTitle.isEmpty {
                    resolvedTitle = currentStreamContent
                }
            }
            let rawDIDL = Self.buildMinimalDIDL(
                id: currentID,
                parentID: currentParentID,
                title: resolvedTitle,
                didlClass: currentClass,
                uri: currentURI,
                isContainer: isContainer
            )
            items.append(ContentItem(
                id: currentID,
                parentID: currentParentID,
                title: resolvedTitle,
                artist: resolvedArtist,
                album: currentAlbum,
                albumArtURI: currentArt,
                streamContent: currentStreamContent,
                uri: currentURI,
                didlClass: currentClass,
                isContainer: isContainer,
                rawDIDL: rawDIDL
            ))
            inItem = false
        default:
            break
        }
        buffer = ""
    }

    private static func buildMinimalDIDL(
        id: String,
        parentID: String,
        title: String,
        didlClass: String,
        uri: String,
        isContainer: Bool
    ) -> String {
        let tag = isContainer ? "container" : "item"
        let cls = didlClass.isEmpty ? "object.item.audioItem.musicTrack" : didlClass
        let resTag = uri.isEmpty ? "" : "<res>\(XMLHelpers.escape(uri))</res>"
        return """
        <DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" xmlns:r="urn:schemas-rinconnetworks-com:metadata-1-0/" xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/"><\(tag) id="\(XMLHelpers.escape(id))" parentID="\(XMLHelpers.escape(parentID))" restricted="true"><dc:title>\(XMLHelpers.escape(title))</dc:title><upnp:class>\(XMLHelpers.escape(cls))</upnp:class>\(resTag)</\(tag)></DIDL-Lite>
        """
    }
}

private final class AlarmListParser: NSObject, XMLParserDelegate {
    private var alarms: [SonosAlarm] = []

    func parse(data: Data) -> [SonosAlarm] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return alarms
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        guard local == "Alarm", let id = attributeDict["ID"] else { return }
        alarms.append(SonosAlarm(
            id: id,
            startLocalTime: attributeDict["StartTime"] ?? "07:00:00",
            duration: attributeDict["Duration"] ?? "01:00:00",
            recurrence: attributeDict["Recurrence"] ?? "DAILY",
            enabled: attributeDict["Enabled"] == "1",
            roomUUID: attributeDict["RoomUUID"] ?? "",
            programURI: attributeDict["ProgramURI"] ?? "x-rincon-buzzer:0",
            programMetaData: attributeDict["ProgramMetaData"] ?? "",
            playMode: PlayMode(rawValue: attributeDict["PlayMode"] ?? "NORMAL") ?? .normal,
            volume: Int(attributeDict["Volume"] ?? "25") ?? 25,
            includeLinkedZones: attributeDict["IncludeLinkedZones"] == "1"
        ))
    }
}

private final class DeviceDescriptionParser: NSObject, XMLParserDelegate {
    private let ip: String
    private let port: Int
    private var depth = 0
    private var isRootDevice = false
    private var buffer = ""
    private var fields: [String: String] = [:]
    private var services: Set<String> = []

    init(ip: String, port: Int) {
        self.ip = ip
        self.port = port
    }

    func parse(data: Data) -> SonosSpeaker? {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        guard let udn = fields["UDN"] else { return nil }
        let uuid = udn.replacingOccurrences(of: "uuid:", with: "")
        let modelName = fields["modelName"] ?? "Sonos"
        let roomName = fields["roomName"] ?? fields["friendlyName"] ?? "Sonos"
        let displayName = fields["displayName"] ?? modelName
        let swGen = Int(fields["swGen"] ?? "") ?? 2
        let isSoundbar = ["Beam", "Arc", "Playbar", "Playbase", "Ray"].contains {
            modelName.localizedCaseInsensitiveContains($0) || displayName.localizedCaseInsensitiveContains($0)
        }
        let supportsLineIn = services.contains { $0.contains("AudioIn") } &&
            ["Five", "Play:5", "Port", "Amp", "Connect", "Era"].contains {
                modelName.localizedCaseInsensitiveContains($0) || displayName.localizedCaseInsensitiveContains($0)
            }
        return SonosSpeaker(
            uuid: uuid,
            ip: ip,
            port: port,
            roomName: roomName,
            modelName: modelName,
            modelNumber: fields["modelNumber"] ?? "",
            displayName: displayName,
            softwareVersion: fields["softwareVersion"] ?? "",
            swGen: swGen,
            isSoundbar: isSoundbar,
            supportsLineIn: supportsLineIn
        )
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        if local == "device" {
            depth += 1
            if depth == 1 { isRootDevice = true }
        }
        buffer = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        buffer += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        let val = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if local == "serviceType" && !val.isEmpty {
            services.insert(val)
        }
        if depth == 1 && isRootDevice && !val.isEmpty && fields[local] == nil {
            fields[local] = val
        }
        if local == "device" {
            depth -= 1
            if depth == 0 { isRootDevice = false }
        }
        buffer = ""
    }
}

