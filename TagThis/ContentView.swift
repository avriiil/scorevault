import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var editor: EditorModel
    @Environment(\.scenePhase) private var scenePhase

    @State private var selection: URL?
    @State private var search = ""
    @State private var onlyWithoutGenre = false
    @State private var showFolderPicker = false
    @State private var showSettings = false

    private var visibleTracks: [Track] {
        library.tracks.filter { track in
            if track.url == selection { return true }   // keep the open track in the list
            if onlyWithoutGenre && !(track.tagsLoaded && track.genre.isEmpty) { return false }
            if search.isEmpty { return true }
            return track.displayName.localizedCaseInsensitiveContains(search)
                || track.genre.localizedCaseInsensitiveContains(search)
                || track.comment.localizedCaseInsensitiveContains(search)
        }
    }

    private var selectedTrack: Track? {
        guard let selection else { return nil }
        return library.tracks.first { $0.url == selection }
    }

    var body: some View {
        NavigationSplitView {
            List(visibleTracks, selection: $selection) { track in
                TrackRow(track: track)
            }
            .overlay {
                if library.tracks.isEmpty {
                    emptyState
                }
            }
            .searchable(text: $search, prompt: "Search title, genre, comment")
            .navigationTitle(library.folderName ?? "DJ Tagger")
            .toolbar {
                ToolbarItemGroup {
                    Button { showFolderPicker = true } label: {
                        Label("Choose folder", systemImage: "folder")
                    }
                    Menu {
                        Toggle("Only tracks without a genre", isOn: $onlyWithoutGenre)
                        Button("Rescan folder", systemImage: "arrow.clockwise") {
                            Task { await library.rescan() }
                        }
                        Button("Settings", systemImage: "gearshape") { showSettings = true }
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                }
            }
        } detail: {
            if let track = selectedTrack {
                TrackDetailView(
                    track: track,
                    onPrevious: { step(-1) },
                    onNext: { step(1) }
                )
            } else {
                ContentUnavailableView("Select a track", systemImage: "music.note",
                                       description: Text("Pick a track from the list to play and tag it."))
            }
        }
        .fileImporter(isPresented: $showFolderPicker, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { library.setFolder(url) }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .alert("Something went wrong",
               isPresented: Binding(get: { library.errorMessage != nil },
                                    set: { if !$0 { library.errorMessage = nil } })) {
            Button("OK") { library.errorMessage = nil }
        } message: {
            Text(library.errorMessage ?? "")
        }
        .onAppear { player.onFinished = { step(1) } }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { Task { await editor.flush() } }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label(library.isScanning ? "Scanning…" : "No tracks yet", systemImage: "folder")
        } description: {
            Text("Choose the folder with your music (for example a folder in iCloud Drive). MP3, AIFF, WAV and M4A files are listed.")
        } actions: {
            Button("Choose folder") { showFolderPicker = true }
        }
    }

    private func step(_ delta: Int) {
        let list = visibleTracks
        guard let selection, let i = list.firstIndex(where: { $0.url == selection }) else { return }
        let j = i + delta
        if list.indices.contains(j) { self.selection = list[j].url }
    }
}

private struct TrackRow: View {
    let track: Track

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if !track.isLocal {
                    Image(systemName: "icloud.and.arrow.down").foregroundStyle(.secondary)
                }
                Text(track.displayName).lineLimit(1)
            }
            if !track.genre.isEmpty || !track.comment.isEmpty {
                HStack(spacing: 8) {
                    if !track.genre.isEmpty {
                        Text(track.genre)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(Color.accentColor.opacity(0.18)))
                    }
                    if !track.comment.isEmpty {
                        Text(track.comment).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
    }
}
