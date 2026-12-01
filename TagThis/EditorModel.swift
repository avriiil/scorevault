import Combine
import Foundation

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
    @Published private(set) var bpmText = ""
    @Published private(set) var isDetectingBPM = false
    @Published private(set) var bpmNote: String?
    @Published private(set) var playedText = ""
    @Published private(set) var titleText = ""
    @Published private(set) var notesText = ""
    @Published private(set) var artistText = ""
    @Published private(set) var yearText = ""

    private let library: Library
    private let config: TagConfig
    private var dirty = false
    private var bpmEdited = false
    private var playedEdited = false
    private var titleEdited = false
    private var notesEdited = false
    private var artistEdited = false
    private var yearEdited = false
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
        bpmText = ""
        bpmNote = nil
        bpmEdited = false
        playedText = ""
        playedEdited = false
        titleText = ""
        artistText = ""
        yearText = ""
        yearEdited = false
        notesText = ""
        notesEdited = false
        titleEdited = false
        artistEdited = false
        isReady = false
        status = .loading
        do {
            try await ensureDownloaded(newTrack.url)
            let url = newTrack.url
            let tags = try await Task.detached(priority: .userInitiated) {
                try TagIO.read(url)
            }.value
            guard track?.url == newTrack.url else { return }
            let genreText = GenreAlias.restoreNumbers(in: tags.genre, known: config.genres, separator: config.genreSeparator)
            let decodedGenres = CommentCodec.decode(genreText, known: config.genres, separator: config.genreSeparator)
            selectedGenres = Set(decodedGenres.selected)
            genreExtras = decodedGenres.extras
            let decoded = CommentCodec.decode(tags.comment, known: config.tags, separator: config.separator)
            selectedTags = Set(decoded.selected)
            extras = decoded.extras
            bpmText = tags.bpm.map { BPMFormat.string(from: $0) } ?? ""
            playedText = tags.composer
            titleText = tags.title
            notesText = tags.lyrics
            artistText = tags.artist
            yearText = tags.year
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

    /// Accepts up to 3 digits plus up to 2 decimals (e.g. 127.98). An empty field clears the BPM tag.
    func setBPM(_ text: String) {
        guard isReady else { return }
        let cleaned = BPMFormat.clean(text)
        guard cleaned != bpmText else { return }
        bpmText = cleaned
        bpmNote = nil
        bpmEdited = true
        markDirty()
    }

    /// Free-text notes to yourself; saved in the Lyrics tag.
    func setNotes(_ text: String) {
        guard isReady, text != notesText else { return }
        notesText = text
        notesEdited = true
        markDirty()
    }

    /// Fixes a mistake in the Title tag.
    func setTitle(_ text: String) {
        guard isReady, text != titleText else { return }
        titleText = text
        titleEdited = true
        markDirty()
    }

    /// Sets the release year (four digits, or empty to clear it).
    func setYear(_ text: String) {
        let cleaned = String(text.filter(\.isNumber).prefix(4))
        guard isReady, cleaned != yearText else { return }
        yearText = cleaned
        yearEdited = true
        markDirty()
    }

    /// Fixes a mistake in the Artist tag.
    func setArtist(_ text: String) {
        guard isReady, text != artistText else { return }
        artistText = text
        artistEdited = true
        markDirty()
    }

    /// Free text for where and when you played the track; saved in the Composer field.
    func setPlayed(_ text: String) {
        guard isReady, text != playedText else { return }
        playedText = text
        playedEdited = true
        markDirty()
    }

    /// Appends today's date (yyyy-MM-dd) to the played text.
    func addTodayToPlayed() {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: Date())
        let base = playedText.trimmingCharacters(in: .whitespaces)
        setPlayed(base.isEmpty ? today : base + " " + today)
    }

    func halveBPM() { scaleBPM(by: 0.5) }
    func doubleBPM() { scaleBPM(by: 2) }

    private func scaleBPM(by factor: Double) {
        guard isReady, let current = BPMFormat.value(from: bpmText) else { return }
        let scaled = current * factor
        guard scaled >= 20, scaled <= 400 else { return }
        applyBPM(scaled)
        bpmNote = nil
    }

    private func applyBPM(_ value: Double) {
        bpmText = BPMFormat.string(from: value)
        bpmEdited = true
        markDirty()
    }

    /// Analyses the audio, fills in the BPM box and saves it to the file.
    func detectBPM() async {
        guard isReady, !isDetectingBPM, let url = track?.url else { return }
        isDetectingBPM = true
        bpmNote = nil
        let result: Result<Double?, Error> = await Task.detached(priority: .userInitiated) {
            Result { try BPMDetector.detect(url: url) }
        }.value
        isDetectingBPM = false
        guard track?.url == url else { return }   // another track was selected meanwhile
        switch result {
        case .success(let value?):
            applyBPM(value)
            bpmNote = "Detected \(BPMFormat.string(from: value)) BPM"
        case .success(nil):
            bpmNote = "No steady tempo found."
        case .failure(let error):
            bpmNote = "Couldn't analyse: \(error.localizedDescription)"
        }
    }

    /// Called when Analyze wrote a BPM into the file that is currently open.
    func externalBPMChanged(_ url: URL, to value: Double) {
        guard track?.url == url, isReady, !dirty else { return }
        bpmText = BPMFormat.string(from: value)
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
        let bpmUpdate: BPMUpdate = bpmEdited ? .set(BPMFormat.value(from: bpmText)) : .unchanged
        let composerUpdate: FieldUpdate = playedEdited ? .set(playedText) : .unchanged
        let notesUpdate: FieldUpdate = notesEdited ? .set(notesText) : .unchanged
        let titleUpdate: FieldUpdate = titleEdited ? .set(titleText) : .unchanged
        let artistUpdate: FieldUpdate = artistEdited ? .set(artistText) : .unchanged
        let yearUpdate: FieldUpdate = yearEdited ? .set(yearText) : .unchanged
        let newYear = yearEdited ? yearText : nil
        let newTitle = titleEdited ? titleText.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        let newArtist = artistEdited ? artistText.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        status = .saving

        let previous = writeChain
        let task = Task { [weak self] in
            await previous?.value
            do {
                try await Task.detached(priority: .userInitiated) {
                    try TagIO.write(genre: genreValue, comment: commentValue, bpm: bpmUpdate, composer: composerUpdate,
                                   title: titleUpdate, artist: artistUpdate, lyrics: notesUpdate, year: yearUpdate, to: url)
                }.value
                await self?.didSave(url: url, genre: genreValue, comment: commentValue, bpm: bpmUpdate,
                                    title: newTitle, artist: newArtist, year: newYear)
            } catch {
                await self?.didFail(error)
            }
        }
        writeChain = task
        await task.value
    }

    private func didSave(url: URL, genre: String, comment: String, bpm: BPMUpdate,
                         title: String? = nil, artist: String? = nil, year: String? = nil) {
        if let existing = library.tracks.first(where: { $0.url == url }) {
            var newBPM = existing.bpm
            if case .set(let value) = bpm { newBPM = value }
            library.update(url, with: FileTags(title: title ?? existing.title, artist: artist ?? existing.artist,
                                               genre: genre, comment: comment, bpm: newBPM,
                                               year: year ?? existing.year))
        }
        if self.track?.url == url { status = dirty ? .saving : .saved }
    }

    private func didFail(_ error: Error) {
        status = .error("Couldn't write tags: \(error.localizedDescription)")
    }
}
