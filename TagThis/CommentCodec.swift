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
