import Foundation

/// Represents a single physical or logical Sonos player discovered on the local Wi-Fi network.
public struct SonosSpeaker: Identifiable, Hashable, Sendable, Codable {
    public var id: String { uuid }
    public let uuid: String
    public var ip: String
    public var port: Int
    public var roomName: String
    public var modelName: String
    public var modelNumber: String
    public var displayName: String
    public var softwareVersion: String
    public var swGen: Int
    public var isInvisible: Bool
    public var isCoordinator: Bool
    public var coordinatorUUID: String
    public var groupID: String
    public var channelMapSet: String?
    public var htSatChanMapSet: String?
    public var hasSubBonded: Bool
    public var hasSurroundsBonded: Bool
    public var isSoundbar: Bool
    public var supportsLineIn: Bool
    public var supportsAirPlay: Bool

    public init(
        uuid: String,
        ip: String,
        port: Int = 1400,
        roomName: String,
        modelName: String = "Sonos Speaker",
        modelNumber: String = "",
        displayName: String = "",
        softwareVersion: String = "",
        swGen: Int = 2,
        isInvisible: Bool = false,
        isCoordinator: Bool = true,
        coordinatorUUID: String? = nil,
        groupID: String = "",
        channelMapSet: String? = nil,
        htSatChanMapSet: String? = nil,
        hasSubBonded: Bool = false,
        hasSurroundsBonded: Bool = false,
        isSoundbar: Bool = false,
        supportsLineIn: Bool = false,
        supportsAirPlay: Bool = true
    ) {
        self.uuid = uuid
        self.ip = ip
        self.port = port
        self.roomName = roomName
        self.modelName = modelName
        self.modelNumber = modelNumber
        self.displayName = displayName.isEmpty ? modelName : displayName
        self.softwareVersion = softwareVersion
        self.swGen = swGen
        self.isInvisible = isInvisible
        self.isCoordinator = isCoordinator
        self.coordinatorUUID = coordinatorUUID ?? uuid
        self.groupID = groupID
        self.channelMapSet = channelMapSet
        self.htSatChanMapSet = htSatChanMapSet
        self.hasSubBonded = hasSubBonded
        self.hasSurroundsBonded = hasSurroundsBonded
        self.isSoundbar = isSoundbar
        self.supportsLineIn = supportsLineIn
        self.supportsAirPlay = supportsAirPlay
    }

    public var baseURL: URL {
        URL(string: "http://\(ip):\(port)")!
    }

    public var rinconURI: String {
        "x-rincon:\(uuid)"
    }

    public var lineInURI: String {
        "x-rincon-stream:\(uuid)"
    }

    public var homeTheaterTVURI: String {
        "x-sonos-htastream:\(uuid):spdif"
    }
}

/// Represents a Sonos playback group led by one coordinator speaker.
public struct SonosGroup: Identifiable, Hashable, Sendable {
    public var id: String { groupID.isEmpty ? coordinatorUUID : groupID }
    public let groupID: String
    public let coordinatorUUID: String
    public var members: [SonosSpeaker]

    public init(groupID: String, coordinatorUUID: String, members: [SonosSpeaker]) {
        self.groupID = groupID
        self.coordinatorUUID = coordinatorUUID
        self.members = members
    }

    public var coordinator: SonosSpeaker? {
        members.first(where: { $0.uuid == coordinatorUUID }) ?? members.first
    }

    public var visibleMembers: [SonosSpeaker] {
        members.filter { !$0.isInvisible }
    }

    public var displayName: String {
        let visible = visibleMembers
        if visible.isEmpty {
            return coordinator?.roomName ?? "Sonos Group"
        }
        if visible.count == 1 {
            return visible[0].roomName
        }
        let lead = coordinator?.roomName ?? visible[0].roomName
        return "\(lead) + \(visible.count - 1)"
    }
}

public enum TransportState: String, Sendable, Codable {
    case playing = "PLAYING"
    case pausedPlayback = "PAUSED_PLAYBACK"
    case stopped = "STOPPED"
    case transitioning = "TRANSITIONING"
    case noMediaPresent = "NO_MEDIA_PRESENT"
    case unknown = "UNKNOWN"

    public init(rawOrUnknown: String) {
        self = TransportState(rawValue: rawOrUnknown.uppercased()) ?? .unknown
    }

    public var isPlayingOrTransitioning: Bool {
        self == .playing || self == .transitioning
    }
}

public enum PlayMode: String, CaseIterable, Sendable, Codable, Identifiable {
    case normal = "NORMAL"
    case repeatAll = "REPEAT_ALL"
    case repeatOne = "REPEAT_ONE"
    case shuffleNoRepeat = "SHUFFLE_NOREPEAT"
    case shuffle = "SHUFFLE"
    case shuffleRepeatOne = "SHUFFLE_REPEAT_ONE"

    public var id: String { rawValue }

    public var isShuffled: Bool {
        switch self {
        case .shuffle, .shuffleNoRepeat, .shuffleRepeatOne: return true
        default: return false
        }
    }

    public var repeatMode: RepeatMode {
        switch self {
        case .repeatAll, .shuffle: return .all
        case .repeatOne, .shuffleRepeatOne: return .one
        case .normal, .shuffleNoRepeat: return .off
        }
    }

    public static func from(shuffle: Bool, repeatMode: RepeatMode) -> PlayMode {
        switch (shuffle, repeatMode) {
        case (false, .off): return .normal
        case (false, .all): return .repeatAll
        case (false, .one): return .repeatOne
        case (true, .off): return .shuffleNoRepeat
        case (true, .all): return .shuffle
        case (true, .one): return .shuffleRepeatOne
        }
    }
}

public enum RepeatMode: String, CaseIterable, Sendable {
    case off
    case all
    case one
}

public struct TrackMetadata: Hashable, Sendable {
    public var title: String
    public var artist: String
    public var album: String
    public var albumArtURI: String?
    public var streamContent: String
    public var uri: String
    public var didlClass: String
    public var rawDIDL: String

    public init(
        title: String = "",
        artist: String = "",
        album: String = "",
        albumArtURI: String? = nil,
        streamContent: String = "",
        uri: String = "",
        didlClass: String = "",
        rawDIDL: String = ""
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.albumArtURI = albumArtURI
        self.streamContent = streamContent
        self.uri = uri
        self.didlClass = didlClass
        self.rawDIDL = rawDIDL
    }

    public func resolvedAlbumArtURL(speakerBaseURL: URL?) -> URL? {
        guard let raw = albumArtURI, !raw.isEmpty else { return nil }
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            return URL(string: raw)
        }
        guard let base = speakerBaseURL else { return nil }
        if raw.hasPrefix("/") {
            return URL(string: raw, relativeTo: base)?.absoluteURL
        }
        return base.appendingPathComponent(raw)
    }
}

public struct TransportPosition: Hashable, Sendable {
    public var trackNumber: Int
    public var durationSeconds: Int
    public var elapsedSeconds: Int
    public var trackURI: String
    public var metadata: TrackMetadata

    public init(
        trackNumber: Int = 0,
        durationSeconds: Int = 0,
        elapsedSeconds: Int = 0,
        trackURI: String = "",
        metadata: TrackMetadata = TrackMetadata()
    ) {
        self.trackNumber = trackNumber
        self.durationSeconds = durationSeconds
        self.elapsedSeconds = elapsedSeconds
        self.trackURI = trackURI
        self.metadata = metadata
    }
}

public struct SpeakerAudioState: Hashable, Sendable {
    public var volume: Int = 25
    public var isMuted: Bool = false
    public var bass: Int = 0
    public var treble: Int = 0
    public var loudness: Bool = true
    public var nightMode: Bool = false
    public var dialogLevel: Bool = false
    public var subEnabled: Bool = true
    public var subGain: Int = 0
    public var surroundEnabled: Bool = true
    public var surroundLevel: Int = 0
    public var musicSurroundLevel: Int = 0
    public var surroundModeFull: Bool = false
    public var audioDelay: Int = 0
    public var roomCalibrationEnabled: Bool? = nil
    public var ledEnabled: Bool = true
    public var buttonsLocked: Bool = false
    public var balance: Int = 0 // -100 (left) ... 0 (center) ... +100 (right)
    public var lineInLevel: Int? = nil // 0 ... 10
    public var autoplayRoomUUID: String = ""
    public var autoplayVolume: Int = 25
    public var autoplayLinkedZones: Bool = false

    public init() {}
}

public struct GroupPlaybackState: Sendable {
    public var transportState: TransportState = .unknown
    public var playMode: PlayMode = .normal
    public var crossfade: Bool = false
    public var sleepTimerRemaining: String = ""
    public var groupVolume: Int = 25
    public var groupMuted: Bool = false
    public var position: TransportPosition = TransportPosition()
    public var currentURI: String = ""
    public var currentURIMetadata: TrackMetadata = TrackMetadata()
    public var queueCount: Int = 0

    public init() {}
}

public struct SonosAlarm: Identifiable, Hashable, Sendable {
    public var id: String
    public var startLocalTime: String // HH:MM:SS
    public var duration: String // HH:MM:SS
    public var recurrence: String // DAILY, ONCE, WEEKDAYS, WEEKENDS, ON_0123456
    public var enabled: Bool
    public var roomUUID: String
    public var programURI: String
    public var programMetaData: String
    public var playMode: PlayMode
    public var volume: Int
    public var includeLinkedZones: Bool

    public init(
        id: String = "0",
        startLocalTime: String = "07:00:00",
        duration: String = "01:00:00",
        recurrence: String = "DAILY",
        enabled: Bool = true,
        roomUUID: String,
        programURI: String = "x-rincon-buzzer:0",
        programMetaData: String = "",
        playMode: PlayMode = .normal,
        volume: Int = 25,
        includeLinkedZones: Bool = false
    ) {
        self.id = id
        self.startLocalTime = startLocalTime
        self.duration = duration
        self.recurrence = recurrence
        self.enabled = enabled
        self.roomUUID = roomUUID
        self.programURI = programURI
        self.programMetaData = programMetaData
        self.playMode = playMode
        self.volume = volume
        self.includeLinkedZones = includeLinkedZones
    }
}

public struct ContentItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let parentID: String
    public let title: String
    public let artist: String
    public let album: String
    public let albumArtURI: String?
    public let streamContent: String
    public let uri: String
    public let didlClass: String
    public let isContainer: Bool
    public let rawDIDL: String

    public init(
        id: String,
        parentID: String,
        title: String,
        artist: String = "",
        album: String = "",
        albumArtURI: String? = nil,
        streamContent: String = "",
        uri: String = "",
        didlClass: String = "",
        isContainer: Bool = false,
        rawDIDL: String = ""
    ) {
        self.id = id
        self.parentID = parentID
        self.title = title
        self.artist = artist
        self.album = album
        self.albumArtURI = albumArtURI
        self.streamContent = streamContent
        self.uri = uri
        self.didlClass = didlClass
        self.isContainer = isContainer
        self.rawDIDL = rawDIDL
    }
}

public struct MacNowPlayingMetadata: Hashable, Sendable {
    public var title: String
    public var artist: String
    public var album: String
    public var sourceApp: String
    public var durationSeconds: Int
    public var elapsedSeconds: Int
    public var artworkData: Data?
    public var artworkURL: String?
    public var isPlaying: Bool

    public init(
        title: String = "",
        artist: String = "",
        album: String = "",
        sourceApp: String = "",
        durationSeconds: Int = 0,
        elapsedSeconds: Int = 0,
        artworkData: Data? = nil,
        artworkURL: String? = nil,
        isPlaying: Bool = false
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.sourceApp = sourceApp
        self.durationSeconds = durationSeconds
        self.elapsedSeconds = elapsedSeconds
        self.artworkData = artworkData
        self.artworkURL = artworkURL
        self.isPlaying = isPlaying
    }
}

public struct BrowseResult: Sendable {
    public let items: [ContentItem]
    public let numberReturned: Int
    public let totalMatches: Int

    public init(items: [ContentItem], numberReturned: Int, totalMatches: Int) {
        self.items = items
        self.numberReturned = numberReturned
        self.totalMatches = totalMatches
    }
}

public struct DiagnosticEvent: Identifiable, Sendable {
    public let id = UUID()
    public let timestamp = Date()
    public let category: String
    public let message: String

    public init(category: String, message: String) {
        self.category = category
        self.message = message
    }
}

public struct SonosScene: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    public var name: String
    public var icon: String
    public var coordinatorUUID: String
    public var memberUUIDs: [String]
    public var speakerVolumes: [String: Int]
    public var nightMode: Bool?
    public var dialogLevel: Bool?

    public init(
        id: UUID = UUID(),
        name: String,
        icon: String = "sparkles",
        coordinatorUUID: String,
        memberUUIDs: [String],
        speakerVolumes: [String: Int],
        nightMode: Bool? = nil,
        dialogLevel: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.coordinatorUUID = coordinatorUUID
        self.memberUUIDs = memberUUIDs
        self.speakerVolumes = speakerVolumes
        self.nightMode = nightMode
        self.dialogLevel = dialogLevel
    }
}

public struct CustomRadioStation: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    public var name: String
    public var url: String

    public init(id: UUID = UUID(), name: String, url: String) {
        self.id = id
        self.name = name
        self.url = url
    }
}

public struct RunningAudioApp: Identifiable, Hashable, Sendable {
    public var id: pid_t { pid }
    public let pid: pid_t
    public let name: String
    public let bundleIdentifier: String

    public init(pid: pid_t, name: String, bundleIdentifier: String) {
        self.pid = pid
        self.name = name
        self.bundleIdentifier = bundleIdentifier
    }
}

public enum AudioCaptureScope: Hashable, Sendable {
    case allSystemAudio
    case selectedApps(Set<pid_t>)
}

public enum SonosError: LocalizedError, Sendable {
    case invalidURL
    case networkError(String)
    case soapFault(code: Int, message: String)
    case invalidResponse(String)
    case speakerNotFound(String)
    case audioCaptureError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid Sonos speaker URL."
        case .networkError(let msg):
            return "Network error: \(msg)"
        case .soapFault(let code, let msg):
            return "Sonos UPnP error \(code): \(msg)"
        case .invalidResponse(let msg):
            return "Invalid response from speaker: \(msg)"
        case .speakerNotFound(let id):
            return "Speaker not found: \(id)"
        case .audioCaptureError(let msg):
            return "Mac audio capture error: \(msg)"
        }
    }
}

