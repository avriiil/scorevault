import Foundation
import Combine

nonisolated struct Track: Identifiable, Hashable, Sendable {
    let url: URL
    var title = ""
    var artist = ""
    var genre = ""
    var comment = ""
    var isLocal = true        // false while the file is still only in iCloud
    var tagsLoaded = false    // true once the tags were read from the file

    var id: URL { url }

    var displayName: String {
        if !title.isEmpty { return artist.isEmpty ? title : "\(artist) – \(title)" }
        return url.deletingPathExtension().lastPathComponent
    }
}

/// The chosen music folder (e.g. a folder in iCloud Drive) and the tracks in it.
@MainActor
final class Library: ObservableObject {
    @Published private(set) var tracks: [Track] = []
    @Published private(set) var folderName: String?
    @Published private(set) var isScanning = false
    @Published var errorMessage: String?

    private var rootURL: URL?
    private var tagLoadTask: Task<Void, Never>?
    private let bookmarkKey = "library.folderBookmark"

    #if os(macOS)
    private let createOptions: URL.BookmarkCreationOptions = [.withSecurityScope]
    private let resolveOptions: URL.BookmarkResolutionOptions = [.withSecurityScope]
    #else
    private let createOptions: URL.BookmarkCreationOptions = []
    private let resolveOptions: URL.BookmarkResolutionOptions = []
    #endif

    init() {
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
        Task { await rescan() }
    }

    // MARK: Scanning

    func rescan() async {
        guard let root = rootURL else { return }
        tagLoadTask?.cancel()
        isScanning = true
        let found = await Task.detached(priority: .userInitiated) {
            Library.scan(root: root)
        }.value
        tracks = found
        isScanning = false
        tagLoadTask = Task { await self.loadTagsInBackground() }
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
        let snapshot = tracks.filter { $0.isLocal }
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

    // MARK: Updating after edits

    func update(_ url: URL, with tags: FileTags, isLocal: Bool = true) {
        guard let i = tracks.firstIndex(where: { $0.url == url }) else { return }
        apply(tags, toIndex: i, isLocal: isLocal)
    }

    private func apply(_ tags: FileTags, toIndex i: Int, isLocal: Bool) {
        tracks[i].title = tags.title
        tracks[i].artist = tags.artist
        tracks[i].genre = tags.genre
        tracks[i].comment = tags.comment
        tracks[i].isLocal = isLocal
        tracks[i].tagsLoaded = true
    }
}
