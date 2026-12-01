import Combine
import Foundation

nonisolated struct SmartRule: Identifiable, Codable, Hashable, Sendable {
    enum Field: String, Codable, CaseIterable, Sendable { case bpm, genre, tag }
    enum BPMMode: String, Codable, CaseIterable, Sendable { case between, atLeast, atMost, equals }

    var id = UUID()
    var field: Field = .genre
    /// For genre and comment rules: false = "has", true = "doesn't have".
    var negate = false
    /// For genre and comment rules: also look inside fields with several values, whatever
    /// separator they use ("/", ",", ";" or "|"). So "1 / 7" counts as containing "1".
    var contains = false
    /// The genre or comment tag to look for.
    var label = ""
    var bpmMode: BPMMode = .between
    var low: Double = 120
    var high: Double = 130

    /// A genre or tag rule without a value is ignored.
    var isComplete: Bool { field == .bpm || !label.isEmpty }

    init() {}

    init(label: String) { self.label = label }

    // Older saved rules have no "contains" value, so every field is read leniently.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        field = try c.decodeIfPresent(Field.self, forKey: .field) ?? .genre
        negate = try c.decodeIfPresent(Bool.self, forKey: .negate) ?? false
        contains = try c.decodeIfPresent(Bool.self, forKey: .contains) ?? false
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? ""
        bpmMode = try c.decodeIfPresent(BPMMode.self, forKey: .bpmMode) ?? .between
        low = try c.decodeIfPresent(Double.self, forKey: .low) ?? 120
        high = try c.decodeIfPresent(Double.self, forKey: .high) ?? 130
    }
}

nonisolated struct SmartPlaylist: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var matchAll = true
    var rules: [SmartRule] = []
}

nonisolated struct SmartPlaylistFile: Codable, Sendable {
    var version = 1
    var playlists: [SmartPlaylist]
}

extension SmartPlaylist {
    /// Whether a track belongs in this smart playlist. Genre and comment rules compare
    /// whole buttons (so "1" never matches "1+"). Tracks without a BPM never match a BPM rule.
    @MainActor
    func matches(_ track: Track, config: TagConfig) -> Bool {
        let active = rules.filter { $0.isComplete }
        guard !active.isEmpty else { return true }

        var genres: [String] = []
        var tags: [String] = []
        if active.contains(where: { $0.field == .genre }) {
            let d = CommentCodec.decode(track.genre, known: config.genres, separator: config.genreSeparator)
            genres = Array(d.selected) + d.extras
        }
        if active.contains(where: { $0.field == .tag }) {
            let d = CommentCodec.decode(track.comment, known: config.tags, separator: config.separator)
            tags = Array(d.selected) + d.extras
        }

        func has(_ list: [String], _ label: String) -> Bool {
            list.contains { $0.caseInsensitiveCompare(label) == .orderedSame }
        }
        /// Splits the raw field on any common separator, so it works even if the file
        /// was tagged elsewhere with a different separator than your setting.
        func containsPiece(_ raw: String, _ label: String) -> Bool {
            let separators = CharacterSet(charactersIn: "/,;|")
            return raw.components(separatedBy: separators)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .contains { $0.caseInsensitiveCompare(label) == .orderedSame }
        }
        func evaluate(_ r: SmartRule) -> Bool {
            switch r.field {
            case .bpm:
                guard let bpm = track.bpm else { return false }
                switch r.bpmMode {
                case .between: return bpm >= min(r.low, r.high) && bpm <= max(r.low, r.high)
                case .atLeast: return bpm >= r.low
                case .atMost: return bpm <= r.low
                case .equals: return abs(bpm - r.low) <= 0.5
                }
            case .genre:
                let found = has(genres, r.label) || (r.contains && containsPiece(track.genre, r.label))
                return r.negate ? !found : found
            case .tag:
                let found = has(tags, r.label) || (r.contains && containsPiece(track.comment, r.label))
                return r.negate ? !found : found
            }
        }
        return matchAll ? active.allSatisfy(evaluate) : active.contains(where: evaluate)
    }
}

/// Smart playlists are saved in your music folder ("ScoreVault Smart Playlists.json") so they
/// sync between devices. They store only the rules; the songs are found live from the tags.
@MainActor
final class SmartPlaylistStore: ObservableObject {
    static let fileName = "ScoreVault Smart Playlists.json"

    @Published private(set) var playlists: [SmartPlaylist] = []
    @Published var errorMessage: String?

    private var fileURL: URL?
    private var saveChain: Task<Void, Never>?

    func attach(root: URL) {
        fileURL = root.appendingPathComponent(Self.fileName)
        playlists = []
        Task { await reload() }
    }

    func reload() async {
        guard let fileURL,
              let data = await readSharedFile(fileURL),
              let decoded = try? JSONDecoder().decode(SmartPlaylistFile.self, from: data) else { return }
        playlists = decoded.playlists
    }

    /// Adds a new smart playlist or replaces the one with the same id. Returns its id.
    @discardableResult
    func upsert(_ playlist: SmartPlaylist) -> UUID? {
        guard fileURL != nil else {
            errorMessage = "Choose your music folder first, then create smart playlists."
            return nil
        }
        if let i = playlists.firstIndex(where: { $0.id == playlist.id }) {
            playlists[i] = playlist
        } else {
            playlists.append(playlist)
        }
        save()
        return playlist.id
    }

    func delete(_ id: UUID) {
        playlists.removeAll { $0.id == id }
        save()
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.map { playlists[$0] }
        let insertAt = destination - source.filter { $0 < destination }.count
        for i in source.sorted(by: >) { playlists.remove(at: i) }
        playlists.insert(contentsOf: moving, at: insertAt)
        save()
    }

    /// Puts the playlists in alphabetical order once. New playlists still go at the bottom.
    func sortByName() {
        playlists.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        save()
    }

    private func save() {
        guard let fileURL else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(SmartPlaylistFile(playlists: playlists)) else { return }
        let previous = saveChain
        saveChain = Task.detached(priority: .utility) {
            await previous?.value
            writeSharedFile(data, to: fileURL)
        }
    }
}
