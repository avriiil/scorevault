import Combine
import Foundation

nonisolated struct Playlist: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var name: String
    /// Track paths relative to the music folder, so the same playlist works
    /// on the iPhone and the Mac even though the full paths differ.
    var trackPaths: [String] = []
}

nonisolated struct PlaylistFile: Codable, Sendable {
    var version = 1
    var playlists: [Playlist]
}

/// Playlists live in one small file inside your music folder
/// ("ScoreVault Playlists.json"), so iCloud Drive keeps them in sync between
/// your devices. Playlists only point at your files; removing a track from a
/// playlist never deletes the file.
@MainActor
final class PlaylistStore: ObservableObject {
    static let fileName = "ScoreVault Playlists.json"

    @Published private(set) var playlists: [Playlist] = []
    @Published var errorMessage: String?

    private var rootPath = ""
    private var fileURL: URL?
    private var saveChain: Task<Void, Never>?

    // MARK: Folder

    func attach(root: URL) {
        rootPath = root.path
        fileURL = root.appendingPathComponent(Self.fileName)
        playlists = []
        Task { await reload() }
    }

    func reload() async {
        guard let target = fileURL else { return }
        let fileURL = sharedReadURL(target)   // falls back to the old DJTagger-named file
        let placeholder = fileURL.deletingLastPathComponent()
            .appendingPathComponent("." + fileURL.lastPathComponent + ".icloud")
        let fm = FileManager.default
        if fm.fileExists(atPath: placeholder.path) || fm.fileExists(atPath: fileURL.path) {
            try? await ensureDownloaded(fileURL)
        }
        let loaded: [Playlist] = await Task.detached(priority: .userInitiated) {
            var result: [Playlist] = []
            var coordinationError: NSError?
            NSFileCoordinator().coordinate(readingItemAt: fileURL, options: [], error: &coordinationError) { readURL in
                if let data = try? Data(contentsOf: readURL),
                   let decoded = try? JSONDecoder().decode(PlaylistFile.self, from: data) {
                    result = decoded.playlists
                }
            }
            return result
        }.value
        playlists = loaded
    }

    func relativePath(of url: URL) -> String? {
        guard !rootPath.isEmpty else { return nil }
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        guard url.path.hasPrefix(prefix) else { return nil }
        return String(url.path.dropFirst(prefix.count))
    }

    // MARK: Editing

    @discardableResult
    func create(name: String, adding urls: [URL] = []) -> UUID? {
        guard fileURL != nil else {
            errorMessage = "Choose your music folder first, then create playlists."
            return nil
        }
        var playlist = Playlist(name: name)
        playlist.trackPaths = urls.compactMap { relativePath(of: $0) }
        playlists.append(playlist)
        persist()
        return playlist.id
    }

    func rename(_ id: UUID, to name: String) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[i].name = name
        persist()
    }

    func delete(_ id: UUID) {
        playlists.removeAll { $0.id == id }
        persist()
    }

    /// Dragging playlists in the sidebar. The order is saved and used in the Rekordbox file.
    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.map { playlists[$0] }
        let insertAt = destination - source.filter { $0 < destination }.count
        for i in source.sorted(by: >) { playlists.remove(at: i) }
        playlists.insert(contentsOf: moving, at: insertAt)
        persist()
    }

    /// Puts the playlists in alphabetical order once. New playlists still go at the bottom.
    func sortByName() {
        playlists.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        persist()
    }

    func add(_ urls: [URL], to id: UUID) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        var changed = false
        for url in urls {
            if let rel = relativePath(of: url), !playlists[i].trackPaths.contains(rel) {
                playlists[i].trackPaths.append(rel)
                changed = true
            }
        }
        if changed { persist() }
    }

    func remove(_ urls: [URL], from id: UUID) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        let paths = Set(urls.compactMap { relativePath(of: $0) })
        playlists[i].trackPaths.removeAll { paths.contains($0) }
        persist()
    }

    /// `visibleURLs` is the new order of the tracks currently shown. Entries
    /// for files that are missing from the folder are kept at the end.
    func reorder(_ id: UUID, visibleURLs: [URL]) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        let ordered = visibleURLs.compactMap { relativePath(of: $0) }
        let orderedSet = Set(ordered)
        let missing = playlists[i].trackPaths.filter { !orderedSet.contains($0) }
        playlists[i].trackPaths = ordered + missing
        persist()
    }

    // MARK: Saving

    private func persist() {
        guard let fileURL else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(PlaylistFile(playlists: playlists)) else { return }

        let previous = saveChain
        saveChain = Task.detached(priority: .utility) { [weak self] in
            await previous?.value
            var failure: Error?
            var coordinationError: NSError?
            NSFileCoordinator().coordinate(writingItemAt: fileURL, options: .forReplacing, error: &coordinationError) { writeURL in
                do { try data.write(to: writeURL, options: .atomic) } catch { failure = error }
            }
            let problem: Error? = failure ?? (coordinationError as Error?)
            if let problem {
                let message = "Couldn't save playlists: \(problem.localizedDescription)"
                await self?.report(message)
            }
        }
    }

    private func report(_ message: String) {
        errorMessage = message
    }
}
