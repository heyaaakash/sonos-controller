import Foundation
import Observation
import AppKit
import ServiceManagement

@MainActor
@Observable
public final class SonosController {
    // MARK: - Observable State
    public var speakers: [SonosSpeaker] = []
    public var groups: [SonosGroup] = []
    public var selectedGroupID: String?
    public var selectedSpeakerUUID: String?

    public var groupStates: [String: GroupPlaybackState] = [:]
    public var speakerAudioStates: [String: SpeakerAudioState] = [:]
    public var queueItems: [ContentItem] = []
    public var browseItems: [ContentItem] = []
    public var browseBreadcrumbs: [(id: String, title: String)] = [("FV:2", "Sonos Favorites")]
    public var alarms: [SonosAlarm] = []

    public var isDiscovering = false
    public var isScanningSubnet = false
    public var isAdjustingVolume = false
    public var lastError: String?
    public var statusMessage: String?
    public var diagnostics: [DiagnosticEvent] = []

    // Mac Audio Streaming State
    public var isStreamingMacAudio = false
    public var streamTargetGroupID: String?
    public var streamBitDepth: StreamBitDepth = .bit16
    public var muteMacSpeakersWhileStreaming = true
    public var autoReconnectStream = true
    public var captureScope: AudioCaptureScope = .allSystemAudio
    public var runningAudioApps: [RunningAudioApp] = []
    public var audioLevel: Float = 0
    public var streamURLDisplay: String = ""
    public var connectedStreamClients: Int = 0
    public var launchAtLogin = false
    public var macNowPlaying: MacNowPlayingMetadata?

    // Saved Scenes & Custom Radio
    public var savedScenes: [SonosScene] = []
    public var customRadioStations: [CustomRadioStation] = []

    // MARK: - Services
    public let services: SonosServiceClient
    private let discovery: SonosDiscovery
    private let gena: GENAServer
    private let broadcastHub: AudioBroadcastHub
    private let audioCapturer: SystemAudioCapturer
    private let httpAudioServer: LocalAudioHTTPServer
    private let nowPlayingBridge = NowPlayingBridge()
    private let mediaMetadataFetcher = MacMediaMetadataFetcher()

    private var refreshTask: Task<Void, Never>?
    private var meterTask: Task<Void, Never>?
    private var macMetaTask: Task<Void, Never>?
    private var streamStartedAt: Date = .distantPast
    private var lastAutoReconnectAt: Date = .distantPast
    private let seedIPsDefaultsKey = "sonos.savedSpeakerIPs"
    private let scenesDefaultsKey = "sonos.savedScenes"
    private let radioDefaultsKey = "sonos.customRadioStations"

    public init(isolatedPreview: Bool = false) {
        let soap = SOAPClient()
        let svc = SonosServiceClient(soap: soap)
        self.services = svc
        self.discovery = SonosDiscovery(serviceClient: svc)
        self.gena = GENAServer()
        self.broadcastHub = AudioBroadcastHub()
        self.audioCapturer = SystemAudioCapturer(hub: broadcastHub)
        self.httpAudioServer = LocalAudioHTTPServer(hub: broadcastHub)

        if !isolatedPreview {
            setupLoggingAndCallbacks()
            loadPersistedUserData()
            refreshRunningAudioApps()
            refreshLaunchAtLoginState()
        }
    }

    private func setupLoggingAndCallbacks() {
        Task { [weak self] in
            guard let self else { return }
            await services.soap.setLogHandler { [weak self] event in
                Task { @MainActor in self?.appendLog(event) }
            }
            await discovery.setLogHandler { [weak self] event in
                Task { @MainActor in self?.appendLog(event) }
            }
            await httpAudioServer.setLogHandler { [weak self] event in
                Task { @MainActor in self?.appendLog(event) }
            }
            await mediaMetadataFetcher.setLogHandler { [weak self] event in
                Task { @MainActor in self?.appendLog(event) }
            }
            await gena.setHandlers(
                onEvent: { [weak self] event in
                    Task { @MainActor in self?.handleGENAEvent(event) }
                },
                onLog: { [weak self] event in
                    Task { @MainActor in self?.appendLog(event) }
                }
            )
        }

        nowPlayingBridge.configure { [weak self] cmd in
            Task { @MainActor in await self?.handleMediaTransportCommand(cmd) }
        }
    }

    // MARK: - Computed Helpers

    public var visibleSpeakers: [SonosSpeaker] {
        speakers.filter { !$0.isInvisible }.sorted { $0.roomName < $1.roomName }
    }

    public var selectedGroup: SonosGroup? {
        if let id = selectedGroupID, let found = groups.first(where: { $0.id == id }) {
            return found
        }
        return groups.first
    }

    public var selectedCoordinator: SonosSpeaker? {
        selectedGroup?.coordinator
    }

    public var selectedSpeaker: SonosSpeaker? {
        if let uuid = selectedSpeakerUUID, let spk = speakers.first(where: { $0.uuid == uuid }) {
            return spk
        }
        return selectedCoordinator ?? visibleSpeakers.first
    }

    public var selectedPlayback: GroupPlaybackState {
        guard let id = selectedGroup?.id else { return GroupPlaybackState() }
        return groupStates[id] ?? GroupPlaybackState()
    }

    public var activeDisplayMetadata: (
        title: String,
        artist: String,
        album: String,
        durationSeconds: Int,
        elapsedSeconds: Int,
        macArtworkData: Data?,
        sonosArtURL: URL?,
        isMacLive: Bool
    ) {
        let isMacLive = isStreamingMacAudio && streamTargetGroupID == selectedGroup?.id
        if isMacLive {
            if let mac = macNowPlaying, !mac.title.isEmpty {
                return (
                    title: mac.title,
                    artist: mac.artist.isEmpty ? mac.sourceApp : mac.artist,
                    album: mac.album.isEmpty ? "\(streamBitDepth.label) • Local Wi-Fi" : mac.album,
                    durationSeconds: mac.durationSeconds,
                    elapsedSeconds: mac.elapsedSeconds,
                    macArtworkData: mac.artworkData,
                    sonosArtURL: nil,
                    isMacLive: true
                )
            }
            return (
                title: "Mac System Audio",
                artist: Host.current().localizedName ?? "Mac",
                album: "\(streamBitDepth.label) • Local Wi-Fi",
                durationSeconds: 0,
                elapsedSeconds: 0,
                macArtworkData: nil,
                sonosArtURL: nil,
                isMacLive: true
            )
        }

        let playback = selectedPlayback
        let meta = playback.position.metadata
        let artURL = meta.resolvedAlbumArtURL(speakerBaseURL: selectedCoordinator?.baseURL)
        return (
            title: meta.title,
            artist: meta.artist,
            album: meta.album,
            durationSeconds: playback.position.durationSeconds,
            elapsedSeconds: playback.position.elapsedSeconds,
            macArtworkData: nil,
            sonosArtURL: artURL,
            isMacLive: false
        )
    }

    public func audioState(for speaker: SonosSpeaker?) -> SpeakerAudioState {
        guard let speaker else { return SpeakerAudioState() }
        return speakerAudioStates[speaker.uuid] ?? SpeakerAudioState()
    }

    // MARK: - Lifecycle & Discovery

    public func start() {
        Task {
            await refreshDiscovery()
            startPollingLoop()
        }
    }

    public func shutdown() {
        refreshTask?.cancel()
        meterTask?.cancel()
        macMetaTask?.cancel()
        nowPlayingBridge.clear()
        audioCapturer.stop()
        broadcastHub.stopAll()
        Task {
            await httpAudioServer.stop()
            await gena.stop()
        }
    }

    public func refreshDiscovery() async {
        guard !isDiscovering else { return }
        isDiscovering = true
        defer { isDiscovering = false }

        let savedIPs = UserDefaults.standard.stringArray(forKey: seedIPsDefaultsKey) ?? []
        let result = await discovery.discover(timeoutSeconds: 2.5, seedIPs: savedIPs)
        applyTopology(speakers: result.speakers, groups: result.groups)

        if !result.speakers.isEmpty {
            await refreshSelectedGroupDetails()
            await subscribeAllGENA()
        }
    }

    public func scanSubnet() async {
        guard !isScanningSubnet else { return }
        isScanningSubnet = true
        defer { isScanningSubnet = false }

        let result = await discovery.scanLocalSubnet()
        applyTopology(speakers: result.speakers, groups: result.groups)
        if !result.speakers.isEmpty {
            await refreshSelectedGroupDetails()
            await subscribeAllGENA()
        } else {
            lastError = "No Sonos speakers responded on the local Wi-Fi subnet. Verify both devices share the same Wi-Fi network and Local Network access is enabled."
        }
    }

    public func connectManualIP(_ ip: String) async {
        let trimmed = ip.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let result = await discovery.probeIP(trimmed)
        if result.speakers.isEmpty {
            lastError = "Could not connect to Sonos speaker at \(trimmed):1400."
        } else {
            lastError = nil
            applyTopology(speakers: result.speakers, groups: result.groups)
            await refreshSelectedGroupDetails()
            await subscribeAllGENA()
        }
    }

    private func applyTopology(speakers newSpeakers: [SonosSpeaker], groups newGroups: [SonosGroup]) {
        guard !newSpeakers.isEmpty else { return }
        self.speakers = newSpeakers
        self.groups = newGroups.isEmpty
            ? newSpeakers.filter { !$0.isInvisible }.map { SonosGroup(groupID: $0.uuid, coordinatorUUID: $0.uuid, members: [$0]) }
            : newGroups

        let ips = Array(Set(newSpeakers.map(\.ip)))
        UserDefaults.standard.set(ips, forKey: seedIPsDefaultsKey)

        if selectedGroupID == nil || !self.groups.contains(where: { $0.id == selectedGroupID }) {
            selectedGroupID = self.groups.first?.id
        }
        if selectedSpeakerUUID == nil || !self.speakers.contains(where: { $0.uuid == selectedSpeakerUUID }) {
            selectedSpeakerUUID = selectedCoordinator?.uuid ?? visibleSpeakers.first?.uuid
        }
    }

    private func startPollingLoop() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.5))
                guard !Task.isCancelled, let self else { break }
                await self.refreshAllGroupSummaries()
                await self.refreshSelectedGroupDetails(includeEQAndHardware: false)
            }
        }
    }

    private func subscribeAllGENA() async {
        for group in groups {
            if let coord = group.coordinator {
                await gena.subscribe(speaker: coord, service: .zoneGroupTopology)
                await gena.subscribe(speaker: coord, service: .avTransport)
                await gena.subscribe(speaker: coord, service: .groupRenderingControl)
                await gena.subscribe(speaker: coord, service: .alarmClock)
            }
            for member in group.visibleMembers {
                await gena.subscribe(speaker: member, service: .renderingControl)
            }
        }
    }

    private func handleGENAEvent(_ event: GENAEvent) {
        switch event {
        case .zoneGroupTopologyChanged(_, let xml):
            let existing = Dictionary(uniqueKeysWithValues: speakers.map { ($0.uuid, $0) })
            let parsed = XMLHelpers.parseZoneGroupState(xml, existingSpeakers: existing)
            if !parsed.isEmpty {
                applyTopology(speakers: parsed.flatMap(\.members), groups: parsed)
            }
        case .avTransportChanged(let uuid, _):
            if let group = groups.first(where: { $0.coordinatorUUID == uuid }) {
                Task { await refreshGroupState(group) }
            }
        case .renderingControlChanged(let uuid, _):
            if let spk = speakers.first(where: { $0.uuid == uuid }) {
                Task { await refreshSpeakerVolume(spk) }
            }
        case .groupRenderingControlChanged(let uuid, let tags):
            if let group = groups.first(where: { $0.coordinatorUUID == uuid }) {
                var st = groupStates[group.id] ?? GroupPlaybackState()
                if let vol = Int(tags["GroupVolume"] ?? "") { st.groupVolume = vol }
                if let mut = tags["GroupMute"] { st.groupMuted = (mut == "1") }
                groupStates[group.id] = st
            }
        case .alarmClockChanged:
            Task { await loadAlarms() }
        }
    }

    // MARK: - State Refresh

    public func refreshAllGroupSummaries() async {
        for group in groups {
            await refreshGroupState(group)
        }
    }

    public func refreshGroupState(_ group: SonosGroup) async {
        guard let coord = group.coordinator else { return }
        var state = groupStates[group.id] ?? GroupPlaybackState()

        if let transport = try? await services.getTransportInfo(coordinator: coord) {
            state.transportState = transport
        }
        if let pos = try? await services.getPositionInfo(coordinator: coord) {
            state.position = pos
        }
        if let media = try? await services.getMediaInfo(coordinator: coord) {
            state.currentURI = media.uri
            state.currentURIMetadata = media.metadata
            state.queueCount = media.trackCount

            // Merge CurrentURIMetaData fallback when TrackMetaData lacks title/artist/art (e.g. radio streams).
            var merged = state.position.metadata
            if merged.title.isEmpty { merged.title = media.metadata.title }
            if merged.artist.isEmpty { merged.artist = media.metadata.artist }
            if merged.album.isEmpty { merged.album = media.metadata.album }
            if merged.albumArtURI == nil { merged.albumArtURI = media.metadata.albumArtURI }
            state.position.metadata = merged
        }
        if let mode = try? await services.getPlayMode(coordinator: coord) {
            state.playMode = mode
        }
        if let xfade = try? await services.getCrossfadeMode(coordinator: coord) {
            state.crossfade = xfade
        }
        if let sleep = try? await services.getRemainingSleepTimer(coordinator: coord) {
            state.sleepTimerRemaining = sleep
        }
        if let gVol = try? await services.getGroupVolume(coordinator: coord), !isAdjustingVolume {
            state.groupVolume = gVol
        }
        if let gMute = try? await services.getGroupMute(coordinator: coord) {
            state.groupMuted = gMute
        }

        groupStates[group.id] = state

        if group.id == selectedGroup?.id {
            nowPlayingBridge.update(
                roomName: group.displayName,
                playback: state,
                isStreamingMacAudio: isStreamingMacAudio && streamTargetGroupID == group.id
            )
        }

        // Stream watchdog: recover if Sonos drops stream unexpectedly while Mac audio is active.
        if isStreamingMacAudio,
           autoReconnectStream,
           streamTargetGroupID == group.id,
           (state.transportState == .stopped || state.transportState == .noMediaPresent),
           Date().timeIntervalSince(streamStartedAt) > 6.0,
           Date().timeIntervalSince(lastAutoReconnectAt) > 8.0 {
            lastAutoReconnectAt = Date()
            appendLog(DiagnosticEvent(category: "Watchdog", message: "Stream dropped (\(state.transportState.rawValue)); reconnecting..."))
            await startMacAudioStream()
        }
    }

    public func refreshSpeakerVolume(_ speaker: SonosSpeaker) async {
        var audio = speakerAudioStates[speaker.uuid] ?? SpeakerAudioState()
        if let vol = try? await services.getVolume(speaker: speaker), !isAdjustingVolume { audio.volume = vol }
        if let mute = try? await services.getMute(speaker: speaker) { audio.isMuted = mute }
        speakerAudioStates[speaker.uuid] = audio
    }

    public func refreshSelectedGroupDetails(includeEQAndHardware: Bool = true) async {
        if let group = selectedGroup {
            await refreshGroupState(group)
            for member in group.visibleMembers {
                await refreshSpeakerVolume(member)
            }
            if let coord = group.coordinator,
               let queue = try? await services.browse(speaker: coord, objectID: "Q:0", startIndex: 0, count: 200) {
                self.queueItems = queue.items
            }
        }
        if includeEQAndHardware, let spk = selectedSpeaker {
            await refreshSpeakerEQAndHardware(spk)
        }
    }

    public func refreshSpeakerEQAndHardware(_ speaker: SonosSpeaker) async {
        var audio = speakerAudioStates[speaker.uuid] ?? SpeakerAudioState()
        if let vol = try? await services.getVolume(speaker: speaker) { audio.volume = vol }
        if let mute = try? await services.getMute(speaker: speaker) { audio.isMuted = mute }
        if let bass = try? await services.getBass(speaker: speaker) { audio.bass = bass }
        if let treble = try? await services.getTreble(speaker: speaker) { audio.treble = treble }
        if let loud = try? await services.getLoudness(speaker: speaker) { audio.loudness = loud }
        if let led = try? await services.getLEDState(speaker: speaker) { audio.ledEnabled = led }
        if let locked = try? await services.getButtonLockState(speaker: speaker) { audio.buttonsLocked = locked }
        if let cal = try? await services.getRoomCalibrationStatus(speaker: speaker) { audio.roomCalibrationEnabled = cal }
        if let bal = try? await services.getBalance(speaker: speaker) { audio.balance = bal }
        if speaker.supportsLineIn, let lineLevel = try? await services.getLineInLevel(speaker: speaker) {
            audio.lineInLevel = lineLevel
        }

        if speaker.isSoundbar {
            if let v = try? await services.getEQ(speaker: speaker, eqType: "NightMode") { audio.nightMode = (v == 1) }
            if let v = try? await services.getEQ(speaker: speaker, eqType: "DialogLevel") { audio.dialogLevel = (v == 1) }
            if let v = try? await services.getEQ(speaker: speaker, eqType: "AudioDelay") { audio.audioDelay = v }
            if let room = try? await services.getAutoplayRoomUUID(speaker: speaker) { audio.autoplayRoomUUID = room }
            if let apVol = try? await services.getAutoplayVolume(speaker: speaker) { audio.autoplayVolume = apVol }
            if let linked = try? await services.getAutoplayLinkedZones(speaker: speaker) { audio.autoplayLinkedZones = linked }
        }
        if speaker.hasSubBonded {
            if let v = try? await services.getEQ(speaker: speaker, eqType: "SubEnabled") { audio.subEnabled = (v == 1) }
            if let v = try? await services.getEQ(speaker: speaker, eqType: "SubGain") { audio.subGain = v }
        }
        if speaker.hasSurroundsBonded {
            if let v = try? await services.getEQ(speaker: speaker, eqType: "SurroundEnabled") { audio.surroundEnabled = (v == 1) }
            if let v = try? await services.getEQ(speaker: speaker, eqType: "SurroundLevel") { audio.surroundLevel = v }
            if let v = try? await services.getEQ(speaker: speaker, eqType: "MusicSurroundLevel") { audio.musicSurroundLevel = v }
            if let v = try? await services.getEQ(speaker: speaker, eqType: "SurroundMode") { audio.surroundModeFull = (v == 1) }
        }

        speakerAudioStates[speaker.uuid] = audio
    }

    // MARK: - Mac System Audio Streaming

    public func toggleMacAudioStream() async {
        if isStreamingMacAudio {
            await stopMacAudioStream()
        } else {
            await startMacAudioStream()
        }
    }

    public func startMacAudioStream() async {
        guard let group = selectedGroup, let coord = group.coordinator else {
            lastError = "Select or discover a Sonos speaker first before streaming Mac audio."
            return
        }
        guard let localIP = NetworkInterfaces.bestLocalIP(forTargetIP: coord.ip) else {
            lastError = "No active Wi-Fi IPv4 interface found."
            return
        }

        do {
            lastError = nil
            await refreshMacNowPlaying()
            let port = try await httpAudioServer.start()
            try audioCapturer.start(
                muteLocalSpeakers: muteMacSpeakersWhileStreaming,
                bitDepth: streamBitDepth,
                scope: captureScope
            )

            let streamURL = "http://\(localIP):\(port)/stream.wav"
            let artURL = "http://\(localIP):\(port)/artwork.png"
            let sourceLabel: String = {
                if let macTitle = macNowPlaying?.title, !macTitle.isEmpty {
                    return macTitle
                }
                switch captureScope {
                case .allSystemAudio: return "Mac System Audio"
                case .selectedApps(let pids):
                    let names = runningAudioApps.filter { pids.contains($0.pid) }.map(\.name)
                    return names.isEmpty ? "Mac App Audio" : names.joined(separator: ", ")
                }
            }()
            let artistLabel = macNowPlaying?.artist.isEmpty == false
                ? macNowPlaying!.artist
                : (Host.current().localizedName ?? "Mac")
            let didl = XMLHelpers.buildStreamDIDL(
                title: sourceLabel,
                artist: artistLabel,
                album: macNowPlaying?.album.isEmpty == false ? macNowPlaying!.album : "\(streamBitDepth.label) • Local Wi-Fi",
                streamURL: streamURL,
                artURL: artURL,
                mimeType: "audio/wav"
            )

            try await services.setAVTransportURI(coordinator: coord, uri: streamURL, metadata: didl)
            try await services.play(coordinator: coord)

            streamStartedAt = Date()
            isStreamingMacAudio = true
            streamTargetGroupID = group.id
            streamURLDisplay = streamURL
            statusMessage = "Streaming \(sourceLabel) to \(group.displayName)"
            nowPlayingBridge.clear()
            startLevelMeterLoop()
            startMacMetadataLoop()
            await refreshGroupState(group)
        } catch {
            audioCapturer.stop()
            isStreamingMacAudio = false
            streamTargetGroupID = nil
            lastError = error.localizedDescription
        }
    }

    public func refreshRunningAudioApps() {
        runningAudioApps = SystemAudioCapturer.runningAudioCandidateApps()
    }

    public func setCaptureScope(_ scope: AudioCaptureScope) async {
        captureScope = scope
        if isStreamingMacAudio {
            await startMacAudioStream()
        }
    }

    public func toggleAppInCaptureScope(_ pid: pid_t) async {
        var current: Set<pid_t>
        switch captureScope {
        case .allSystemAudio:
            current = [pid]
        case .selectedApps(let existing):
            current = existing
            if current.contains(pid) {
                current.remove(pid)
            } else {
                current.insert(pid)
            }
        }
        let nextScope: AudioCaptureScope = current.isEmpty ? .allSystemAudio : .selectedApps(current)
        await setCaptureScope(nextScope)
    }

    public func stopMacAudioStream() async {
        meterTask?.cancel()
        meterTask = nil
        macMetaTask?.cancel()
        macMetaTask = nil
        macNowPlaying = nil
        await httpAudioServer.setDynamicArtwork(nil)
        audioLevel = 0
        audioCapturer.stop()
        broadcastHub.stopAll()
        await httpAudioServer.stop()

        if let targetID = streamTargetGroupID,
           let group = groups.first(where: { $0.id == targetID }),
           let coord = group.coordinator {
            try? await services.stop(coordinator: coord)
        }

        isStreamingMacAudio = false
        streamTargetGroupID = nil
        streamURLDisplay = ""
        connectedStreamClients = 0
        statusMessage = "Mac audio stream stopped."
        if let group = selectedGroup {
            await refreshGroupState(group)
        }
    }

    public func setMuteMacSpeakers(_ mute: Bool) async {
        muteMacSpeakersWhileStreaming = mute
        if isStreamingMacAudio {
            await startMacAudioStream()
        }
    }

    public func setStreamBitDepth(_ depth: StreamBitDepth) async {
        streamBitDepth = depth
        if isStreamingMacAudio {
            await startMacAudioStream()
        }
    }

    private func startLevelMeterLoop() {
        meterTask?.cancel()
        meterTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(80))
                guard !Task.isCancelled, let self, self.isStreamingMacAudio else { break }
                self.audioLevel = self.broadcastHub.level()
                self.connectedStreamClients = await self.httpAudioServer.activeClientCount()
            }
        }
    }

    public func refreshMacNowPlaying() async {
        let fetched = await mediaMetadataFetcher.fetchNowPlaying()
        self.macNowPlaying = fetched
        await httpAudioServer.setDynamicArtwork(fetched?.artworkData)
    }

    private func startMacMetadataLoop() {
        macMetaTask?.cancel()
        macMetaTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled, let self, self.isStreamingMacAudio else { break }
                await self.refreshMacNowPlaying()
            }
        }
    }

    // MARK: - Control Center Transport Commands

    private func handleMediaTransportCommand(_ command: MediaTransportCommand) async {
        switch command {
        case .playPause:
            await togglePlayPause()
        case .nextTrack:
            await nextTrack()
        case .previousTrack:
            await previousTrack()
        }
    }

    // MARK: - Transport Controls

    public func togglePlayPause() async {
        guard let coord = selectedCoordinator else { return }
        await performAction {
            if selectedPlayback.transportState == .playing {
                try await services.pause(coordinator: coord)
            } else {
                try await services.play(coordinator: coord)
            }
            if let group = selectedGroup { await refreshGroupState(group) }
        }
    }

    public func stopPlayback() async {
        if isStreamingMacAudio && streamTargetGroupID == selectedGroup?.id {
            await stopMacAudioStream()
            return
        }
        guard let coord = selectedCoordinator else { return }
        await performAction {
            try await services.stop(coordinator: coord)
            if let group = selectedGroup { await refreshGroupState(group) }
        }
    }

    public func nextTrack() async {
        guard let coord = selectedCoordinator else { return }
        await performAction {
            try await services.next(coordinator: coord)
            if let group = selectedGroup { await refreshGroupState(group) }
        }
    }

    public func previousTrack() async {
        guard let coord = selectedCoordinator else { return }
        await performAction {
            try await services.previous(coordinator: coord)
            if let group = selectedGroup { await refreshGroupState(group) }
        }
    }

    public func seek(toSeconds seconds: Int) async {
        guard let coord = selectedCoordinator else { return }
        await performAction {
            try await services.seek(coordinator: coord, toSeconds: seconds)
            if let group = selectedGroup { await refreshGroupState(group) }
        }
    }

    public func toggleShuffle() async {
        guard selectedCoordinator != nil else { return }
        let current = selectedPlayback.playMode
        let next = PlayMode.from(shuffle: !current.isShuffled, repeatMode: current.repeatMode)
        await setPlayMode(next)
    }

    public func cycleRepeatMode() async {
        guard let coord = selectedCoordinator else { return }
        let current = selectedPlayback.playMode
        let nextRepeat: RepeatMode = switch current.repeatMode {
        case .off: .all
        case .all: .one
        case .one: .off
        }
        let next = PlayMode.from(shuffle: current.isShuffled, repeatMode: nextRepeat)
        _ = coord
        await setPlayMode(next)
    }

    public func setPlayMode(_ mode: PlayMode) async {
        guard let coord = selectedCoordinator else { return }
        await performAction {
            try await services.setPlayMode(coordinator: coord, mode: mode)
            if let group = selectedGroup { await refreshGroupState(group) }
        }
    }

    public func setCrossfade(_ enabled: Bool) async {
        guard let coord = selectedCoordinator else { return }
        await performAction {
            try await services.setCrossfadeMode(coordinator: coord, enabled: enabled)
            if let group = selectedGroup { await refreshGroupState(group) }
        }
    }

    public func setSleepTimer(minutes: Int?) async {
        guard let coord = selectedCoordinator else { return }
        await performAction {
            try await services.configureSleepTimer(coordinator: coord, durationSeconds: minutes.map { $0 * 60 })
            if let group = selectedGroup { await refreshGroupState(group) }
        }
    }

    // MARK: - Volume & EQ Controls

    private var groupVolumeTask: Task<Void, Never>?
    private var speakerVolumeTasks: [String: Task<Void, Never>] = [:]

    public func setGroupVolume(_ volume: Int, immediate: Bool = false) async {
        guard let group = selectedGroup, let coord = group.coordinator else { return }
        let clamped = min(100, max(0, volume))
        var st = groupStates[group.id] ?? GroupPlaybackState()
        st.groupVolume = clamped
        groupStates[group.id] = st

        groupVolumeTask?.cancel()
        groupVolumeTask = Task { [weak self] in
            if !immediate {
                try? await Task.sleep(for: .milliseconds(55))
            }
            guard !Task.isCancelled, let self else { return }
            await self.performAction {
                try await self.services.setGroupVolume(coordinator: coord, volume: clamped)
            }
        }
    }

    public func setGroupMute(_ muted: Bool) async {
        guard let group = selectedGroup, let coord = group.coordinator else { return }
        var st = groupStates[group.id] ?? GroupPlaybackState()
        st.groupMuted = muted
        groupStates[group.id] = st
        await performAction {
            try await services.setGroupMute(coordinator: coord, muted: muted)
        }
    }

    public func setSpeakerVolume(_ speaker: SonosSpeaker, volume: Int, immediate: Bool = false) async {
        let clamped = min(100, max(0, volume))
        var audio = speakerAudioStates[speaker.uuid] ?? SpeakerAudioState()
        audio.volume = clamped
        speakerAudioStates[speaker.uuid] = audio

        speakerVolumeTasks[speaker.uuid]?.cancel()
        speakerVolumeTasks[speaker.uuid] = Task { [weak self] in
            if !immediate {
                try? await Task.sleep(for: .milliseconds(55))
            }
            guard !Task.isCancelled, let self else { return }
            await self.performAction {
                try await self.services.setVolume(speaker: speaker, volume: clamped)
            }
        }
    }

    public func setSpeakerMute(_ speaker: SonosSpeaker, muted: Bool) async {
        var audio = speakerAudioStates[speaker.uuid] ?? SpeakerAudioState()
        audio.isMuted = muted
        speakerAudioStates[speaker.uuid] = audio
        await performAction {
            try await services.setMute(speaker: speaker, muted: muted)
        }
    }

    public func setBass(_ speaker: SonosSpeaker, value: Int) async {
        var audio = speakerAudioStates[speaker.uuid] ?? SpeakerAudioState()
        audio.bass = value
        speakerAudioStates[speaker.uuid] = audio
        await performAction { try await services.setBass(speaker: speaker, bass: value) }
    }

    public func setTreble(_ speaker: SonosSpeaker, value: Int) async {
        var audio = speakerAudioStates[speaker.uuid] ?? SpeakerAudioState()
        audio.treble = value
        speakerAudioStates[speaker.uuid] = audio
        await performAction { try await services.setTreble(speaker: speaker, treble: value) }
    }

    public func setLoudness(_ speaker: SonosSpeaker, enabled: Bool) async {
        var audio = speakerAudioStates[speaker.uuid] ?? SpeakerAudioState()
        audio.loudness = enabled
        speakerAudioStates[speaker.uuid] = audio
        await performAction { try await services.setLoudness(speaker: speaker, enabled: enabled) }
    }

    public func setEQ(_ speaker: SonosSpeaker, type: String, value: Int) async {
        await performAction {
            try await services.setEQ(speaker: speaker, eqType: type, value: value)
            await refreshSpeakerEQAndHardware(speaker)
        }
    }

    public func setTrueplay(_ speaker: SonosSpeaker, enabled: Bool) async {
        await performAction {
            try await services.setRoomCalibrationStatus(speaker: speaker, enabled: enabled)
            await refreshSpeakerEQAndHardware(speaker)
        }
    }

    // MARK: - Grouping

    public func toggleMembership(speaker: SonosSpeaker, inGroup group: SonosGroup) async {
        guard let coord = group.coordinator else { return }
        let isMember = group.members.contains(where: { $0.uuid == speaker.uuid })
        await performAction {
            if isMember {
                try await services.ungroup(speaker: speaker)
            } else {
                try await services.joinGroup(member: speaker, coordinator: coord)
            }
            try? await Task.sleep(for: .milliseconds(350))
            await refreshDiscovery()
        }
    }

    public func groupAllWithSelected() async {
        guard let coord = selectedCoordinator else { return }
        await performAction {
            for spk in visibleSpeakers where spk.uuid != coord.uuid {
                try await services.joinGroup(member: spk, coordinator: coord)
            }
            try? await Task.sleep(for: .milliseconds(400))
            await refreshDiscovery()
        }
    }

    public func ungroupAll() async {
        await performAction {
            for spk in visibleSpeakers where !spk.isCoordinator {
                try await services.ungroup(speaker: spk)
            }
            try? await Task.sleep(for: .milliseconds(400))
            await refreshDiscovery()
        }
    }

    // MARK: - Queue & Browse

    public func playQueueTrack(index1Based: Int) async {
        guard let coord = selectedCoordinator else { return }
        await performAction {
            try await services.playQueue(coordinator: coord, startingAtTrack1Based: index1Based)
            if let group = selectedGroup { await refreshGroupState(group) }
        }
    }

    public func removeQueueTrack(index1Based: Int) async {
        guard let coord = selectedCoordinator else { return }
        await performAction {
            try await services.removeTrackFromQueue(coordinator: coord, trackNumber1Based: index1Based)
            await refreshSelectedGroupDetails(includeEQAndHardware: false)
        }
    }

    public func clearQueue() async {
        guard let coord = selectedCoordinator else { return }
        await performAction {
            try await services.removeAllTracksFromQueue(coordinator: coord)
            await refreshSelectedGroupDetails(includeEQAndHardware: false)
        }
    }

    public func saveQueue(title: String) async {
        guard let coord = selectedCoordinator else { return }
        await performAction {
            try await services.saveQueue(coordinator: coord, title: title)
            statusMessage = "Saved queue as '\(title)'."
        }
    }

    public func reorderQueueTrack(fromIndex1Based: Int, toIndex1Based: Int) async {
        guard let coord = selectedCoordinator, fromIndex1Based != toIndex1Based else { return }
        await performAction {
            try await services.reorderTracksInQueue(
                coordinator: coord,
                startingIndex: fromIndex1Based,
                numberOfTracks: 1,
                insertBefore: toIndex1Based
            )
            await refreshSelectedGroupDetails(includeEQAndHardware: false)
        }
    }

    // MARK: - Local Audio Files & Custom Radio

    public func playLocalAudioFile(_ fileURL: URL, enqueueOnly: Bool = false) async {
        guard let coord = selectedCoordinator else {
            lastError = "Select a Sonos room first."
            return
        }
        guard let localIP = NetworkInterfaces.bestLocalIP(forTargetIP: coord.ip) else {
            lastError = "No active Wi-Fi IPv4 interface found."
            return
        }

        await performAction {
            let accessed = fileURL.startAccessingSecurityScopedResource()
            defer { if accessed { fileURL.stopAccessingSecurityScopedResource() } }

            let hosted = try await httpAudioServer.registerLocalFile(fileURL)
            let port = try await httpAudioServer.start()
            let url = "http://\(localIP):\(port)\(hosted.path)"
            let artURL = "http://\(localIP):\(port)/artwork.png"
            let title = fileURL.deletingPathExtension().lastPathComponent
            let didl = XMLHelpers.buildStreamDIDL(
                title: title,
                artist: "Local Mac File",
                album: fileURL.pathExtension.uppercased(),
                streamURL: url,
                artURL: artURL,
                mimeType: hosted.mimeType
            )

            if enqueueOnly {
                _ = try await services.addURIToQueue(coordinator: coord, uri: url, metadata: didl)
                statusMessage = "Added '\(title)' to queue."
                await refreshSelectedGroupDetails(includeEQAndHardware: false)
            } else {
                if isStreamingMacAudio { await stopMacAudioStream() }
                try await services.setAVTransportURI(coordinator: coord, uri: url, metadata: didl)
                try await services.play(coordinator: coord)
                if let group = selectedGroup { await refreshGroupState(group) }
            }
        }
    }

    public func addAndPlayRadioStation(name: String, urlString: String, saveStation: Bool = true) async {
        let trimmedURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedURL.isEmpty else { return }
        let stationName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? trimmedURL : name.trimmingCharacters(in: .whitespacesAndNewlines)

        if saveStation {
            let station = CustomRadioStation(name: stationName, url: trimmedURL)
            customRadioStations.insert(station, at: 0)
            saveCodable(customRadioStations, key: radioDefaultsKey)
        }
        await playRadioStreamURL(trimmedURL, title: stationName)
    }

    public func deleteRadioStation(_ station: CustomRadioStation) {
        customRadioStations.removeAll { $0.id == station.id }
        saveCodable(customRadioStations, key: radioDefaultsKey)
    }

    public func playRadioStreamURL(_ rawURL: String, title: String) async {
        guard let coord = selectedCoordinator else {
            lastError = "Select a Sonos room first."
            return
        }
        let normalizedURI: String = {
            if rawURL.hasPrefix("http://") {
                return "x-rincon-mp3radio://" + rawURL.dropFirst("http://".count)
            } else if rawURL.hasPrefix("https://") {
                return "x-rincon-mp3radio://" + rawURL.dropFirst("https://".count)
            }
            return rawURL
        }()
        await performAction {
            if isStreamingMacAudio { await stopMacAudioStream() }
            let didl = XMLHelpers.buildStreamDIDL(
                title: title,
                artist: "Internet Radio",
                album: "Custom Stream",
                streamURL: normalizedURI,
                artURL: nil,
                mimeType: "audio/mpeg"
            )
            try await services.setAVTransportURI(coordinator: coord, uri: normalizedURI, metadata: didl)
            try await services.play(coordinator: coord)
            if let group = selectedGroup { await refreshGroupState(group) }
        }
    }

    // MARK: - Scenes, Balance, Autoplay, Line-In, Launch at Login

    public func saveCurrentScene(name: String, icon: String = "sparkles") {
        guard let group = selectedGroup, let coord = group.coordinator else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        var volumes: [String: Int] = [:]
        for member in group.visibleMembers {
            volumes[member.uuid] = audioState(for: member).volume
        }
        let coordState = audioState(for: coord)
        let scene = SonosScene(
            name: trimmed,
            icon: icon,
            coordinatorUUID: coord.uuid,
            memberUUIDs: group.visibleMembers.map(\.uuid),
            speakerVolumes: volumes,
            nightMode: coord.isSoundbar ? coordState.nightMode : nil,
            dialogLevel: coord.isSoundbar ? coordState.dialogLevel : nil
        )
        savedScenes.insert(scene, at: 0)
        saveCodable(savedScenes, key: scenesDefaultsKey)
        statusMessage = "Saved scene '\(trimmed)'."
    }

    public func applyScene(_ scene: SonosScene) async {
        guard let coord = speakers.first(where: { $0.uuid == scene.coordinatorUUID }) else {
            lastError = "Scene coordinator speaker not currently online."
            return
        }
        await performAction {
            for memberUUID in scene.memberUUIDs where memberUUID != coord.uuid {
                if let member = speakers.first(where: { $0.uuid == memberUUID }) {
                    try await services.joinGroup(member: member, coordinator: coord)
                }
            }
            for (uuid, vol) in scene.speakerVolumes {
                if let spk = speakers.first(where: { $0.uuid == uuid }) {
                    try await services.setVolume(speaker: spk, volume: vol)
                }
            }
            if let night = scene.nightMode, coord.isSoundbar {
                try await services.setEQ(speaker: coord, eqType: "NightMode", value: night ? 1 : 0)
            }
            if let dialog = scene.dialogLevel, coord.isSoundbar {
                try await services.setEQ(speaker: coord, eqType: "DialogLevel", value: dialog ? 1 : 0)
            }
            try? await Task.sleep(for: .milliseconds(350))
            await refreshDiscovery()
            statusMessage = "Applied scene '\(scene.name)'."
        }
    }

    public func deleteScene(_ scene: SonosScene) {
        savedScenes.removeAll { $0.id == scene.id }
        saveCodable(savedScenes, key: scenesDefaultsKey)
    }

    public func setBalance(_ speaker: SonosSpeaker, balance: Int) async {
        var audio = speakerAudioStates[speaker.uuid] ?? SpeakerAudioState()
        audio.balance = balance
        speakerAudioStates[speaker.uuid] = audio
        await performAction { try await services.setBalance(speaker: speaker, balance: balance) }
    }

    public func setLineInLevel(_ speaker: SonosSpeaker, level: Int) async {
        var audio = speakerAudioStates[speaker.uuid] ?? SpeakerAudioState()
        audio.lineInLevel = level
        speakerAudioStates[speaker.uuid] = audio
        await performAction { try await services.setLineInLevel(speaker: speaker, level: level) }
    }

    public func rampToVolume(_ speaker: SonosSpeaker, targetVolume: Int) async {
        await performAction {
            try await services.rampToVolume(speaker: speaker, volume: targetVolume)
            await refreshSpeakerVolume(speaker)
        }
    }

    public func setAutoplay(speaker: SonosSpeaker, roomUUID: String, volume: Int, includeLinked: Bool) async {
        await performAction {
            try await services.setAutoplayRoomUUID(speaker: speaker, roomUUID: roomUUID)
            try await services.setAutoplayVolume(speaker: speaker, volume: volume)
            try await services.setAutoplayLinkedZones(speaker: speaker, includeLinked: includeLinked)
            await refreshSpeakerEQAndHardware(speaker)
        }
    }

    public func refreshLaunchAtLoginState() {
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLaunchAtLoginState()
        } catch {
            lastError = "Launch at Login update failed: \(error.localizedDescription)"
            refreshLaunchAtLoginState()
        }
    }

    private func loadPersistedUserData() {
        savedScenes = loadCodable([SonosScene].self, key: scenesDefaultsKey) ?? []
        customRadioStations = loadCodable([CustomRadioStation].self, key: radioDefaultsKey) ?? []
    }

    private func loadCodable<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func saveCodable<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    public func browseRoot(objectID: String, title: String) async {
        browseBreadcrumbs = [(objectID, title)]
        await loadBrowse(objectID: objectID)
    }

    public func browseInto(_ item: ContentItem) async {
        browseBreadcrumbs.append((item.id, item.title))
        await loadBrowse(objectID: item.id)
    }

    public func browseBack(toIndex index: Int) async {
        guard index >= 0 && index < browseBreadcrumbs.count else { return }
        browseBreadcrumbs = Array(browseBreadcrumbs.prefix(index + 1))
        await loadBrowse(objectID: browseBreadcrumbs[index].id)
    }

    public func loadBrowse(objectID: String) async {
        guard let spk = selectedCoordinator ?? visibleSpeakers.first else { return }
        await performAction {
            let res = try await services.browse(speaker: spk, objectID: objectID, startIndex: 0, count: 200)
            self.browseItems = res.items
        }
    }

    public func playContentItem(_ item: ContentItem, enqueueOnly: Bool = false, playNext: Bool = false) async {
        guard let coord = selectedCoordinator else { return }
        await performAction {
            if enqueueOnly || playNext {
                _ = try await services.addURIToQueue(
                    coordinator: coord,
                    uri: item.uri,
                    metadata: item.rawDIDL,
                    enqueueAsNext: playNext
                )
                statusMessage = playNext ? "Playing '\(item.title)' next." : "Added '\(item.title)' to queue."
                await refreshSelectedGroupDetails(includeEQAndHardware: false)
            } else if item.didlClass.contains("audioBroadcast") || item.uri.hasPrefix("x-sonosapi-stream:") || item.uri.hasPrefix("aac://") || item.uri.hasPrefix("x-rincon-mp3radio:") {
                try await services.setAVTransportURI(coordinator: coord, uri: item.uri, metadata: item.rawDIDL)
                try await services.play(coordinator: coord)
            } else {
                let firstIdx = try await services.addURIToQueue(coordinator: coord, uri: item.uri, metadata: item.rawDIDL)
                try await services.playQueue(coordinator: coord, startingAtTrack1Based: max(1, firstIdx))
            }
            if let group = selectedGroup { await refreshGroupState(group) }
        }
    }

    // MARK: - Alarms & Hardware Properties

    public func loadAlarms() async {
        guard let spk = selectedCoordinator ?? visibleSpeakers.first else { return }
        await performAction {
            self.alarms = try await services.listAlarms(speaker: spk)
        }
    }

    public func saveAlarm(_ alarm: SonosAlarm, isNew: Bool) async {
        guard let spk = selectedCoordinator ?? visibleSpeakers.first else { return }
        await performAction {
            if isNew {
                _ = try await services.createAlarm(speaker: spk, alarm: alarm)
            } else {
                try await services.updateAlarm(speaker: spk, alarm: alarm)
            }
            await loadAlarms()
        }
    }

    public func deleteAlarm(_ alarm: SonosAlarm) async {
        guard let spk = selectedCoordinator ?? visibleSpeakers.first else { return }
        await performAction {
            try await services.destroyAlarm(speaker: spk, alarmID: alarm.id)
            await loadAlarms()
        }
    }

    public func setRoomName(_ speaker: SonosSpeaker, name: String) async {
        await performAction {
            try await services.setZoneName(speaker: speaker, roomName: name)
            try? await Task.sleep(for: .milliseconds(300))
            await refreshDiscovery()
        }
    }

    public func setLED(_ speaker: SonosSpeaker, enabled: Bool) async {
        await performAction {
            try await services.setLEDState(speaker: speaker, enabled: enabled)
            await refreshSpeakerEQAndHardware(speaker)
        }
    }

    public func setButtonLock(_ speaker: SonosSpeaker, locked: Bool) async {
        await performAction {
            try await services.setButtonLockState(speaker: speaker, locked: locked)
            await refreshSpeakerEQAndHardware(speaker)
        }
    }

    public func switchToLineIn(_ speaker: SonosSpeaker) async {
        guard let coord = selectedCoordinator else { return }
        await performAction {
            try await services.switchToLineIn(coordinator: coord, sourceSpeaker: speaker)
            if let group = selectedGroup { await refreshGroupState(group) }
        }
    }

    public func switchToTV(_ speaker: SonosSpeaker) async {
        await performAction {
            try await services.switchToHomeTheaterTV(soundbar: speaker)
            if let group = selectedGroup { await refreshGroupState(group) }
        }
    }

    // MARK: - Helpers

    private func performAction(_ block: () async throws -> Void) async {
        do {
            lastError = nil
            try await block()
        } catch {
            lastError = error.localizedDescription
            appendLog(DiagnosticEvent(category: "Error", message: error.localizedDescription))
        }
    }

    private func appendLog(_ event: DiagnosticEvent) {
        diagnostics.insert(event, at: 0)
        if diagnostics.count > 200 {
            diagnostics.removeLast(diagnostics.count - 200)
        }
    }
}

