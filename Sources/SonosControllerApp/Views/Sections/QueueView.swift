import SwiftUI
import SonosKit

struct QueueView: View {
    @Bindable var controller: SonosController
    @State private var playlistTitle = ""
    @State private var showSaveSheet = false
    @State private var searchText = ""

    private var filteredIndexedItems: [(index1Based: Int, item: ContentItem)] {
        let enumerated = controller.queueItems.enumerated().map { ($0.offset + 1, $0.element) }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return enumerated }
        return enumerated.filter { _, item in
            item.title.localizedCaseInsensitiveContains(query) ||
            item.artist.localizedCaseInsensitiveContains(query) ||
            item.album.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Playback Queue (\(controller.queueItems.count))")
                    .font(.title2.bold())
                Spacer()
                TextField("Filter queue...", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)

                Button("Save as Playlist") {
                    showSaveSheet = true
                }
                .disabled(controller.queueItems.isEmpty)

                Button("Clear Queue") {
                    Task { await controller.clearQueue() }
                }
                .disabled(controller.queueItems.isEmpty)

                Button("Refresh") {
                    Task { await controller.refreshSelectedGroupDetails(includeEQAndHardware: false) }
                }
            }
            .padding(16)

            Divider()

            if controller.queueItems.isEmpty {
                ContentUnavailableView(
                    "Queue is Empty",
                    systemImage: "list.bullet",
                    description: Text("Browse Favorites, Playlists, Radio, or drop local audio files in Browse & Files.")
                )
            } else {
                List {
                    ForEach(filteredIndexedItems, id: \.item.id) { trackNumber, item in
                        let isCurrent = controller.selectedPlayback.position.trackNumber == trackNumber
                        let artURL = TrackMetadata(albumArtURI: item.albumArtURI)
                            .resolvedAlbumArtURL(speakerBaseURL: controller.selectedCoordinator?.baseURL)

                        HStack(spacing: 12) {
                            Text("\(trackNumber)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(isCurrent ? Color.accentColor : Color.secondary)
                                .frame(width: 28)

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
                                    .font(.body.weight(isCurrent ? .semibold : .regular))
                                    .foregroundStyle(isCurrent ? Color.accentColor : Color.primary)
                                if !item.artist.isEmpty || !item.album.isEmpty {
                                    Text([item.artist, item.album].filter { !$0.isEmpty }.joined(separator: " — "))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()

                            Button {
                                Task { await controller.playQueueTrack(index1Based: trackNumber) }
                            } label: {
                                Image(systemName: isCurrent ? "speaker.wave.2.fill" : "play.fill")
                            }
                            .buttonStyle(.borderless)

                            Button {
                                Task { await controller.removeQueueTrack(index1Based: trackNumber) }
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            Task { await controller.playQueueTrack(index1Based: trackNumber) }
                        }
                    }
                    .onMove { sourceOffsets, destination in
                        guard searchText.isEmpty, let first = sourceOffsets.first else { return }
                        let from1 = first + 1
                        let to1 = destination + 1
                        Task { await controller.reorderQueueTrack(fromIndex1Based: from1, toIndex1Based: to1) }
                    }
                }
            }
        }
        .sheet(isPresented: $showSaveSheet) {
            VStack(spacing: 14) {
                Text("Save Queue as Sonos Playlist")
                    .font(.headline)
                TextField("Playlist name", text: $playlistTitle)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Button("Cancel") { showSaveSheet = false }
                    Spacer()
                    Button("Save") {
                        let name = playlistTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        showSaveSheet = false
                        if !name.isEmpty {
                            Task { await controller.saveQueue(title: name) }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(20)
            .frame(width: 320)
        }
    }

    private var queueThumbPlaceholder: some View {
        ZStack {
            Color.primary.opacity(0.08)
            Image(systemName: "music.note")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
