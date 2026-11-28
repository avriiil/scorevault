import Foundation
import Combine

/// Holds the genre and tag buttons' state for the selected track and writes
/// changes into the file shortly after each tap (and when you switch tracks).
@MainActor
final class EditorModel: ObservableObject {
    enum Status: Equatable {
        case idle, loading, saving, saved
        case error(String)
    }

    @Published private(set) var track: Track?
    @Published private(set) var selectedGenres: Set<String> = []
    @Published private(set) var genreExtras: [String] = []
    @Published private(set) var selectedTags: Set<String> = []
    @Published private(set) var extras: [String] = []
    @Published private(set) var status: Status = .idle
    @Published private(set) var isReady = false

    private let library: Library
    private let config: TagConfig
    private var dirty = false
    private var debounceTask: Task<Void, Never>?
    private var writeChain: Task<Void, Never>?

    init(library: Library, config: TagConfig) {
        self.library = library
        self.config = config
    }

    /// The Genre string that will be written, e.g. "House, Disco".
    var genrePreview: String {
        CommentCodec.encode(extras: genreExtras, selected: selectedGenres,
                            order: config.genres, separator: config.genreSeparator)
    }

    /// The Comments string that will be written, e.g. "Warm-up, Vocal".
    var commentPreview: String {
        CommentCodec.encode(extras: extras, selected: selectedTags,
                            order: config.tags, separator: config.separator)
    }

    // MARK: Loading

    func switchTo(_ newTrack: Track) async {
        await flush()
        track = newTrack
        selectedGenres = []
        genreExtras = []
        selectedTags = []
        extras = []
        isReady = false
        status = .loading
        do {
            try await ensureDownloaded(newTrack.url)
            let url = newTrack.url
            let tags = try await Task.detached(priority: .userInitiated) {
                try TagIO.read(url)
            }.value
            guard track?.url == newTrack.url else { return }
            let decodedGenres = CommentCodec.decode(tags.genre, known: config.genres, separator: config.genreSeparator)
            selectedGenres = Set(decodedGenres.selected)
            genreExtras = decodedGenres.extras
            let decoded = CommentCodec.decode(tags.comment, known: config.tags, separator: config.separator)
            selectedTags = Set(decoded.selected)
            extras = decoded.extras
            library.update(newTrack.url, with: tags)
            dirty = false
            isReady = true
            status = .idle
        } catch is CancellationError {
            // Another track was selected while this one was loading.
        } catch {
            if track?.url == newTrack.url { status = .error(error.localizedDescription) }
        }
    }

    // MARK: Button actions

    /// Genres work like tags: tap several, tap a selected one again to remove it.
    func toggleGenre(_ name: String) {
        guard isReady else { return }
        if selectedGenres.contains(name) { selectedGenres.remove(name) } else { selectedGenres.insert(name) }
        markDirty()
    }

    /// Removes a genre that is in the file but isn't one of your genre buttons.
    func removeGenreExtra(_ name: String) {
        guard isReady else { return }
        genreExtras.removeAll { $0 == name }
        markDirty()
    }

    func toggleTag(_ name: String) {
        guard isReady else { return }
        if selectedTags.contains(name) { selectedTags.remove(name) } else { selectedTags.insert(name) }
        markDirty()
    }

    func clearOtherText() {
        guard isReady, !extras.isEmpty else { return }
        extras = []
        markDirty()
    }

    // MARK: Saving

    private func markDirty() {
        dirty = true
        status = .saving
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            await self?.performSave()
        }
    }

    /// Writes any pending change now and waits until all writes are done.
    func flush() async {
        debounceTask?.cancel()
        debounceTask = nil
        if dirty { await performSave() }
        await writeChain?.value
    }

    private func performSave() async {
        guard let track, dirty else { return }
        dirty = false
        let url = track.url
        let genreValue = genrePreview
        let commentValue = commentPreview
        status = .saving

        let previous = writeChain
        let task = Task { [weak self] in
            await previous?.value
            do {
                try await Task.detached(priority: .userInitiated) {
                    try TagIO.write(genre: genreValue, comment: commentValue, to: url)
                }.value
                await self?.didSave(url: url, genre: genreValue, comment: commentValue)
            } catch {
                await self?.didFail(error)
            }
        }
        writeChain = task
        await task.value
    }

    private func didSave(url: URL, genre: String, comment: String) {
        if let existing = library.tracks.first(where: { $0.url == url }) {
            library.update(url, with: FileTags(title: existing.title, artist: existing.artist,
                                               genre: genre, comment: comment))
        }
        if self.track?.url == url { status = dirty ? .saving : .saved }
    }

    private func didFail(_ error: Error) {
        status = .error("Couldn't write tags: \(error.localizedDescription)")
    }
}
