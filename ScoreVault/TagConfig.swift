import Combine
import Foundation

/// What is stored in "ScoreVault Settings.json" in the music folder.
nonisolated struct TagConfigFile: Codable, Sendable {
    var version = 1
    var genres: [String]
    var tags: [String]
    var tagSymbol: String
    var tagSpaceBefore: Bool
    var tagSpaceAfter: Bool
    var genreSymbol: String
    var genreSpaceBefore: Bool
    var genreSpaceAfter: Bool
}

/// The predefined genre buttons, comment-tag buttons and the separators used
/// when several genres or tags are joined into one string. They are kept on
/// this device and also saved in the music folder ("ScoreVault Settings.json"),
/// so iCloud Drive carries them to your other devices.
@MainActor
final class TagConfig: ObservableObject {
    static let defaultGenres = [
        "1", "1+", "2", "2+", "3", "3+", "4", "5", "6", "6+", "7"
    ]
    static let defaultTags = [
        "Calling", "Hips", "SEX", "Fuego", "Lasso",
        "Femme VX", "Male VX", "Percussion", "Driving", "Arab"
    ]
    static let defaultSymbol = ","
    static let settingsFileName = "ScoreVault Settings.json"

    private var settingsURL: URL?

    @Published var genres: [String] {
        didSet { UserDefaults.standard.set(genres, forKey: "config.genres") }
    }
    @Published var tags: [String] {
        didSet { UserDefaults.standard.set(tags, forKey: "config.tags") }
    }

    /// Separator between comment tags: a symbol (e.g. "/") with optional spaces around it.
    @Published private(set) var tagSymbol: String {
        didSet { UserDefaults.standard.set(tagSymbol, forKey: "config.tagSymbol") }
    }
    @Published private(set) var tagSpaceBefore: Bool {
        didSet { UserDefaults.standard.set(tagSpaceBefore, forKey: "config.tagSpaceBefore") }
    }
    @Published private(set) var tagSpaceAfter: Bool {
        didSet { UserDefaults.standard.set(tagSpaceAfter, forKey: "config.tagSpaceAfter") }
    }

    /// Separator between genres, used when a track has more than one.
    @Published private(set) var genreSymbol: String {
        didSet { UserDefaults.standard.set(genreSymbol, forKey: "config.genreSymbol") }
    }
    @Published private(set) var genreSpaceBefore: Bool {
        didSet { UserDefaults.standard.set(genreSpaceBefore, forKey: "config.genreSpaceBefore") }
    }
    @Published private(set) var genreSpaceAfter: Bool {
        didSet { UserDefaults.standard.set(genreSpaceAfter, forKey: "config.genreSpaceAfter") }
    }

    /// The full string put between comment tags, e.g. " / ".
    var separator: String {
        (tagSpaceBefore ? " " : "") + tagSymbol + (tagSpaceAfter ? " " : "")
    }
    /// The full string put between genres, e.g. ", ".
    var genreSeparator: String {
        (genreSpaceBefore ? " " : "") + genreSymbol + (genreSpaceAfter ? " " : "")
    }

    init() {
        let d = UserDefaults.standard
        genres = d.stringArray(forKey: "config.genres") ?? Self.defaultGenres
        tags = d.stringArray(forKey: "config.tags") ?? Self.defaultTags

        // Older versions stored the whole separator as one string, so read that as a fallback.
        func load(symbolKey: String, beforeKey: String, afterKey: String, oldKey: String)
            -> (symbol: String, before: Bool, after: Bool) {
            let old = d.string(forKey: oldKey)
            let oldSymbol = old?.trimmingCharacters(in: .whitespaces)
            let symbol = d.string(forKey: symbolKey)
                ?? ((oldSymbol?.isEmpty ?? true) ? Self.defaultSymbol : oldSymbol!)
            let before = (d.object(forKey: beforeKey) as? Bool) ?? (old?.hasPrefix(" ") ?? false)
            let after = (d.object(forKey: afterKey) as? Bool) ?? (old?.hasSuffix(" ") ?? true)
            return (symbol, before, after)
        }
        let t = load(symbolKey: "config.tagSymbol", beforeKey: "config.tagSpaceBefore",
                     afterKey: "config.tagSpaceAfter", oldKey: "config.separator")
        let g = load(symbolKey: "config.genreSymbol", beforeKey: "config.genreSpaceBefore",
                     afterKey: "config.genreSpaceAfter", oldKey: "config.genreSeparator")
        tagSymbol = t.symbol
        tagSpaceBefore = t.before
        tagSpaceAfter = t.after
        genreSymbol = g.symbol
        genreSpaceBefore = g.before
        genreSpaceAfter = g.after
    }

    // MARK: Sync through the music folder

    func attach(root: URL) {
        settingsURL = root.appendingPathComponent(Self.settingsFileName)
        Task { await reloadFromFolder() }
    }

    /// Takes over the lists saved in the music folder. If there is no file yet and this
    /// device has customised lists, they are saved there so other devices can use them.
    /// A device that still has the default lists never creates the file, so it can't
    /// overwrite lists you customised elsewhere.
    func reloadFromFolder() async {
        guard let url = settingsURL else { return }
        let data = await readSharedFile(url)
        if let data, let file = try? JSONDecoder().decode(TagConfigFile.self, from: data) {
            apply(file)
        } else if data == nil, isCustomised {
            saveToFolder()
        }
    }

    func saveToFolder() {
        guard let url = settingsURL else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(snapshot) else { return }
        Task.detached(priority: .utility) { writeSharedFile(data, to: url) }
    }

    private var snapshot: TagConfigFile {
        TagConfigFile(genres: genres, tags: tags,
                      tagSymbol: tagSymbol, tagSpaceBefore: tagSpaceBefore, tagSpaceAfter: tagSpaceAfter,
                      genreSymbol: genreSymbol, genreSpaceBefore: genreSpaceBefore, genreSpaceAfter: genreSpaceAfter)
    }

    private var isCustomised: Bool {
        genres != Self.defaultGenres || tags != Self.defaultTags
            || tagSymbol != Self.defaultSymbol || tagSpaceBefore || !tagSpaceAfter
            || genreSymbol != Self.defaultSymbol || genreSpaceBefore || !genreSpaceAfter
    }

    private func apply(_ file: TagConfigFile) {
        if genres != file.genres { genres = file.genres }
        if tags != file.tags { tags = file.tags }
        setTagSeparator(symbol: file.tagSymbol, spaceBefore: file.tagSpaceBefore, spaceAfter: file.tagSpaceAfter)
        setGenreSeparator(symbol: file.genreSymbol, spaceBefore: file.genreSpaceBefore, spaceAfter: file.genreSpaceAfter)
    }

    func setTagSeparator(symbol: String, spaceBefore: Bool, spaceAfter: Bool) {
        let s = symbol.trimmingCharacters(in: .whitespaces)
        tagSymbol = s.isEmpty ? Self.defaultSymbol : s
        tagSpaceBefore = spaceBefore
        tagSpaceAfter = spaceAfter
    }

    func setGenreSeparator(symbol: String, spaceBefore: Bool, spaceAfter: Bool) {
        let s = symbol.trimmingCharacters(in: .whitespaces)
        genreSymbol = s.isEmpty ? Self.defaultSymbol : s
        genreSpaceBefore = spaceBefore
        genreSpaceAfter = spaceAfter
    }
}
