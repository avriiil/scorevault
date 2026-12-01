import Foundation

/// Turns the Comments field into "known tags" + "other text" and back.
///
/// Reading: the comment is split on the separator. Pieces that match one of
/// your predefined tags (case-insensitive) become selected buttons. Anything
/// else is kept as "other text" so existing comments are never thrown away.
///
/// Writing: other text first, then the selected tags in the same order as
/// your tag list, joined into one string with the separator.
nonisolated enum CommentCodec {
    static func pieces(of comment: String, separator: String) -> [String] {
        let sep = separator.trimmingCharacters(in: .whitespaces)
        guard !sep.isEmpty else {
            let t = comment.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? [] : [t]
        }
        return comment
            .components(separatedBy: sep)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func decode(_ comment: String, known: [String], separator: String)
        -> (selected: [String], extras: [String]) {
        var selected: [String] = []
        var extras: [String] = []
        for piece in pieces(of: comment, separator: separator) {
            if let match = known.first(where: { $0.caseInsensitiveCompare(piece) == .orderedSame }) {
                if !selected.contains(match) { selected.append(match) }
            } else {
                extras.append(piece)
            }
        }
        return (selected, extras)
    }

    static func encode(extras: [String], selected: Set<String>, order: [String], separator: String) -> String {
        let ordered = order.filter { selected.contains($0) }
        return (extras + ordered).joined(separator: separator)
    }
}

/// ID3 tags treat a genre that is just a number as an entry in the old standard genre
/// list (1 = Classic Rock, 2 = Country, ...). The file really contains your number, and
/// Rekordbox reads it that way, but the tag reader used for display turns it into the
/// standard name. This turns such names back into your number labels, but only when that
/// number is one of your genre buttons and the name is not.
nonisolated enum GenreAlias {
    /// Standard ID3v1 genres; the position in this list is the genre number.
    static let standardGenres: [String] = [
        "Blues", "Classic Rock", "Country", "Dance", "Disco", "Funk", "Grunge", "Hip-Hop",
        "Jazz", "Metal", "New Age", "Oldies", "Other", "Pop", "R&B", "Rap",
        "Reggae", "Rock", "Techno", "Industrial", "Alternative", "Ska", "Death Metal", "Pranks",
        "Soundtrack", "Euro-Techno", "Ambient", "Trip-Hop", "Vocal", "Jazz+Funk", "Fusion", "Trance",
        "Classical", "Instrumental", "Acid", "House", "Game", "Sound Clip", "Gospel", "Noise",
        "Alternative Rock", "Bass", "Soul", "Punk", "Space", "Meditative", "Instrumental Pop", "Instrumental Rock",
        "Ethnic", "Gothic", "Darkwave", "Techno-Industrial", "Electronic", "Pop-Folk", "Eurodance", "Dream",
        "Southern Rock", "Comedy", "Cult", "Gangsta", "Top 40", "Christian Rap", "Pop/Funk", "Jungle",
        "Native American", "Cabaret", "New Wave", "Psychedelic", "Rave", "Showtunes", "Trailer", "Lo-Fi",
        "Tribal", "Acid Punk", "Acid Jazz", "Polka", "Retro", "Musical", "Rock & Roll", "Hard Rock"
    ]

    static func restoreNumbers(in genre: String, known: [String], separator: String) -> String {
        let pieces = CommentCodec.pieces(of: genre, separator: separator)
        guard !pieces.isEmpty else { return genre }
        var changed = false
        let mapped = pieces.map { piece -> String in
            let isOwnLabel = known.contains { $0.caseInsensitiveCompare(piece) == .orderedSame }
            if !isOwnLabel,
               let index = standardGenres.firstIndex(where: { $0.caseInsensitiveCompare(piece) == .orderedSame }),
               known.contains(String(index)) {
                changed = true
                return String(index)
            }
            return piece
        }
        return changed ? mapped.joined(separator: separator) : genre
    }
}
