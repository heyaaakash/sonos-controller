import Foundation

/// Comprehensive local Sonos UPnP controller wrapping all Sonos S1/S2 services.
public final class SonosServiceClient: Sendable {
    public let soap: SOAPClient

    public init(soap: SOAPClient = SOAPClient()) {
        self.soap = soap
    }

    // MARK: - Topology

    public func getZoneGroups(from speaker: SonosSpeaker, knownSpeakers: [String: SonosSpeaker] = [:]) async throws -> [SonosGroup] {
        let res = try await soap.invoke(speaker: speaker, service: .zoneGroupTopology, action: "GetZoneGroupState")
        let xml = res["ZoneGroupState"] ?? ""
        return XMLHelpers.parseZoneGroupState(xml, existingSpeakers: knownSpeakers)
    }

    // MARK: - AVTransport (Playback, Queue, Grouping, Sleep Timer)

    public func play(coordinator: SonosSpeaker) async throws {
        _ = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "Play", arguments: [
            ("InstanceID", "0"),
            ("Speed", "1")
        ])
    }

    public func pause(coordinator: SonosSpeaker) async throws {
        _ = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "Pause", arguments: [
            ("InstanceID", "0")
        ])
    }

    public func stop(coordinator: SonosSpeaker) async throws {
        _ = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "Stop", arguments: [
            ("InstanceID", "0")
        ])
    }

    public func next(coordinator: SonosSpeaker) async throws {
        _ = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "Next", arguments: [
            ("InstanceID", "0")
        ])
    }

    public func previous(coordinator: SonosSpeaker) async throws {
        _ = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "Previous", arguments: [
            ("InstanceID", "0")
        ])
    }

    public func seek(coordinator: SonosSpeaker, toSeconds seconds: Int) async throws {
        let formatted = XMLHelpers.formatSecondsToTimeString(seconds)
        _ = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "Seek", arguments: [
            ("InstanceID", "0"),
            ("Unit", "REL_TIME"),
            ("Target", formatted)
        ])
    }

    public func seekToTrack(coordinator: SonosSpeaker, trackNumber1Based: Int) async throws {
        _ = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "Seek", arguments: [
            ("InstanceID", "0"),
            ("Unit", "TRACK_NR"),
            ("Target", "\(max(1, trackNumber1Based))")
        ])
    }

    public func setAVTransportURI(coordinator: SonosSpeaker, uri: String, metadata: String = "") async throws {
        _ = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "SetAVTransportURI", arguments: [
            ("InstanceID", "0"),
            ("CurrentURI", uri),
            ("CurrentURIMetaData", metadata)
        ])
    }

    public func playQueue(coordinator: SonosSpeaker, startingAtTrack1Based track: Int? = nil) async throws {
        let queueURI = "x-rincon-queue:\(coordinator.uuid)#0"
        try await setAVTransportURI(coordinator: coordinator, uri: queueURI, metadata: "")
        if let track {
            try await seekToTrack(coordinator: coordinator, trackNumber1Based: track)
        }
        try await play(coordinator: coordinator)
    }

    public func joinGroup(member: SonosSpeaker, coordinator: SonosSpeaker) async throws {
        guard member.uuid != coordinator.uuid else { return }
        try await setAVTransportURI(coordinator: member, uri: coordinator.rinconURI, metadata: "")
    }

    public func ungroup(speaker: SonosSpeaker) async throws {
        _ = try await soap.invoke(speaker: speaker, service: .avTransport, action: "BecomeCoordinatorOfStandaloneGroup", arguments: [
            ("InstanceID", "0")
        ])
    }

    public func getTransportInfo(coordinator: SonosSpeaker) async throws -> TransportState {
        let res = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "GetTransportInfo", arguments: [
            ("InstanceID", "0")
        ])
        return TransportState(rawOrUnknown: res["CurrentTransportState"] ?? "UNKNOWN")
    }

    public func getPositionInfo(coordinator: SonosSpeaker) async throws -> TransportPosition {
        let res = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "GetPositionInfo", arguments: [
            ("InstanceID", "0")
        ])
        let track = Int(res["Track"] ?? "0") ?? 0
        let duration = XMLHelpers.parseTimeStringToSeconds(res["TrackDuration"] ?? "")
        let elapsed = XMLHelpers.parseTimeStringToSeconds(res["RelTime"] ?? "")
        let uri = res["TrackURI"] ?? ""
        let didl = res["TrackMetaData"] ?? ""
        var meta = XMLHelpers.parseTrackMetadata(from: didl)
        meta.uri = uri
        return TransportPosition(
            trackNumber: track,
            durationSeconds: duration,
            elapsedSeconds: elapsed,
            trackURI: uri,
            metadata: meta
        )
    }

    public func getMediaInfo(coordinator: SonosSpeaker) async throws -> (uri: String, metadata: TrackMetadata, trackCount: Int) {
        let res = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "GetMediaInfo", arguments: [
            ("InstanceID", "0")
        ])
        let uri = res["CurrentURI"] ?? ""
        let count = Int(res["NrTracks"] ?? "0") ?? 0
        let meta = XMLHelpers.parseTrackMetadata(from: res["CurrentURIMetaData"] ?? "")
        return (uri, meta, count)
    }

    public func getPlayMode(coordinator: SonosSpeaker) async throws -> PlayMode {
        let res = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "GetTransportSettings", arguments: [
            ("InstanceID", "0")
        ])
        return PlayMode(rawValue: res["PlayMode"] ?? "NORMAL") ?? .normal
    }

    public func setPlayMode(coordinator: SonosSpeaker, mode: PlayMode) async throws {
        _ = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "SetPlayMode", arguments: [
            ("InstanceID", "0"),
            ("NewPlayMode", mode.rawValue)
        ])
    }

    public func getCrossfadeMode(coordinator: SonosSpeaker) async throws -> Bool {
        let res = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "GetCrossfadeMode", arguments: [
            ("InstanceID", "0")
        ])
        return res["CrossfadeMode"] == "1"
    }

    public func setCrossfadeMode(coordinator: SonosSpeaker, enabled: Bool) async throws {
        _ = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "SetCrossfadeMode", arguments: [
            ("InstanceID", "0"),
            ("CrossfadeMode", enabled ? "1" : "0")
        ])
    }

    public func configureSleepTimer(coordinator: SonosSpeaker, durationSeconds: Int?) async throws {
        let value = durationSeconds.map { $0 > 0 ? XMLHelpers.formatSecondsToTimeString($0) : "" } ?? ""
        _ = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "ConfigureSleepTimer", arguments: [
            ("InstanceID", "0"),
            ("NewSleepTimerDuration", value)
        ])
    }

    public func getRemainingSleepTimer(coordinator: SonosSpeaker) async throws -> String {
        let res = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "GetRemainingSleepTimerDuration", arguments: [
            ("InstanceID", "0")
        ])
        return res["RemainingSleepTimerDuration"] ?? ""
    }

    public func addURIToQueue(
        coordinator: SonosSpeaker,
        uri: String,
        metadata: String = "",
        desiredTrackNumber: Int = 0,
        enqueueAsNext: Bool = false
    ) async throws -> Int {
        let res = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "AddURIToQueue", arguments: [
            ("InstanceID", "0"),
            ("EnqueuedURI", uri),
            ("EnqueuedURIMetaData", metadata),
            ("DesiredFirstTrackNumberEnqueued", "\(max(0, desiredTrackNumber))"),
            ("EnqueueAsNext", enqueueAsNext ? "1" : "0")
        ])
        return Int(res["FirstTrackNumberEnqueued"] ?? "0") ?? 0
    }

    public func removeTrackFromQueue(coordinator: SonosSpeaker, trackNumber1Based: Int) async throws {
        _ = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "RemoveTrackFromQueue", arguments: [
            ("InstanceID", "0"),
            ("ObjectID", "Q:0/\(max(1, trackNumber1Based))"),
            ("UpdateID", "0")
        ])
    }

    public func removeAllTracksFromQueue(coordinator: SonosSpeaker) async throws {
        _ = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "RemoveAllTracksFromQueue", arguments: [
            ("InstanceID", "0")
        ])
    }

    public func reorderTracksInQueue(coordinator: SonosSpeaker, startingIndex: Int, numberOfTracks: Int, insertBefore: Int) async throws {
        _ = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "ReorderTracksInQueue", arguments: [
            ("InstanceID", "0"),
            ("StartingIndex", "\(max(1, startingIndex))"),
            ("NumberOfTracks", "\(max(1, numberOfTracks))"),
            ("InsertBefore", "\(max(1, insertBefore))"),
            ("UpdateID", "0")
        ])
    }

    public func saveQueue(coordinator: SonosSpeaker, title: String) async throws {
        _ = try await soap.invoke(speaker: coordinator, service: .avTransport, action: "SaveQueue", arguments: [
            ("InstanceID", "0"),
            ("Title", title),
            ("ObjectID", "")
        ])
    }

    // MARK: - RenderingControl (Speaker Volume, Mute, EQ, Home Theater)

    public func getVolume(speaker: SonosSpeaker) async throws -> Int {
        let res = try await soap.invoke(speaker: speaker, service: .renderingControl, action: "GetVolume", arguments: [
            ("InstanceID", "0"),
            ("Channel", "Master")
        ])
        return Int(res["CurrentVolume"] ?? "0") ?? 0
    }

    public func setVolume(speaker: SonosSpeaker, volume: Int) async throws {
        let clamped = min(100, max(0, volume))
        _ = try await soap.invoke(speaker: speaker, service: .renderingControl, action: "SetVolume", arguments: [
            ("InstanceID", "0"),
            ("Channel", "Master"),
            ("DesiredVolume", "\(clamped)")
        ])
    }

    public func rampToVolume(
        speaker: SonosSpeaker,
        volume: Int,
        rampType: String = "SLEEP_TIMER_RAMP_TYPE"
    ) async throws {
        let clamped = min(100, max(0, volume))
        _ = try await soap.invoke(speaker: speaker, service: .renderingControl, action: "RampToVolume", arguments: [
            ("InstanceID", "0"),
            ("Channel", "Master"),
            ("RampType", rampType),
            ("DesiredVolume", "\(clamped)"),
            ("ResetVolumeAfter", "0"),
            ("ProgramURI", "")
        ])
    }

    public func getBalance(speaker: SonosSpeaker) async throws -> Int {
        async let leftRes = soap.invoke(speaker: speaker, service: .renderingControl, action: "GetVolume", arguments: [
            ("InstanceID", "0"),
            ("Channel", "LF")
        ])
        async let rightRes = soap.invoke(speaker: speaker, service: .renderingControl, action: "GetVolume", arguments: [
            ("InstanceID", "0"),
            ("Channel", "RF")
        ])
        let (l, r) = try await (leftRes, rightRes)
        let left = Int(l["CurrentVolume"] ?? "100") ?? 100
        let right = Int(r["CurrentVolume"] ?? "100") ?? 100
        return Self.balanceFromChannels(left: left, right: right)
    }

    public func setBalance(speaker: SonosSpeaker, balance: Int) async throws {
        let (left, right) = Self.channelsFromBalance(balance)
        _ = try await soap.invoke(speaker: speaker, service: .renderingControl, action: "SetVolume", arguments: [
            ("InstanceID", "0"),
            ("Channel", "LF"),
            ("DesiredVolume", "\(left)")
        ])
        _ = try await soap.invoke(speaker: speaker, service: .renderingControl, action: "SetVolume", arguments: [
            ("InstanceID", "0"),
            ("Channel", "RF"),
            ("DesiredVolume", "\(right)")
        ])
    }

    public static func balanceFromChannels(left: Int, right: Int) -> Int {
        if left == right { return 0 }
        if left > right {
            return -(100 - max(0, min(100, right)))
        }
        return 100 - max(0, min(100, left))
    }

    public static func channelsFromBalance(_ balance: Int) -> (left: Int, right: Int) {
        let clamped = min(100, max(-100, balance))
        if clamped < 0 {
            return (100, 100 + clamped)
        } else if clamped > 0 {
            return (100 - clamped, 100)
        }
        return (100, 100)
    }

    public func getMute(speaker: SonosSpeaker) async throws -> Bool {
        let res = try await soap.invoke(speaker: speaker, service: .renderingControl, action: "GetMute", arguments: [
            ("InstanceID", "0"),
            ("Channel", "Master")
        ])
        return res["CurrentMute"] == "1"
    }

    public func setMute(speaker: SonosSpeaker, muted: Bool) async throws {
        _ = try await soap.invoke(speaker: speaker, service: .renderingControl, action: "SetMute", arguments: [
            ("InstanceID", "0"),
            ("Channel", "Master"),
            ("DesiredMute", muted ? "1" : "0")
        ])
    }

    public func getBass(speaker: SonosSpeaker) async throws -> Int {
        let res = try await soap.invoke(speaker: speaker, service: .renderingControl, action: "GetBass", arguments: [
            ("InstanceID", "0")
        ])
        return Int(res["CurrentBass"] ?? "0") ?? 0
    }

    public func setBass(speaker: SonosSpeaker, bass: Int) async throws {
        let clamped = min(10, max(-10, bass))
        _ = try await soap.invoke(speaker: speaker, service: .renderingControl, action: "SetBass", arguments: [
            ("InstanceID", "0"),
            ("DesiredBass", "\(clamped)")
        ])
    }

    public func getTreble(speaker: SonosSpeaker) async throws -> Int {
        let res = try await soap.invoke(speaker: speaker, service: .renderingControl, action: "GetTreble", arguments: [
            ("InstanceID", "0")
        ])
        return Int(res["CurrentTreble"] ?? "0") ?? 0
    }

    public func setTreble(speaker: SonosSpeaker, treble: Int) async throws {
        let clamped = min(10, max(-10, treble))
        _ = try await soap.invoke(speaker: speaker, service: .renderingControl, action: "SetTreble", arguments: [
            ("InstanceID", "0"),
            ("DesiredTreble", "\(clamped)")
        ])
    }

    public func getLoudness(speaker: SonosSpeaker) async throws -> Bool {
        let res = try await soap.invoke(speaker: speaker, service: .renderingControl, action: "GetLoudness", arguments: [
            ("InstanceID", "0"),
            ("Channel", "Master")
        ])
        return res["CurrentLoudness"] == "1"
    }

    public func setLoudness(speaker: SonosSpeaker, enabled: Bool) async throws {
        _ = try await soap.invoke(speaker: speaker, service: .renderingControl, action: "SetLoudness", arguments: [
            ("InstanceID", "0"),
            ("Channel", "Master"),
            ("DesiredLoudness", enabled ? "1" : "0")
        ])
    }

    public func getEQ(speaker: SonosSpeaker, eqType: String) async throws -> Int {
        let res = try await soap.invoke(speaker: speaker, service: .renderingControl, action: "GetEQ", arguments: [
            ("InstanceID", "0"),
            ("EQType", eqType)
        ])
        return Int(res["CurrentValue"] ?? "0") ?? 0
    }

    public func setEQ(speaker: SonosSpeaker, eqType: String, value: Int) async throws {
        _ = try await soap.invoke(speaker: speaker, service: .renderingControl, action: "SetEQ", arguments: [
            ("InstanceID", "0"),
            ("EQType", eqType),
            ("DesiredValue", "\(value)")
        ])
    }

    public func getRoomCalibrationStatus(speaker: SonosSpeaker) async throws -> Bool {
        let res = try await soap.invoke(speaker: speaker, service: .renderingControl, action: "GetRoomCalibrationStatus", arguments: [
            ("InstanceID", "0")
        ])
        return res["RoomCalibrationEnabled"] == "1"
    }

    public func setRoomCalibrationStatus(speaker: SonosSpeaker, enabled: Bool) async throws {
        _ = try await soap.invoke(speaker: speaker, service: .renderingControl, action: "SetRoomCalibrationStatus", arguments: [
            ("InstanceID", "0"),
            ("RoomCalibrationEnabled", enabled ? "1" : "0")
        ])
    }

    // MARK: - GroupRenderingControl (Group Volume & Mute)

    public func getGroupVolume(coordinator: SonosSpeaker) async throws -> Int {
        let res = try await soap.invoke(speaker: coordinator, service: .groupRenderingControl, action: "GetGroupVolume", arguments: [
            ("InstanceID", "0")
        ])
        return Int(res["CurrentVolume"] ?? "0") ?? 0
    }

    public func setGroupVolume(coordinator: SonosSpeaker, volume: Int) async throws {
        let clamped = min(100, max(0, volume))
        _ = try await soap.invoke(speaker: coordinator, service: .groupRenderingControl, action: "SetGroupVolume", arguments: [
            ("InstanceID", "0"),
            ("DesiredVolume", "\(clamped)")
        ])
    }

    public func setRelativeGroupVolume(coordinator: SonosSpeaker, adjustment: Int) async throws -> Int {
        let res = try await soap.invoke(speaker: coordinator, service: .groupRenderingControl, action: "SetRelativeGroupVolume", arguments: [
            ("InstanceID", "0"),
            ("Adjustment", "\(adjustment)")
        ])
        return Int(res["NewVolume"] ?? "0") ?? 0
    }

    public func getGroupMute(coordinator: SonosSpeaker) async throws -> Bool {
        let res = try await soap.invoke(speaker: coordinator, service: .groupRenderingControl, action: "GetGroupMute", arguments: [
            ("InstanceID", "0")
        ])
        return res["CurrentMute"] == "1"
    }

    public func setGroupMute(coordinator: SonosSpeaker, muted: Bool) async throws {
        _ = try await soap.invoke(speaker: coordinator, service: .groupRenderingControl, action: "SetGroupMute", arguments: [
            ("InstanceID", "0"),
            ("DesiredMute", muted ? "1" : "0")
        ])
    }

    // MARK: - DeviceProperties (Hardware Settings)

    public func setZoneName(speaker: SonosSpeaker, roomName: String) async throws {
        _ = try await soap.invoke(speaker: speaker, service: .deviceProperties, action: "SetZoneAttributes", arguments: [
            ("DesiredZoneName", roomName),
            ("DesiredIcon", ""),
            ("DesiredConfiguration", "")
        ])
    }

    public func getLEDState(speaker: SonosSpeaker) async throws -> Bool {
        let res = try await soap.invoke(speaker: speaker, service: .deviceProperties, action: "GetLEDState")
        return res["CurrentLEDState"] == "On"
    }

    public func setLEDState(speaker: SonosSpeaker, enabled: Bool) async throws {
        _ = try await soap.invoke(speaker: speaker, service: .deviceProperties, action: "SetLEDState", arguments: [
            ("DesiredLEDState", enabled ? "On" : "Off")
        ])
    }

    public func getButtonLockState(speaker: SonosSpeaker) async throws -> Bool {
        let res = try await soap.invoke(speaker: speaker, service: .deviceProperties, action: "GetButtonLockState")
        return res["CurrentButtonLockState"] == "On"
    }

    public func setButtonLockState(speaker: SonosSpeaker, locked: Bool) async throws {
        _ = try await soap.invoke(speaker: speaker, service: .deviceProperties, action: "SetButtonLockState", arguments: [
            ("DesiredButtonLockState", locked ? "On" : "Off")
        ])
    }

    public func getAutoplayRoomUUID(speaker: SonosSpeaker) async throws -> String {
        let res = try await soap.invoke(speaker: speaker, service: .deviceProperties, action: "GetAutoplayRoomUUID", arguments: [
            ("Source", "TV")
        ])
        return res["RoomUUID"] ?? ""
    }

    public func setAutoplayRoomUUID(speaker: SonosSpeaker, roomUUID: String) async throws {
        _ = try await soap.invoke(speaker: speaker, service: .deviceProperties, action: "SetAutoplayRoomUUID", arguments: [
            ("RoomUUID", roomUUID),
            ("Source", "TV")
        ])
    }

    public func getAutoplayVolume(speaker: SonosSpeaker) async throws -> Int {
        let res = try await soap.invoke(speaker: speaker, service: .deviceProperties, action: "GetAutoplayVolume", arguments: [
            ("Source", "TV")
        ])
        return Int(res["CurrentVolume"] ?? "25") ?? 25
    }

    public func setAutoplayVolume(speaker: SonosSpeaker, volume: Int) async throws {
        let clamped = min(100, max(0, volume))
        _ = try await soap.invoke(speaker: speaker, service: .deviceProperties, action: "SetAutoplayVolume", arguments: [
            ("Volume", "\(clamped)"),
            ("Source", "TV")
        ])
    }

    public func getAutoplayLinkedZones(speaker: SonosSpeaker) async throws -> Bool {
        let res = try await soap.invoke(speaker: speaker, service: .deviceProperties, action: "GetAutoplayLinkedZones", arguments: [
            ("Source", "TV")
        ])
        return res["IncludeLinkedZones"] == "1"
    }

    public func setAutoplayLinkedZones(speaker: SonosSpeaker, includeLinked: Bool) async throws {
        _ = try await soap.invoke(speaker: speaker, service: .deviceProperties, action: "SetAutoplayLinkedZones", arguments: [
            ("IncludeLinkedZones", includeLinked ? "1" : "0"),
            ("Source", "TV")
        ])
    }

    // MARK: - ContentDirectory (Favorites, Playlists, Queue, Local Library)

    public func browse(
        speaker: SonosSpeaker,
        objectID: String,
        startIndex: Int = 0,
        count: Int = 100
    ) async throws -> BrowseResult {
        let res = try await soap.invoke(speaker: speaker, service: .contentDirectory, action: "Browse", arguments: [
            ("ObjectID", objectID),
            ("BrowseFlag", "BrowseDirectChildren"),
            ("Filter", "*"),
            ("StartingIndex", "\(startIndex)"),
            ("RequestedCount", "\(count)"),
            ("SortCriteria", "")
        ])
        let items = XMLHelpers.parseDIDLLite(res["Result"] ?? "")
        let returned = Int(res["NumberReturned"] ?? "") ?? items.count
        let total = Int(res["TotalMatches"] ?? "") ?? items.count
        return BrowseResult(items: items, numberReturned: returned, totalMatches: total)
    }

    // MARK: - AlarmClock

    public func listAlarms(speaker: SonosSpeaker) async throws -> [SonosAlarm] {
        let res = try await soap.invoke(speaker: speaker, service: .alarmClock, action: "ListAlarms")
        return XMLHelpers.parseAlarms(res["CurrentAlarmList"] ?? "")
    }

    public func createAlarm(speaker: SonosSpeaker, alarm: SonosAlarm) async throws -> String {
        let res = try await soap.invoke(speaker: speaker, service: .alarmClock, action: "CreateAlarm", arguments: [
            ("StartLocalTime", alarm.startLocalTime),
            ("Duration", alarm.duration),
            ("Recurrence", alarm.recurrence),
            ("Enabled", alarm.enabled ? "1" : "0"),
            ("RoomUUID", alarm.roomUUID),
            ("ProgramURI", alarm.programURI),
            ("ProgramMetaData", alarm.programMetaData),
            ("PlayMode", alarm.playMode.rawValue),
            ("Volume", "\(min(100, max(0, alarm.volume)))"),
            ("IncludeLinkedZones", alarm.includeLinkedZones ? "1" : "0")
        ])
        return res["AssignedID"] ?? "0"
    }

    public func updateAlarm(speaker: SonosSpeaker, alarm: SonosAlarm) async throws {
        _ = try await soap.invoke(speaker: speaker, service: .alarmClock, action: "UpdateAlarm", arguments: [
            ("ID", alarm.id),
            ("StartLocalTime", alarm.startLocalTime),
            ("Duration", alarm.duration),
            ("Recurrence", alarm.recurrence),
            ("Enabled", alarm.enabled ? "1" : "0"),
            ("RoomUUID", alarm.roomUUID),
            ("ProgramURI", alarm.programURI),
            ("ProgramMetaData", alarm.programMetaData),
            ("PlayMode", alarm.playMode.rawValue),
            ("Volume", "\(min(100, max(0, alarm.volume)))"),
            ("IncludeLinkedZones", alarm.includeLinkedZones ? "1" : "0")
        ])
    }

    public func destroyAlarm(speaker: SonosSpeaker, alarmID: String) async throws {
        _ = try await soap.invoke(speaker: speaker, service: .alarmClock, action: "DestroyAlarm", arguments: [
            ("ID", alarmID)
        ])
    }

    // MARK: - AudioIn / Line-In & TV

    public func switchToLineIn(coordinator: SonosSpeaker, sourceSpeaker: SonosSpeaker? = nil) async throws {
        let src = sourceSpeaker ?? coordinator
        try await setAVTransportURI(coordinator: coordinator, uri: src.lineInURI, metadata: "")
        try await play(coordinator: coordinator)
    }

    public func switchToHomeTheaterTV(soundbar: SonosSpeaker) async throws {
        try await setAVTransportURI(coordinator: soundbar, uri: soundbar.homeTheaterTVURI, metadata: "")
    }

    public func getLineInLevel(speaker: SonosSpeaker) async throws -> Int {
        let res = try await soap.invoke(speaker: speaker, service: .audioIn, action: "GetLineInLevel")
        return Int(res["CurrentLeftLineInLevel"] ?? "2") ?? 2
    }

    public func setLineInLevel(speaker: SonosSpeaker, level: Int) async throws {
        let clamped = min(10, max(1, level))
        _ = try await soap.invoke(speaker: speaker, service: .audioIn, action: "SetLineInLevel", arguments: [
            ("DesiredLeftLineInLevel", "\(clamped)"),
            ("DesiredRightLineInLevel", "\(clamped)")
        ])
    }
}

