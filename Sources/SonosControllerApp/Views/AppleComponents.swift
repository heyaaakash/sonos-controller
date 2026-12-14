import SwiftUI
import AppKit

/// In-memory artwork cache + reliable loader for local Sonos HTTP & HTTPS album covers and Mac media thumbnails.
@MainActor
final class ArtworkImageCache {
    static let shared = ArtworkImageCache()
    private let cache = NSCache<NSURL, NSImage>()
    private let session: URLSession

    private init() {
        cache.countLimit = 120
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 5.0
        self.session = URLSession(configuration: config)
    }

    func image(for url: URL) async -> NSImage? {
        if let cached = cache.object(forKey: url as NSURL) {
            return cached
        }
        do {
            let (data, resp) = try await session.data(from: url)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let image = NSImage(data: data) else {
                return nil
            }
            cache.setObject(image, forKey: url as NSURL)
            return image
        } catch {
            return nil
        }
    }
}

struct SonosArtworkView: View {
    let macArtworkData: Data?
    let sonosArtURL: URL?
    let isMacLive: Bool
    var cornerRadius: CGFloat = 10
    var placeholderIconSize: CGFloat = 20

    @State private var loadedImage: NSImage?

    var body: some View {
        Group {
            if let macArtworkData, let img = NSImage(data: macArtworkData) {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFill()
            } else if isMacLive && sonosArtURL == nil {
                ZStack {
                    LinearGradient(
                        colors: [Color(red: 0.13, green: 0.22, blue: 0.45), Color(red: 0.24, green: 0.48, blue: 0.88)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "hifispeaker.2.fill")
                        .font(.system(size: placeholderIconSize * 1.15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                }
            } else if let loadedImage {
                Image(nsImage: loadedImage)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.primary.opacity(0.08)
                    Image(systemName: "music.note")
                        .font(.system(size: placeholderIconSize, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: sonosArtURL) {
            guard let url = sonosArtURL else {
                loadedImage = nil
                return
            }
            loadedImage = await ArtworkImageCache.shared.image(for: url)
        }
    }
}

/// Native Apple Control Center style glass card container.
struct AppleModuleCard<Content: View>: View {
    var cornerRadius: CGFloat = 14
    var padding: CGFloat = 12
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.regularMaterial.opacity(0.55))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color.primary.opacity(0.035))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
        )
    }
}

/// Apple Control Center style thick pill volume slider with smooth 60fps local dragging.
struct ControlCenterVolumeSlider: View {
    let value: Int
    let isMuted: Bool
    var height: CGFloat = 24
    var onMuteToggle: (() -> Void)? = nil
    let onEditingChanged: (Bool) -> Void
    let onChange: (Int) -> Void

    @State private var isDragging = false
    @State private var dragValue: Double = 0

    private var displayedFraction: Double {
        let val = isDragging ? dragValue : Double(value)
        return min(1.0, max(0.0, val / 100.0))
    }

    private var displayedInt: Int {
        Int((displayedFraction * 100.0).rounded())
    }

    var body: some View {
        HStack(spacing: 10) {
            if let onMuteToggle {
                Button(action: onMuteToggle) {
                    Image(systemName: muteIconName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isMuted ? Color.red : Color.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(isMuted ? "Unmute" : "Mute")
            }

            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let fillWidth = max(height, width * displayedFraction)

                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.primary.opacity(0.11))

                    Capsule(style: .continuous)
                        .fill(isMuted ? Color.secondary.opacity(0.45) : Color.white.opacity(0.92))
                        .frame(width: displayedInt == 0 ? 0 : min(width, fillWidth))
                        .shadow(color: .black.opacity(0.10), radius: 2, y: 1)

                    HStack {
                        Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(displayedFraction > 0.16 && !isMuted ? Color.black.opacity(0.75) : Color.secondary)
                            .padding(.leading, 9)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                }
                .clipShape(Capsule(style: .continuous))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                )
                .contentShape(Capsule())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            if !isDragging {
                                isDragging = true
                                onEditingChanged(true)
                            }
                            let frac = min(1.0, max(0.0, gesture.location.x / width))
                            let nextVal = (frac * 100.0).rounded()
                            dragValue = nextVal
                            onChange(Int(nextVal))
                        }
                        .onEnded { gesture in
                            let frac = min(1.0, max(0.0, gesture.location.x / width))
                            let finalVal = Int((frac * 100.0).rounded())
                            dragValue = Double(finalVal)
                            onChange(finalVal)
                            isDragging = false
                            onEditingChanged(false)
                        }
                )
            }
            .frame(height: height)

            Text("\(displayedInt)%")
                .font(.system(size: 12, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .trailing)
        }
    }

    private var muteIconName: String {
        if isMuted || displayedInt == 0 { return "speaker.slash.fill" }
        if displayedInt < 35 { return "speaker.wave.1.fill" }
        if displayedInt < 70 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}

/// Smooth debounced slider for EQ and audio parameters so dragging never fights background refreshes.
struct SmoothSteppedSlider: View {
    let title: String
    let value: Int
    let range: ClosedRange<Int>
    let onCommit: (Int) -> Void

    @State private var isDragging = false
    @State private var localValue: Double = 0

    var body: some View {
        let shown = isDragging ? Int(localValue.rounded()) : value
        HStack(spacing: 10) {
            Text(title)
                .font(.callout)
                .frame(width: 140, alignment: .leading)
            if (range.upperBound - range.lowerBound) <= 30 {
                Slider(
                    value: Binding(
                        get: { isDragging ? localValue : Double(value) },
                        set: { newVal in
                            isDragging = true
                            localValue = newVal
                        }
                    ),
                    in: Double(range.lowerBound)...Double(range.upperBound),
                    step: 1,
                    onEditingChanged: { editing in
                        if !editing {
                            let finalInt = Int(localValue.rounded())
                            isDragging = false
                            onCommit(finalInt)
                        }
                    }
                )
            } else {
                Slider(
                    value: Binding(
                        get: { isDragging ? localValue : Double(value) },
                        set: { newVal in
                            isDragging = true
                            localValue = newVal
                        }
                    ),
                    in: Double(range.lowerBound)...Double(range.upperBound),
                    onEditingChanged: { editing in
                        if !editing {
                            let finalInt = Int(localValue.rounded())
                            isDragging = false
                            onCommit(finalInt)
                        }
                    }
                )
            }
            Text("\(shown > 0 && range.lowerBound < 0 ? "+\(shown)" : "\(shown)")")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 36, alignment: .trailing)
        }
    }
}

struct AudioLevelBar: View {
    let level: Float

    var body: some View {
        GeometryReader { geo in
            let fraction = CGFloat(min(1, max(0, level)))
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(0.10))
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [.green, .mint, .yellow, .orange],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: fraction > 0.01 ? max(6, geo.size.width * fraction) : 0)
                    .animation(.easeOut(duration: 0.08), value: level)
            }
        }
    }
}

/// Subtle circular Apple Control Center style icon button.
struct CircleIconButton: View {
    let systemName: String
    var isActive: Bool = false
    var size: CGFloat = 28
    var helpText: String = ""
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isActive ? Color.white : Color.primary)
                .frame(width: size, height: size)
                .background(
                    Circle()
                        .fill(isActive ? Color.accentColor : Color.primary.opacity(hovering ? 0.14 : 0.08))
                )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(helpText)
    }
}

