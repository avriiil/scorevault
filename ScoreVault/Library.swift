import Combine
import Foundation

nonisolated struct Track: Identifiable, Hashable, Sendable {
    let url: URL
    var title = ""
    var artist = ""
    var genre = ""
    var comment = ""
    var year = ""
    var bpm: Double? = nil
    var isLocal = true        // false while the file is still only in iCloud
    var tagsLoaded = false    // true once the tags were read from the file

    var id: URL { url }

    /// The track name, or the file name if the file has no title tag.
    var displayTitle: String {
        title.isEmpty ? url.deletingPathExtension().lastPathComponent : title
    }

    /// Track name first, then the artist.
    var displayName: String {
        artist.isEmpty ? displayTitle : "\(displayTitle) – \(artist)"
    }
}

/// The chosen music folder (e.g. a folder in iCloud Drive) and the tracks in it.
@MainActor
final class Library: ObservableObject {
    @Published private(set) var tracks: [Track] = []
    @Published private(set) var folderName: String?
    @Published private(set) var isScanning = false
    @Published var errorMessage: String?
    @Published private(set) var downloadDone = 0
    @Published private(set) var downloadTotal = 0
    private var downloadTask: Task<Void, Never>?

    private let playlistStore: PlaylistStore
    private let smartStore: SmartPlaylistStore
    private let tagConfig: TagConfig
    private let rekordboxExporter: RekordboxExporter
    private var rootURL: URL?
    private var tagLoadTask: Task<Void, Never>?
    private var watcher: FolderWatcher?
    private var watchRescan: Task<Void, Never>?
    private var lastScan: Date?
    private let bookmarkKey = "library.folderBookmark"

    #if os(macOS)
    private let createOptions: URL.BookmarkCreationOptions = [.withSecurityScope]
    private let resolveOptions: URL.BookmarkResolutionOptions = [.withSecurityScope]
    #else
    private let createOptions: URL.BookmarkCreationOptions = []
    private let resolveOptions: URL.BookmarkResolutionOptions = []
    #endif

    init(playlistStore: PlaylistStore, smartStore: SmartPlaylistStore, config: TagConfig,
        rekordboxExporter: RekordboxExporter) {
        self.playlistStore = playlistStore
        self.smartStore = smartStore
        self.tagConfig = config
        self.rekordboxExporter = rekordboxExporter
        restoreFolder()
    }

    // MARK: Folder access

    func setFolder(_ url: URL) {
        rootURL?.stopAccessingSecurityScopedResource()
        guard url.startAccessingSecurityScopedResource() else {
            errorMessage = "Couldn't get permission to open that folder."
            return
        }
        rootURL = url
        folderName = url.lastPathComponent
        saveBookmark(for: url)
        playlistStore.attach(root: url)
        smartStore.attach(root: url)
        tagConfig.attach(root: url)
        rekordboxExporter.attach(root: url, library: self, playlistStore: playlistStore,
                                 smartStore: smartStore, config: tagConfig)
        startWatching(url)
        Task { await rescan() }
    }

    private func saveBookmark(for url: URL) {
        do {
            let data = try url.bookmarkData(options: createOptions, includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(data, forKey: bookmarkKey)
        } catch {
            errorMessage = "Couldn't remember the folder: \(error.localizedDescription)"
        }
    }

    private func restoreFolder() {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: resolveOptions,
                                 relativeTo: nil, bookmarkDataIsStale: &stale) else { return }
        guard url.startAccessingSecurityScopedResource() else { return }
        rootURL = url
        folderName = url.lastPathComponent
        if stale { saveBookmark(for: url) }
        playlistStore.attach(root: url)
        smartStore.attach(root: url)
        tagConfig.attach(root: url)
        rekordboxExporter.attach(root: url, library: self, playlistStore: playlistStore,
                                 smartStore: smartStore, config: tagConfig)
        startWatching(url)
        Task { await rescan() }
    }

    // MARK: Scanning

    /// Re-scans when the app comes back to the front, unless it scanned in the last 30 seconds
    /// (on the Mac this fires every time the window is clicked).
    func rescanIfStale() async {
        if let lastScan, Date().timeIntervalSince(lastScan) < 30 {
            refreshSharedData()
            return
        }
        await rescan()
    }

    func rescan() async {
        guard let root = rootURL, !isScanning else { return }
        lastScan = Date()
        tagLoadTask?.cancel()
        refreshSharedData()
        isScanning = true
        let found = await Task.detached(priority: .userInitiated) {
            Library.scan(root: root)
        }.value
        isScanning = false

        // An empty result while we already have a list usually means iCloud was busy,
        // not that your music is gone. Keep what we have instead of blanking the list.
        if found.isEmpty && !tracks.isEmpty {
            errorMessage = "The scan found no music files, so your list was kept. iCloud Drive may still be syncing; wait a minute and try again."
            return
        }

        // Keep the tags we already read, so the list doesn't blank out while they reload.
        var previous: [URL: Track] = [:]
        for t in tracks { previous[t.url] = t }
        tracks = found.map { track in
            guard let old = previous[track.url], old.tagsLoaded else { return track }
            var merged = track
            merged.title = old.title
            merged.artist = old.artist
            merged.genre = old.genre
            merged.comment = old.comment
            merged.year = old.year
            merged.bpm = old.bpm
            merged.tagsLoaded = true
            return merged
        }
        tagLoadTask = Task { await self.loadTagsInBackground() }
    }

    /// Re-reads the playlists and the genre/tag lists, which may have changed on another device.
    func refreshSharedData() {
        Task {
            await playlistStore.reload()
            await smartStore.reload()
            await tagConfig.reloadFromFolder()
        }
    }

    nonisolated static func scan(root: URL) -> [Track] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]
        guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: keys,
                                         options: [.skipsPackageDescendants]) else { return [] }
        var found: [Track] = []
        for case let url as URL in walker {
            var name = url.lastPathComponent
            let values = try? url.resourceValues(forKeys: Set(keys))

            if values?.isDirectory == true {
                if name.hasPrefix(".") { walker.skipDescendants() }
                continue
            }

            var fileURL = url
            var local = true
            if name.hasPrefix(".") && name.hasSuffix(".icloud") && name.count > 8 {
                // Placeholder for a file that is only in iCloud so far.
                name = String(name.dropFirst().dropLast(".icloud".count))
                fileURL = url.deletingLastPathComponent().appendingPathComponent(name)
                local = false
            } else if name.hasPrefix(".") {
                continue
            }

            guard TagIO.supportedExtensions.contains(fileURL.pathExtension.lowercased()) else { continue }

            if local, values?.isUbiquitousItem == true,
               values?.ubiquitousItemDownloadingStatus != .current {
                local = false
            }
            found.append(Track(url: fileURL, isLocal: local))
        }
        return found.sorted {
            $0.url.path.localizedStandardCompare($1.url.path) == .orderedAscending
        }
    }

    /// Reads tags for files that are already on this device, a few at a time,
    /// so the list fills in without freezing. Cloud-only files are read when
    /// you select them (which downloads them).
    private func loadTagsInBackground() async {
        // New tracks first, so they show up in smart playlists straight away.
        let local = tracks.filter { $0.isLocal }
        let snapshot = local.filter { !$0.tagsLoaded } + local.filter { $0.tagsLoaded }
        let chunkSize = 25
        var start = 0
        while start < snapshot.count {
            if Task.isCancelled { return }
            let slice = Array(snapshot[start..<min(start + chunkSize, snapshot.count)])
            let results: [(URL, FileTags)] = await Task.detached(priority: .utility) {
                slice.compactMap { (track: Track) -> (URL, FileTags)? in
                    guard let tags = try? TagIO.read(track.url) else { return nil }
                    return (track.url, tags)
                }
            }.value
            if Task.isCancelled { return }

            var index: [URL: Int] = [:]
            for (i, t) in tracks.enumerated() { index[t.url] = i }
            for (url, tags) in results {
                if let i = index[url] { apply(tags, toIndex: i, isLocal: true) }
            }
            start += chunkSize
        }
    }

    // MARK: Watching the folder

    /// Notices audio files being added to or removed from the music folder (by Finder,
    /// iCloud or another device) and re-scans, so songs and smart playlists stay current.
    private func startWatching(_ root: URL) {
        watcher?.stop()
        watcher = FolderWatcher(root: root) { [weak self] url, deleting in
            Task { @MainActor in self?.folderChanged(url, deleting: deleting) }
        }
    }

    private func folderChanged(_ url: URL, deleting: Bool) {
        var name = url.lastPathComponent
        var fileURL = url
        if name.hasPrefix(".") && name.hasSuffix(".icloud") && name.count > 8 {
            name = String(name.dropFirst().dropLast(".icloud".count))
            fileURL = url.deletingLastPathComponent().appendingPathComponent(name)
        }
        guard TagIO.supportedExtensions.contains(fileURL.pathExtension.lowercased()) else { return }
        let path = fileURL.standardizedFileURL.path
        let known = tracks.contains { $0.url.standardizedFileURL.path == path }
        let exists = !deleting && FileManager.default.fileExists(atPath: url.path)
        // Saving tags changes files we already list; only new or removed files need a scan.
        guard known != exists else { return }
        watchRescan?.cancel()
        watchRescan = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)   // wait for a batch of files to land
            if Task.isCancelled { return }
            await self.rescan()
        }
    }

    // MARK: Downloading from iCloud

    var isDownloading: Bool { downloadTask != nil }
    var cloudOnlyCount: Int { tracks.filter { !$0.isLocal }.count }

    /// Asks iCloud to download every track that is only in the cloud so far, a few at a time.
    /// iCloud carries on in the background even if the app is closed; when the app is open
    /// the list updates as files arrive.
    func downloadAllFromCloud() {
        guard downloadTask == nil else { return }
        let pending = tracks.filter { !$0.isLocal }.map { $0.url }
        guard !pending.isEmpty else { return }
        downloadTotal = pending.count
        downloadDone = 0
        downloadTask = Task { [weak self] in
            await Library.downloadLoop(pending) { done, finished in
                await MainActor.run {
                    guard let self else { return }
                    self.downloadDone = done
                    if !finished.isEmpty { self.markLocal(finished) }
                }
            }
            guard let self else { return }
            self.downloadTask = nil
            self.downloadTotal = 0
            await self.rescan()   // reads the tags of the files that just arrived
        }
    }

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        downloadTotal = 0
    }

    private func markLocal(_ urls: [URL]) {
        let set = Set(urls)
        for i in tracks.indices where set.contains(tracks[i].url) { tracks[i].isLocal = true }
    }

    nonisolated private static func downloadLoop(_ urls: [URL],
                                                 progress: @escaping @Sendable (Int, [URL]) async -> Void) async {
        let maxInFlight = 6
        let timeout: TimeInterval = 600
        var next = 0
        var done = 0
        var inFlight: [URL: Date] = [:]

        while next < urls.count || !inFlight.isEmpty {
            if Task.isCancelled { return }
            var finished: [URL] = []

            while inFlight.count < maxInFlight && next < urls.count {
                let url = urls[next]
                next += 1
                if isDownloaded(url) { done += 1; finished.append(url); continue }
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
                inFlight[url] = Date()
            }

            try? await Task.sleep(nanoseconds: 1_500_000_000)

            for (url, started) in inFlight {
                if isDownloaded(url) {
                    finished.append(url)
                    inFlight[url] = nil
                    done += 1
                } else if Date().timeIntervalSince(started) > timeout {
                    inFlight[url] = nil      // give up on this one; it downloads when played
                    done += 1
                }
            }
            await progress(done, finished)
        }
    }

    nonisolated private static func isDownloaded(_ url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
        guard values?.isUbiquitousItem == true else { return true }
        return values?.ubiquitousItemDownloadingStatus == .current
    }

    // MARK: Updating after edits

    func update(_ url: URL, with tags: FileTags, isLocal: Bool = true) {
        guard let i = tracks.firstIndex(where: { $0.url == url }) else { return }
        apply(tags, toIndex: i, isLocal: isLocal)
    }

    func setBPM(_ url: URL, _ bpm: Double?) {
        guard let i = tracks.firstIndex(where: { $0.url == url }) else { return }
        tracks[i].bpm = bpm
    }

    private func apply(_ tags: FileTags, toIndex i: Int, isLocal: Bool) {
        tracks[i].title = tags.title
        tracks[i].artist = tags.artist
        tracks[i].genre = GenreAlias.restoreNumbers(in: tags.genre, known: tagConfig.genres,
                                                    separator: tagConfig.genreSeparator)
        tracks[i].comment = tags.comment
        tracks[i].year = tags.year
        tracks[i].bpm = tags.bpm
        tracks[i].isLocal = isLocal
        tracks[i].tagsLoaded = true
    }
}

/// Tells the library when something inside the music folder appears, changes, moves or
/// is deleted. Uses NSFilePresenter, which also hears about iCloud Drive changes.
private final class FolderWatcher: NSObject, NSFilePresenter, @unchecked Sendable {
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue()
    private let onChange: @Sendable (URL, Bool) -> Void

    init(root: URL, onChange: @escaping @Sendable (URL, Bool) -> Void) {
        presentedItemURL = root
        self.onChange = onChange
        super.init()
        presentedItemOperationQueue.maxConcurrentOperationCount = 1
        NSFileCoordinator.addFilePresenter(self)
    }

    func stop() { NSFileCoordinator.removeFilePresenter(self) }

    func presentedSubitemDidAppear(at url: URL) { onChange(url, false) }
    func presentedSubitemDidChange(at url: URL) { onChange(url, false) }
    func presentedSubitem(at oldURL: URL, didMoveTo newURL: URL) {
        onChange(oldURL, true)
        onChange(newURL, false)
    }
    func accommodatePresentedSubitemDeletion(at url: URL, completionHandler: @escaping @Sendable (Error?) -> Void) {
        completionHandler(nil)
        onChange(url, true)
    }
}
