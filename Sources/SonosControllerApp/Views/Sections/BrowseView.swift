import SwiftUI
import UniformTypeIdentifiers
import SonosKit

struct BrowseView: View {
    @Bindable var controller: SonosController
    @State private var searchText = ""
    @State private var showFileImporter = false
    @State private var isDropTargeted = false
    @State private var showRadioSheet = false
    @State private var radioName = ""
    @State private var radioURL = ""

    private let roots: [(id: String, title: String, icon: String)] = [
        ("FV:2", "Favorites", "star.fill"),
        ("SQ:", "Playlists", "music.note.list"),
        ("R:0/0", "Radio", "radio"),
        ("A:", "Music Library", "folder.fill")
    ]

    private var filteredItems: [ContentItem] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return controller.browseItems }
        return controller.browseItems.filter {
            $0.title.localizedCaseInsensitiveContains(q) ||
            $0.artist.localizedCaseInsensitiveContains(q) ||
            $0.album.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(roots, id: \.id) { root in
                    Button {
                        Task { await controller.browseRoot(objectID: root.id, title: root.title) }
                    } label: {
                        Label(root.title, systemImage: root.icon)
                    }
                    .buttonStyle(.bordered)
                    .tint(controller.browseBreadcrumbs.first?.id == root.id ? .accentColor : .secondary)
                }
                Spacer()
                TextField("Filter...", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 170)
            }
            .padding(14)

            // Local Files Drop Bar & Custom Radio URL
            HStack(spacing: 10) {
                Button {
                    showFileImporter = true
                } label: {
                    Label("Play Local File…", systemImage: "doc.badge.plus")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    radioName = ""
                    radioURL = ""
                    showRadioSheet = true
                } label: {
                    Label("Add Radio URL…", systemImage: "antenna.radiowaves.left.and.right")
                }
                .buttonStyle(.bordered)

                Spacer()

                Text("Drop MP3 / FLAC / WAV / M4A files anywhere below")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)

            if !controller.customRadioStations.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Text("Custom Radio:")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(controller.customRadioStations) { station in
                            HStack(spacing: 6) {
                                Button {
                                    Task { await controller.playRadioStreamURL(station.url, title: station.name) }
                                } label: {
                                    Label(station.name, systemImage: "radio")
                                        .font(.caption.weight(.medium))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    controller.deleteRadioStation(station)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.primary.opacity(0.08), in: Capsule(style: .continuous))
                        }
                    }
                    .padding(.horizontal, 14)
                }
                .padding(.bottom, 8)
            }

            HStack(spacing: 6) {
                ForEach(Array(controller.browseBreadcrumbs.enumerated()), id: \.offset) { idx, crumb in
                    if idx > 0 {
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button(crumb.title) {
                        Task { await controller.browseBack(toIndex: idx) }
                    }
                    .buttonStyle(.link)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 8)

            Divider()

            ZStack {
                if filteredItems.isEmpty {
                    ContentUnavailableView(
                        "No Items Loaded",
                        systemImage: "music.note",
                        description: Text("Select a category above, add a Radio URL, or drop a local audio file here to play on Sonos.")
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(filteredItems) { item in
                                let artURL = TrackMetadata(albumArtURI: item.albumArtURI)
                                    .resolvedAlbumArtURL(speakerBaseURL: controller.selectedCoordinator?.baseURL)

                                AppleModuleCard(cornerRadius: 10, padding: 10) {
                                    HStack(spacing: 12) {
                                        SonosArtworkView(
                                            macArtworkData: nil,
                                            sonosArtURL: artURL,
                                            isMacLive: false,
                                            cornerRadius: 6,
                                            placeholderIconSize: 13
                                        )
                                        .frame(width: 36, height: 36)

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.title)
                                                .font(.body)
                                            if !item.artist.isEmpty || !item.album.isEmpty {
                                                Text([item.artist, item.album].filter { !$0.isEmpty }.joined(separator: " — "))
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }

                                        Spacer()

                                        if item.isContainer {
                                            Button("Open") {
                                                Task { await controller.browseInto(item) }
                                            }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)
                                        }

                                        if !item.uri.isEmpty {
                                            Button("Play") {
                                                Task { await controller.playContentItem(item, enqueueOnly: false) }
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .controlSize(.small)

                                            Button("Next") {
                                                Task { await controller.playContentItem(item, playNext: true) }
                                            }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)

                                            Button("+ Queue") {
                                                Task { await controller.playContentItem(item, enqueueOnly: true) }
                                            }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)
                                        }
                                    }
                                }
                                .contentShape(Rectangle())
                                .onTapGesture(count: 2) {
                                    if item.isContainer {
                                        Task { await controller.browseInto(item) }
                                    } else if !item.uri.isEmpty {
                                        Task { await controller.playContentItem(item, enqueueOnly: false) }
                                    }
                                }
                            }
                        }
                        .padding(14)
                    }
                }

                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, dash: [8]))
                        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                        .overlay {
                            Label("Drop Audio File to Play on Sonos", systemImage: "arrow.down.doc.fill")
                                .font(.headline)
                        }
                        .padding(12)
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                handleDroppedFiles(providers)
            }
        }
        .onAppear {
            if controller.browseItems.isEmpty && !controller.groups.isEmpty {
                Task { await controller.browseRoot(objectID: "FV:2", title: "Favorites") }
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.audio],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                Task {
                    for (idx, url) in urls.enumerated() {
                        await controller.playLocalAudioFile(url, enqueueOnly: idx > 0)
                    }
                }
            }
        }
        .sheet(isPresented: $showRadioSheet) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Play & Save Internet Radio Stream")
                    .font(.headline)
                TextField("Station Name", text: $radioName)
                    .textFieldStyle(.roundedBorder)
                TextField("Stream URL (http://... or https://...)", text: $radioURL)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Button("Cancel") { showRadioSheet = false }
                    Spacer()
                    Button("Play & Save") {
                        showRadioSheet = false
                        Task { await controller.addAndPlayRadioStation(name: radioName, urlString: radioURL) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(radioURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(20)
            .frame(width: 380)
        }
    }

    private func itemPlaceholder(_ isContainer: Bool) -> some View {
        ZStack {
            Color.primary.opacity(0.08)
            Image(systemName: isContainer ? "folder.fill" : "music.note")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func handleDroppedFiles(_ providers: [NSItemProvider]) -> Bool {
        var handled = false
        for (idx, provider) in providers.enumerated() {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                handled = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    guard let data = item as? Data,
                          let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                    Task { @MainActor in
                        await controller.playLocalAudioFile(url, enqueueOnly: idx > 0)
                    }
                }
            }
        }
        return handled
    }
}
