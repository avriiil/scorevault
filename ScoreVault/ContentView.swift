import SwiftUI
import UniformTypeIdentifiers

enum SidebarItem: Hashable {
    case songs
    case artists
    case playlist(UUID)
    case smart(UUID)
}

private struct ArtistGroup: Identifiable {
    let id: String
    let name: String
    let tracks: [Track]
}

private enum NamingMode {
    case new(adding: [URL])
    case rename(UUID)
}

struct ContentView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var playlistStore: PlaylistStore
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var editor: EditorModel
    @EnvironmentObject private var analyzer: Analyzer
    @EnvironmentObject private var smartStore: SmartPlaylistStore
    @EnvironmentObject private var rekordboxExporter: RekordboxExporter
    @EnvironmentObject private var config: TagConfig
    @EnvironmentObject private var themeStore: ThemeStore
    @Environment(\.scenePhase) private var scenePhase

    @State private var sidebarSelection: SidebarItem? = .songs
    @State private var selection: URL?
    @State private var search = ""
    @State private var onlyWithoutGenre = false
    @State private var showFolderPicker = false
    @State private var showSettings = false
    @State private var sortKey: TrackSort? = .artist
    @State private var sortAscending = true
    @FocusState private var searchFocused: Bool
    @State private var fieldActive = false

    @State private var editingSmart: SmartPlaylist?
    @State private var smartToDelete: SmartPlaylist?

    @State private var namingMode: NamingMode?
    @State private var draftName = ""
    @State private var showNameAlert = false
    @State private var playlistToDelete: Playlist?

    // MARK: Data shown in the columns

    private var selectedPlaylist: Playlist? {
        guard case .playlist(let id) = sidebarSelection else { return nil }
        return playlistStore.playlists.first { $0.id == id }
    }

    private var selectedSmart: SmartPlaylist? {
        guard case .smart(let id) = sidebarSelection else { return nil }
        return smartStore.playlists.first { $0.id == id }
    }

    private var isArtistsView: Bool { sidebarSelection == .artists }

    /// All songs, the songs of the chosen playlist in playlist order, or the songs that
    /// match a smart playlist's rules.
    private var baseTracks: [Track] {
        if let smart = selectedSmart {
            return library.tracks.filter { $0.tagsLoaded && smart.matches($0, config: config) }
        }
        guard let playlist = selectedPlaylist else { return library.tracks }
        var index: [String: Track] = [:]
        for track in library.tracks {
            if let rel = playlistStore.relativePath(of: track.url) { index[rel] = track }
        }
        return playlist.trackPaths.compactMap { index[$0] }
    }

    /// Filtered and sorted exactly as shown, so next/previous follow the screen order.
    private var visibleTracks: [Track] {
        let filtered = baseTracks.filter { track in
            if track.url == selection { return true }   // keep the open track in the list
            if onlyWithoutGenre && !(track.tagsLoaded && track.genre.isEmpty) { return false }
            if search.isEmpty { return true }
            return track.displayName.localizedCaseInsensitiveContains(search)
                || track.genre.localizedCaseInsensitiveContains(search)
                || track.comment.localizedCaseInsensitiveContains(search)
                || track.year.contains(search)
        }
        if isArtistsView { return TrackSort.sort(filtered, by: .artist, ascending: true) }
        guard let key = sortKey else { return filtered }
        return TrackSort.sort(filtered, by: key, ascending: sortAscending)
    }

    private func artistGroups(of tracks: [Track]) -> [ArtistGroup] {
        func key(_ t: Track) -> String {
            t.artist.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        }
        var groups: [ArtistGroup] = []
        var current: [Track] = []
        for track in tracks {
            if let last = current.last, key(last) != key(track) {
                groups.append(ArtistGroup(id: key(last), name: last.artist.isEmpty ? "Unknown Artist" : last.artist, tracks: current))
                current = []
            }
            current.append(track)
        }
        if let last = current.last {
            groups.append(ArtistGroup(id: key(last), name: last.artist.isEmpty ? "Unknown Artist" : last.artist, tracks: current))
        }
        return groups
    }

    private var selectedTrack: Track? {
        guard let selection else { return nil }
        return library.tracks.first { $0.url == selection }
    }

    private var canEditPlaylistOrder: Bool {
        selectedPlaylist != nil && search.isEmpty && !onlyWithoutGenre && sortKey == nil
    }

    /// The space bar must keep typing spaces in any text box or sheet.
    private var spaceBarDisabled: Bool {
        searchFocused || fieldActive || showSettings || showNameAlert
            || editingSmart != nil || analyzer.phase != .idle
    }

    private var errorText: String? {
        library.errorMessage ?? playlistStore.errorMessage ?? rekordboxExporter.errorMessage
    }

    // MARK: Layout

    var body: some View {
        NavigationSplitView {
            sidebar
        } content: {
            trackList
        } detail: {
            if let track = selectedTrack {
                TrackDetailView(
                    track: track,
                    fieldActive: $fieldActive,
                    onPrevious: { step(-1) },
                    onNext: { step(1) }
                )
            } else {
                ContentUnavailableView("Select a track", systemImage: "music.note",
                                       description: Text("Pick a track from the list to play and tag it."))
            }
        }
        #if os(macOS)
        .toolbar { BrandToolbar() }
        #endif
        .fileImporter(isPresented: $showFolderPicker, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { library.setFolder(url) }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: Binding(get: { analyzer.phase != .idle },
                                    set: { if !$0 { analyzer.close() } })) {
            AnalyzeSheet()
        }
        .sheet(item: $editingSmart) { draft in
            SmartPlaylistEditor(draft: draft) { saved in
                if let id = smartStore.upsert(saved) { sidebarSelection = .smart(id) }
            }
        }
        .confirmationDialog(
            "Delete this smart playlist?",
            isPresented: Binding(get: { smartToDelete != nil },
                                 set: { if !$0 { smartToDelete = nil } }),
            presenting: smartToDelete
        ) { playlist in
            Button("Delete Smart Playlist", role: .destructive) {
                if sidebarSelection == .smart(playlist.id) { sidebarSelection = .songs }
                smartStore.delete(playlist.id)
            }
        } message: { _ in
            Text("The songs stay in your music folder. Only the rules are removed.")
        }
        .background {
            // Space = play/pause, except while you are typing in a text box.
            Button("Play/Pause") { player.toggle() }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(spaceBarDisabled)
                .opacity(0)
                .allowsHitTesting(false)
        }
        .alert(namingTitle, isPresented: $showNameAlert) {
            TextField("Playlist name", text: $draftName)
            Button("Cancel", role: .cancel) {}
            Button("Save") { commitName() }
        }
        .confirmationDialog(
            "Delete this playlist?",
            isPresented: Binding(get: { playlistToDelete != nil },
                                 set: { if !$0 { playlistToDelete = nil } }),
            presenting: playlistToDelete
        ) { playlist in
            Button("Delete Playlist", role: .destructive) {
                if sidebarSelection == .playlist(playlist.id) { sidebarSelection = .songs }
                playlistStore.delete(playlist.id)
            }
        } message: { _ in
            Text("The songs stay in your music folder. Only the playlist is removed.")
        }
        .onAppear {
            player.onFinished = { step(1) }
            player.onNext = { step(1) }
            player.onPrevious = { step(-1) }
        }
        .onChange(of: sidebarSelection) { _, new in
            if case .playlist? = new { sortKey = nil } else { sortKey = .artist }
            sortAscending = true
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await library.rescanIfStale() }
            } else {
                Task { await editor.flush() }
            }
        }
        .onChange(of: selection) { _, _ in prefetchUpcoming() }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        List(selection: $sidebarSelection) {
            Section("Library") {
                Label("Songs", systemImage: "music.note")
                    .tag(SidebarItem.songs)
                Label("Artists", systemImage: "music.mic")
                    .tag(SidebarItem.artists)
            }
            Section("Playlists") {
                ForEach(playlistStore.playlists) { playlist in
                    sidebarRow(for: playlist)
                }
                .onMove { playlistStore.move(fromOffsets: $0, toOffset: $1) }
            }
            if !smartStore.playlists.isEmpty {
                Section("Smart Playlists") {
                    ForEach(smartStore.playlists) { smart in
                        Label(smart.name, systemImage: "gearshape")
                            .tag(SidebarItem.smart(smart.id))
                            .contextMenu {
                                Button("Edit…") { editingSmart = smart }
                                Button("Delete…", role: .destructive) { smartToDelete = smart }
                                Divider()
                                Button("Sort Smart Playlists A–Z") { smartStore.sortByName() }
                            }
                    }
                    .onMove { smartStore.move(fromOffsets: $0, toOffset: $1) }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle(library.folderName ?? "ScoreVault")
        .safeAreaInset(edge: .bottom) {
            Menu {
                Button("New Playlist", systemImage: "music.note.list") { beginNewPlaylist() }
                Button("New Smart Playlist…", systemImage: "gearshape") { beginNewSmartPlaylist() }
                Divider()
                Button("Sort Playlists A–Z", systemImage: "arrow.up.arrow.down") { playlistStore.sortByName() }
                    .disabled(playlistStore.playlists.count < 2)
                Button("Sort Smart Playlists A–Z", systemImage: "arrow.up.arrow.down") { smartStore.sortByName() }
                    .disabled(smartStore.playlists.count < 2)
            } label: {
                Label("New Playlist", systemImage: "plus")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .toolbar {
            ToolbarItemGroup {
                Button { showFolderPicker = true } label: {
                    Label("Choose folder", systemImage: "folder")
                }
                Menu {
                    Toggle("Only tracks without a genre", isOn: $onlyWithoutGenre)
                    Button("Analyze Tracks Without BPM…", systemImage: "waveform") {
                        analyzer.prepare(urls: baseTracks.filter { $0.tagsLoaded && $0.bpm == nil }.map { $0.url },
                                         title: (selectedPlaylist?.name ?? "All songs") + ", no BPM yet")
                    }
                    Button("Analyze All Tracks in This List…", systemImage: "waveform") {
                        analyzer.prepare(urls: visibleTracks.map { $0.url },
                                         title: selectedPlaylist?.name ?? "All songs")
                    }
                    if library.isDownloading {
                        Button("Stop downloading (\(library.downloadDone) of \(library.downloadTotal))",
                               systemImage: "xmark.icloud") {
                            library.cancelDownload()
                        }
                    } else {
                        Button("Download all from iCloud (\(library.cloudOnlyCount))",
                               systemImage: "icloud.and.arrow.down") {
                            library.downloadAllFromCloud()
                        }
                        .disabled(library.cloudOnlyCount == 0)
                    }
                    Button("Rescan folder", systemImage: "arrow.clockwise") {
                        Task { await library.rescan() }
                    }
                    Picker("Skin", selection: $themeStore.skin) {
                        ForEach(Skin.allCases) { skin in
                            Text(skin.displayName).tag(skin)
                        }
                    }
                    Button("Settings", systemImage: "gearshape") { showSettings = true }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
        }
        .alert("Something went wrong",
               isPresented: Binding(get: { errorText != nil },
                                    set: { if !$0 {
                                        library.errorMessage = nil
                                        playlistStore.errorMessage = nil
                                        rekordboxExporter.errorMessage = nil
                                    } })) {
            Button("OK") {
                library.errorMessage = nil
                playlistStore.errorMessage = nil
                rekordboxExporter.errorMessage = nil
            }
        } message: {
            Text(errorText ?? "")
        }
    }

    @ViewBuilder
    private func sidebarRow(for playlist: Playlist) -> some View {
        let row = Label(playlist.name, systemImage: "music.note.list")
            .tag(SidebarItem.playlist(playlist.id))
            .contextMenu {
                Button("Rename…") { beginRename(playlist) }
                Button("Delete…", role: .destructive) { playlistToDelete = playlist }
                Divider()
                Button("Sort Playlists A–Z") { playlistStore.sortByName() }
            }
        #if os(macOS)
        row.dropDestination(for: String.self) { items, _ in
            addDropped(items, to: playlist.id)
        }
        #else
        row
        #endif
    }

    // MARK: Track list

    private var trackList: some View {
        GeometryReader { geo in
            let layout = TrackColumnLayout(width: geo.size.width)
            let tracks = visibleTracks
            let rowNumber = Dictionary(tracks.enumerated().map { ($1.url, $0) }, uniquingKeysWith: { first, _ in first })
            VStack(spacing: 0) {
                if library.isDownloading && library.downloadTotal > 0 {
                    HStack(spacing: 10) {
                        ProgressView(value: Double(library.downloadDone), total: Double(library.downloadTotal))
                        Text("Downloading \(library.downloadDone) of \(library.downloadTotal)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    Divider()
                }
                if layout != .compact && !isArtistsView {
                    TrackHeaderRow(layout: layout, sortKey: sortKey, ascending: sortAscending,
                                   onTap: headerTapped)
                    Divider()
                }
                List(selection: $selection) {
                    if let playlist = selectedPlaylist {
                        PlaylistHeader(name: playlist.name, count: tracks.count, icon: "music.note.list") {
                            if let first = tracks.first { selection = first.url }
                        }
                        .listRowSeparator(.hidden)
                    } else if let smart = selectedSmart {
                        PlaylistHeader(name: smart.name, count: tracks.count, icon: "gearshape") {
                            if let first = tracks.first { selection = first.url }
                        }
                        .listRowSeparator(.hidden)
                    }
                    if isArtistsView {
                        ForEach(artistGroups(of: tracks)) { group in
                            Section {
                                ForEach(group.tracks) { track in
                                    row(for: track, layout: layout, number: rowNumber[track.url] ?? 0)
                                }
                            } header: {
                                HStack {
                                    Text(group.name).font(.headline)
                                    Text(group.tracks.count == 1 ? "1 song" : "\(group.tracks.count) songs")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    } else {
                        ForEach(tracks) { track in
                            row(for: track, layout: layout, number: rowNumber[track.url] ?? 0)
                        }
                        .onMove(perform: moveAction)
                        .onDelete(perform: deleteAction)
                    }
                }
                .refreshable { await library.rescan() }
                .skinList()
            }
        }
        .overlay { emptyState }
        .searchable(text: $search, prompt: "Search title, artist, genre, comment")
        .modifier(SearchFocusReporter(isFocused: $searchFocused))
        .navigationTitle(selectedPlaylist?.name ?? selectedSmart?.name ?? (isArtistsView ? "Artists" : "Songs"))
        #if os(macOS)
        .navigationSplitViewColumnWidth(min: 380, ideal: 620, max: 1100)
        #endif
    }

    /// Brushed Silver alternates white and pale blue rows.
    private func stripe(_ number: Int) -> Color? {
        guard themeStore.skin == .brushed else { return nil }
        return number % 2 == 0 ? Color.white : Color(hex: 0xEDF3FE)
    }

    private func headerTapped(_ key: TrackSort) {
        if sortKey == key {
            if sortAscending {
                sortAscending = false
            } else if selectedPlaylist != nil {
                sortKey = nil            // back to the playlist's own order
                sortAscending = true
            } else {
                sortAscending = true
            }
        } else {
            sortKey = key
            sortAscending = true
        }
    }

    @ViewBuilder
    private func row(for track: Track, layout: TrackColumnLayout, number: Int) -> some View {
        let base = TrackRow(track: track, layout: layout)
            .contextMenu { rowMenu(for: track) }
            .listRowBackground(stripe(number))
        #if os(macOS)
        base.draggable(track.url.absoluteString)
        #else
        base
        #endif
    }

    @ViewBuilder
    private func rowMenu(for track: Track) -> some View {
        Button("Analyze…", systemImage: "waveform") {
            analyzer.prepare(urls: [track.url], title: track.displayName)
        }
        Menu("Add to Playlist") {
            ForEach(playlistStore.playlists) { playlist in
                Button(playlist.name) { playlistStore.add([track.url], to: playlist.id) }
            }
            if !playlistStore.playlists.isEmpty { Divider() }
            Button("New Playlist…") { beginNewPlaylist(adding: [track.url]) }
        }
        if let playlist = selectedPlaylist {
            Button("Remove from Playlist", role: .destructive) {
                playlistStore.remove([track.url], from: playlist.id)
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if library.tracks.isEmpty {
            ContentUnavailableView {
                Label(library.isScanning ? "Scanning…" : "No tracks yet", systemImage: "folder")
            } description: {
                Text("Choose the folder with your music (for example a folder in iCloud Drive). MP3, AIFF, WAV and M4A files are listed.")
            } actions: {
                Button("Choose folder") { showFolderPicker = true }
            }
        } else if selectedSmart != nil && baseTracks.isEmpty {
            ContentUnavailableView("No matching songs", systemImage: "gearshape",
                                   description: Text("Songs appear here when their BPM, genre and comment tags match the rules. Tags are read in the background; cloud-only tracks match once they have been opened."))
        } else if selectedPlaylist != nil && baseTracks.isEmpty {
            ContentUnavailableView("Empty playlist", systemImage: "music.note.list",
                                   description: Text("Right-click a song (or press and hold on iPhone) and choose Add to Playlist."))
        }
    }

    // MARK: Playlist actions

    private var moveAction: ((IndexSet, Int) -> Void)? {
        guard canEditPlaylistOrder else { return nil }
        return { source, destination in
            guard let playlist = selectedPlaylist else { return }
            var urls = visibleTracks.map { $0.url }
            urls.move(fromOffsets: source, toOffset: destination)
            playlistStore.reorder(playlist.id, visibleURLs: urls)
        }
    }

    /// Only available inside a playlist, and only removes the song from the playlist.
    private var deleteAction: ((IndexSet) -> Void)? {
        guard canEditPlaylistOrder else { return nil }
        return { offsets in
            guard let playlist = selectedPlaylist else { return }
            let list = visibleTracks
            let urls = offsets.map { list[$0].url }
            playlistStore.remove(urls, from: playlist.id)
        }
    }

    private var namingTitle: String {
        if case .rename = namingMode { return "Rename Playlist" }
        return "New Playlist"
    }

    private func beginNewPlaylist(adding urls: [URL] = []) {
        namingMode = .new(adding: urls)
        draftName = "New Playlist"
        showNameAlert = true
    }

    private func beginNewSmartPlaylist() {
        editingSmart = SmartPlaylist(name: "New Smart Playlist",
                                     rules: [SmartRule(label: config.genres.first ?? "")])
    }

    private func beginRename(_ playlist: Playlist) {
        namingMode = .rename(playlist.id)
        draftName = playlist.name
        showNameAlert = true
    }

    private func commitName() {
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let mode = namingMode else { return }
        switch mode {
        case .new(let urls):
            if let id = playlistStore.create(name: name, adding: urls) {
                sidebarSelection = .playlist(id)
            }
        case .rename(let id):
            playlistStore.rename(id, to: name)
        }
    }

    private func addDropped(_ items: [String], to id: UUID) -> Bool {
        let urls = items.compactMap { URL(string: $0) }
        playlistStore.add(urls, to: id)
        return !urls.isEmpty
    }

    // MARK: Playback order

    /// Starts downloading the next two tracks from iCloud while the current one plays,
    /// so they start faster when you get to them.
    private func prefetchUpcoming() {
        let list = visibleTracks
        guard let selection, let i = list.firstIndex(where: { $0.url == selection }) else { return }
        let upcoming = list[(i + 1)..<min(i + 3, list.count)].map { $0.url }
        guard !upcoming.isEmpty else { return }
        Task.detached(priority: .background) {
            for url in upcoming { try? await ensureDownloaded(url) }
        }
    }

    private func step(_ delta: Int) {
        let list = visibleTracks
        guard let selection, let i = list.firstIndex(where: { $0.url == selection }) else { return }
        let j = i + delta
        if list.indices.contains(j) { self.selection = list[j].url }
    }
}

private struct PlaylistHeader: View {
    let name: String
    let count: Int
    let icon: String
    let onPlay: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 10)
                .fill(LinearGradient(colors: [Color.accentColor, Color.accentColor.opacity(0.55)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 64, height: 64)
                .overlay {
                    Image(systemName: icon)
                        .font(.title)
                        .foregroundStyle(.white)
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.title2.bold()).lineLimit(1)
                Text(count == 1 ? "1 song" : "\(count) songs")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: onPlay) {
                Label("Play", systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .disabled(count == 0)
        }
        .padding(.vertical, 6)
    }
}
