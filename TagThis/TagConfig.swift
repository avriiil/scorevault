import Foundation
import Combine

/// The predefined genre buttons, comment-tag buttons and the separator used
/// when several tags are joined into the Comments field. Stored on this
/// device only (iPhone and Mac each keep their own copy).
@MainActor
final class TagConfig: ObservableObject {
    static let defaultGenres = [
        "House", "Tech House", "Deep House", "Techno", "Disco",
        "Funk / Soul", "Hip-Hop", "Drum & Bass", "Afro", "Other"
    ]
    static let defaultTags = [
        "Warm-up", "Peak", "Closer", "Vocal", "Instrumental",
        "Classic", "Bootleg", "Acapella", "Chill"
    ]
    static let defaultSeparator = ", "
    static let defaultGenreSeparator = ", "

    @Published var genres: [String] {
        didSet { UserDefaults.standard.set(genres, forKey: "config.genres") }
    }
    @Published var tags: [String] {
        didSet { UserDefaults.standard.set(tags, forKey: "config.tags") }
    }
    @Published var separator: String {
        didSet { UserDefaults.standard.set(separator, forKey: "config.separator") }
    }
    /// Used when a track has more than one genre, e.g. "House, Disco".
    @Published var genreSeparator: String {
        didSet { UserDefaults.standard.set(genreSeparator, forKey: "config.genreSeparator") }
    }

    init() {
        let d = UserDefaults.standard
        genres = d.stringArray(forKey: "config.genres") ?? Self.defaultGenres
        tags = d.stringArray(forKey: "config.tags") ?? Self.defaultTags
        let sep = d.string(forKey: "config.separator") ?? Self.defaultSeparator
        separator = sep.trimmingCharacters(in: .whitespaces).isEmpty ? Self.defaultSeparator : sep
        let gsep = d.string(forKey: "config.genreSeparator") ?? Self.defaultGenreSeparator
        genreSeparator = gsep.trimmingCharacters(in: .whitespaces).isEmpty ? Self.defaultGenreSeparator : gsep
    }

    /// Keeps the separator usable: it must contain at least one visible character.
    func setSeparator(_ value: String) {
        separator = value.trimmingCharacters(in: .whitespaces).isEmpty ? Self.defaultSeparator : value
    }

    func setGenreSeparator(_ value: String) {
        genreSeparator = value.trimmingCharacters(in: .whitespaces).isEmpty ? Self.defaultGenreSeparator : value
    }
}
