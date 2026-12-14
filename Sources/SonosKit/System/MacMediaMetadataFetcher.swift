import Foundation
import AppKit

/// Fetches live playing music or video metadata and artwork from macOS MediaRemote, Music, Spotify, VLC, and browsers/PWAs.
public actor MacMediaMetadataFetcher {
    private var artworkCache: [String: Data] = [:]
    private var oembedCache: [String: (title: String, author: String, thumbURL: String)] = [:]
    private let session: URLSession
    private var logHandler: (@Sendable (DiagnosticEvent) -> Void)?

    public init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3.0
        self.session = URLSession(configuration: config)
    }

    public func setLogHandler(_ handler: (@Sendable (DiagnosticEvent) -> Void)?) {
        self.logHandler = handler
    }

    public func fetchNowPlaying() async -> MacNowPlayingMetadata? {
        // 1. Try MediaRemote first (when OS permits reading active player).
        let mrMeta = await queryMediaRemote()
        if let mrMeta, !mrMeta.title.isEmpty, mrMeta.artworkData != nil {
            return mrMeta
        }

        // 2. Check running native players & browsers (including Chromium PWAs like YouTube Music).
        let runningBundleIDs = await MainActor.run {
            Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        }

        if runningBundleIDs.contains("com.spotify.client"),
           var spotify = await querySpotify() {
            if let artURL = spotify.artworkURL {
                spotify.artworkData = await cachedImageData(for: artURL)
            }
            return spotify
        }

        if runningBundleIDs.contains("com.apple.Music"),
           let music = await queryAppleMusic() {
            return music
        }

        if runningBundleIDs.contains("org.videolan.vlc"),
           let vlc = await queryVLC() {
            return vlc
        }

        // Match both main browsers and Chromium PWA shim bundle IDs (e.g. com.brave.Browser.app.<id>).
        let browsers: [(bundlePrefix: String, appName: String, isSafari: Bool)] = [
            ("com.brave.Browser", "Brave Browser", false),
            ("com.google.Chrome", "Google Chrome", false),
            ("company.thebrowser.Browser", "Arc", false),
            ("com.microsoft.edgemac", "Microsoft Edge", false),
            ("com.apple.Safari", "Safari", true)
        ]

        let frontBundle = await MainActor.run {
            NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        }
        let orderedBrowsers = browsers.sorted { lhs, rhs in
            let lFront = frontBundle.hasPrefix(lhs.bundlePrefix) ? 0 : 1
            let rFront = frontBundle.hasPrefix(rhs.bundlePrefix) ? 0 : 1
            return lFront < rFront
        }

        for browser in orderedBrowsers {
            let isRunning = runningBundleIDs.contains(where: { $0 == browser.bundlePrefix || $0.hasPrefix(browser.bundlePrefix + ".app.") })
            guard isRunning else { continue }

            let tabs = await queryBrowserActiveTabs(appName: browser.appName, isSafari: browser.isSafari)
            if let bestTab = pickBestMediaTab(from: tabs, frontBundle: frontBundle, browserPrefix: browser.bundlePrefix) {
                if let resolved = await resolveBrowserTabMetadata(
                    url: bestTab.url,
                    tabTitle: bestTab.title,
                    appName: browser.appName,
                    mrFallback: mrMeta
                ) {
                    return resolved
                }
            }
        }

        // 3. Fall back to MediaRemote text metadata even without artwork.
        if var mrMeta, !mrMeta.title.isEmpty {
            if mrMeta.artworkData == nil, let artURL = mrMeta.artworkURL {
                mrMeta.artworkData = await cachedImageData(for: artURL)
            }
            return mrMeta
        }

        return nil
    }

    // MARK: - MediaRemote

    private func queryMediaRemote() async -> MacNowPlayingMetadata? {
        await withCheckedContinuation { continuation in
            guard let handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW),
                  let sym = dlsym(handle, "MRMediaRemoteGetNowPlayingInfo") else {
                continuation.resume(returning: nil)
                return
            }

            typealias GetInfoFn = @convention(c) (DispatchQueue, @escaping ([String: Any]?) -> Void) -> Void
            let fn = unsafeBitCast(sym, to: GetInfoFn.self)

            final class ResumeBox: @unchecked Sendable {
                private let lock = NSLock()
                private var resumed = false
                func claim() -> Bool {
                    lock.lock()
                    defer { lock.unlock() }
                    if resumed { return false }
                    resumed = true
                    return true
                }
            }
            let box = ResumeBox()

            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.8) {
                if box.claim() { continuation.resume(returning: nil) }
            }

            fn(DispatchQueue.global(qos: .utility)) { info in
                guard box.claim() else { return }
                guard let info else {
                    continuation.resume(returning: nil)
                    return
                }
                let title = (info["kMRMediaRemoteNowPlayingInfoTitle"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let artist = (info["kMRMediaRemoteNowPlayingInfoArtist"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let album = (info["kMRMediaRemoteNowPlayingInfoAlbum"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let duration = Int((info["kMRMediaRemoteNowPlayingInfoDuration"] as? Double) ?? 0)
                let elapsed = Int((info["kMRMediaRemoteNowPlayingInfoElapsedTime"] as? Double) ?? 0)
                let rate = (info["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? Double) ?? 0
                let artData = info["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data

                if title.isEmpty || title.hasPrefix("Mac System Audio") || title.hasPrefix("Sonos (") {
                    continuation.resume(returning: nil)
                    return
                }

                continuation.resume(returning: MacNowPlayingMetadata(
                    title: title,
                    artist: artist,
                    album: album,
                    sourceApp: "Mac Media",
                    durationSeconds: max(0, duration),
                    elapsedSeconds: max(0, elapsed),
                    artworkData: artData,
                    isPlaying: rate > 0
                ))
            }
        }
    }

    // MARK: - Native Media Apps (Spotify, Apple Music, VLC)

    private func querySpotify() async -> MacNowPlayingMetadata? {
        let script = """
        tell application "Spotify"
            if player state is playing then
                set t to name of current track
                set a to artist of current track
                set al to album of current track
                set d to (duration of current track) / 1000
                set p to player position
                set u to artwork url of current track
                return t & "|||" & a & "|||" & al & "|||" & (d as integer) & "|||" & (p as integer) & "|||" & u
            end if
        end tell
        return ""
        """
        guard let output = await runAppleScript(script, targetName: "Spotify"), !output.isEmpty else { return nil }
        let parts = output.components(separatedBy: "|||")
        guard parts.count >= 6 else { return nil }
        return MacNowPlayingMetadata(
            title: parts[0],
            artist: parts[1],
            album: parts[2],
            sourceApp: "Spotify",
            durationSeconds: Int(parts[3]) ?? 0,
            elapsedSeconds: Int(parts[4]) ?? 0,
            artworkURL: parts[5],
            isPlaying: true
        )
    }

    private func queryAppleMusic() async -> MacNowPlayingMetadata? {
        let script = """
        tell application "Music"
            if player state is playing then
                set t to name of current track
                set a to artist of current track
                set al to album of current track
                set d to duration of current track
                set p to player position
                return t & "|||" & a & "|||" & al & "|||" & (d as integer) & "|||" & (p as integer)
            end if
        end tell
        return ""
        """
        guard let output = await runAppleScript(script, targetName: "Music"), !output.isEmpty else { return nil }
        let parts = output.components(separatedBy: "|||")
        guard parts.count >= 5 else { return nil }

        let artData = await runAppleScriptBinaryArtwork("""
        tell application "Music"
            if (count of artworks of current track) > 0 then
                return raw data of artwork 1 of current track
            end if
        end tell
        """)

        return MacNowPlayingMetadata(
            title: parts[0],
            artist: parts[1],
            album: parts[2],
            sourceApp: "Apple Music",
            durationSeconds: Int(parts[3]) ?? 0,
            elapsedSeconds: Int(parts[4]) ?? 0,
            artworkData: artData,
            isPlaying: true
        )
    }

    private func queryVLC() async -> MacNowPlayingMetadata? {
        let script = """
        tell application "VLC"
            if playing then
                set t to name of current item
                set d to duration of current item
                set p to current time
                return t & "|||" & (d as integer) & "|||" & (p as integer)
            end if
        end tell
        return ""
        """
        guard let output = await runAppleScript(script, targetName: "VLC"), !output.isEmpty else { return nil }
        let parts = output.components(separatedBy: "|||")
        guard !parts.isEmpty else { return nil }
        return MacNowPlayingMetadata(
            title: parts[0],
            artist: "VLC Media Player",
            album: "",
            sourceApp: "VLC",
            durationSeconds: parts.count > 1 ? (Int(parts[1]) ?? 0) : 0,
            elapsedSeconds: parts.count > 2 ? (Int(parts[2]) ?? 0) : 0,
            isPlaying: true
        )
    }

    // MARK: - Browsers & PWAs

    private struct BrowserTabInfo {
        let url: String
        let title: String
        let isFrontWindow: Bool
    }

    private func queryBrowserActiveTabs(appName: String, isSafari: Bool) async -> [BrowserTabInfo] {
        let script: String
        if isSafari {
            script = """
            tell application "Safari"
                set out to ""
                set idx to 0
                repeat with w in windows
                    set idx to idx + 1
                    try
                        set t to current tab of w
                        set out to out & idx & "|||" & (URL of t) & "|||" & (name of t) & "\n"
                    end try
                end repeat
                return out
            end tell
            """
        } else {
            script = """
            tell application "\(appName)"
                set out to ""
                set idx to 0
                repeat with w in windows
                    set idx to idx + 1
                    try
                        set t to active tab of w
                        set out to out & idx & "|||" & (URL of t) & "|||" & (title of t) & "\n"
                    end try
                end repeat
                return out
            end tell
            """
        }
        guard let output = await runAppleScript(script, targetName: appName), !output.isEmpty else { return [] }
        return output.components(separatedBy: .newlines).compactMap { line in
            let parts = line.components(separatedBy: "|||")
            guard parts.count >= 3 else { return nil }
            let winIndex = Int(parts[0]) ?? 99
            return BrowserTabInfo(url: parts[1], title: parts[2], isFrontWindow: winIndex == 1)
        }
    }

    private func pickBestMediaTab(
        from tabs: [BrowserTabInfo],
        frontBundle: String,
        browserPrefix: String
    ) -> BrowserTabInfo? {
        let isPWAFront = frontBundle.hasPrefix(browserPrefix + ".app.")
        let scored: [(score: Int, tab: BrowserTabInfo)] = tabs.compactMap { tab in
            let score = Self.mediaURLScore(url: tab.url, isFrontWindow: tab.isFrontWindow, preferMusicPWA: isPWAFront)
            return score > 0 ? (score, tab) : nil
        }
        return scored.max(by: { $0.score < $1.score })?.tab
    }

    public static func mediaURLScore(url: String, isFrontWindow: Bool, preferMusicPWA: Bool = false) -> Int {
        let lower = url.lowercased()
        var base = 0
        if lower.contains("music.youtube.com/watch") || lower.contains("open.spotify.com/") || lower.contains("music.apple.com/") || lower.contains("soundcloud.com/") {
            base = 100
        } else if lower.contains("music.youtube.com") {
            base = 80
        } else if extractYouTubeVideoID(from: url) != nil {
            base = 70
        } else if lower.contains("netflix.com/watch") || lower.contains("twitch.tv/") || lower.contains("vimeo.com/") {
            base = 60
        }
        guard base > 0 else { return 0 }
        if isFrontWindow && !preferMusicPWA {
            base += 25
        }
        return base
    }

    private func resolveBrowserTabMetadata(
        url: String,
        tabTitle: String,
        appName: String,
        mrFallback: MacNowPlayingMetadata?
    ) async -> MacNowPlayingMetadata? {
        if let videoID = Self.extractYouTubeVideoID(from: url) {
            let thumbURL = "https://i.ytimg.com/vi/\(videoID)/hqdefault.jpg"
            let oembed = await fetchYouTubeOEmbed(videoID: videoID)
            let cleanTitle = oembed?.title ?? Self.cleanYouTubeTitle(tabTitle)
            let author = oembed?.author ?? "YouTube"
            let artData = await cachedImageData(for: oembed?.thumbURL ?? thumbURL)
            let isYTMusic = url.lowercased().contains("music.youtube.com")
            return MacNowPlayingMetadata(
                title: cleanTitle,
                artist: author,
                album: isYTMusic ? "YouTube Music" : "YouTube • \(appName)",
                sourceApp: isYTMusic ? "YouTube Music" : appName,
                durationSeconds: mrFallback?.durationSeconds ?? 0,
                elapsedSeconds: mrFallback?.elapsedSeconds ?? 0,
                artworkData: artData,
                artworkURL: thumbURL,
                isPlaying: true
            )
        }

        if let mrFallback, !mrFallback.title.isEmpty {
            return MacNowPlayingMetadata(
                title: mrFallback.title,
                artist: mrFallback.artist.isEmpty ? appName : mrFallback.artist,
                album: mrFallback.album.isEmpty ? appName : mrFallback.album,
                sourceApp: appName,
                durationSeconds: mrFallback.durationSeconds,
                elapsedSeconds: mrFallback.elapsedSeconds,
                artworkData: mrFallback.artworkData,
                isPlaying: mrFallback.isPlaying
            )
        }

        guard !tabTitle.isEmpty else { return nil }
        return MacNowPlayingMetadata(
            title: tabTitle,
            artist: appName,
            album: URL(string: url)?.host ?? "Web Audio",
            sourceApp: appName,
            isPlaying: true
        )
    }

    public static func extractYouTubeVideoID(from urlString: String) -> String? {
        guard let url = URL(string: urlString), let host = url.host?.lowercased() else { return nil }
        if host.contains("youtu.be") {
            let id = url.pathComponents.dropFirst().first ?? ""
            return id.isEmpty ? nil : id
        }
        guard host.contains("youtube.com") else { return nil }
        if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let v = comps.queryItems?.first(where: { $0.name == "v" })?.value,
           !v.isEmpty {
            return v
        }
        if url.pathComponents.count >= 3 && (url.pathComponents[1] == "shorts" || url.pathComponents[1] == "embed" || url.pathComponents[1] == "live") {
            return url.pathComponents[2]
        }
        return nil
    }

    public static func cleanYouTubeTitle(_ raw: String) -> String {
        var title = raw
        for suffix in [" - YouTube Music", " | YouTube Music", " - YouTube", " | YouTube"] {
            if title.hasSuffix(suffix) {
                title = String(title.dropLast(suffix.count))
            }
        }
        if title.hasPrefix("("), let closeRange = title.range(of: ") ") {
            let inside = title[title.index(after: title.startIndex)..<closeRange.lowerBound]
            if !inside.isEmpty && inside.allSatisfy(\.isNumber) {
                title = String(title[closeRange.upperBound...])
            }
        }
        return title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func fetchYouTubeOEmbed(videoID: String) async -> (title: String, author: String, thumbURL: String)? {
        if let cached = oembedCache[videoID] { return cached }
        guard let url = URL(string: "https://www.youtube.com/oembed?url=https://www.youtube.com/watch?v=\(videoID)&format=json") else {
            return nil
        }
        do {
            let (data, resp) = try await session.data(from: url)
            guard (resp as? HTTPURLResponse)?.statusCode == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let title = json["title"] as? String else {
                return nil
            }
            let author = json["author_name"] as? String ?? "YouTube"
            let thumb = json["thumbnail_url"] as? String ?? "https://i.ytimg.com/vi/\(videoID)/hqdefault.jpg"
            let entry = (title: title, author: author, thumbURL: thumb)
            oembedCache[videoID] = entry
            return entry
        } catch {
            return nil
        }
    }

    private func cachedImageData(for urlString: String) async -> Data? {
        if let cached = artworkCache[urlString] { return cached }
        guard let url = URL(string: urlString) else { return nil }
        do {
            let (data, resp) = try await session.data(from: url)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode), !data.isEmpty else {
                return nil
            }
            if artworkCache.count > 40 { artworkCache.removeAll() }
            artworkCache[urlString] = data
            return data
        } catch {
            return nil
        }
    }

    // MARK: - AppleScript Helpers

    private func runAppleScript(_ source: String, targetName: String) async -> String? {
        let result: (value: String?, errCode: Int, errMsg: String?) = await MainActor.run {
            var errorInfo: NSDictionary?
            let script = NSAppleScript(source: source)
            let desc = script?.executeAndReturnError(&errorInfo)
            let msg = errorInfo?[NSAppleScript.errorMessage] as? String
            let code = errorInfo?[NSAppleScript.errorNumber] as? Int ?? 0
            return (desc?.stringValue, code, msg)
        }
        if let msg = result.errMsg, result.errCode != -600 {
            logHandler?(DiagnosticEvent(category: "Metadata", message: "\(targetName) AppleScript (\(result.errCode)): \(msg)"))
        }
        return result.value
    }

    private func runAppleScriptBinaryArtwork(_ source: String) async -> Data? {
        await MainActor.run {
            var errorInfo: NSDictionary?
            let script = NSAppleScript(source: source)
            let desc = script?.executeAndReturnError(&errorInfo)
            return desc?.data
        }
    }
}
