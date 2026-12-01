import SwiftUI
#if os(macOS)
import AppKit
#endif

/// How much of the song table fits: Title, Artist, Genre, Comments and BPM columns when
/// there is room, fewer columns when narrower, and a two-line row on a phone.
enum TrackColumnLayout {
    case full, medium, compact

    init(width: CGFloat) {
        if width >= 680 { self = .full }
        else if width >= 460 { self = .medium }
        else { self = .compact }
    }
}

enum TrackColumns {
    static let spacing: CGFloat = 12
    static let genreWidth: CGFloat = 110
    static let bpmWidth: CGFloat = 52
    static let artistDefault = 180.0
    static let genreDefault = 110.0
    static let commentDefault = 220.0
    static let artistKey = "column.artist"
    static let genreKey = "column.genre"
    static let commentKey = "column.comment"
    static let hiddenKey = "columns.hidden"      // comma-separated raw values of hidden columns
    static let yearWidth: CGFloat = 52
    #if os(macOS)
    static let inset: CGFloat = 10
    #else
    static let inset: CGFloat = 20
    #endif
}

/// The optional columns of the song table (Title is always shown).
enum TrackColumn: String, CaseIterable, Identifiable {
    case artist, year, genre, comment, bpm
    var id: String { rawValue }

    var title: String {
        switch self {
        case .artist: return "Artist"
        case .year: return "Year"
        case .genre: return "Genre"
        case .comment: return "Comments"
        case .bpm: return "BPM"
        }
    }

    var sort: TrackSort {
        switch self {
        case .artist: return .artist
        case .year: return .year
        case .genre: return .genre
        case .comment: return .comment
        case .bpm: return .bpm
        }
    }

    var isResizable: Bool { self == .artist || self == .genre || self == .comment }
    var fixedWidth: CGFloat? {
        switch self {
        case .year: return TrackColumns.yearWidth
        case .bpm: return TrackColumns.bpmWidth
        default: return nil
        }
    }
    var defaultWidth: Double {
        switch self {
        case .artist: return TrackColumns.artistDefault
        case .genre: return TrackColumns.genreDefault
        case .comment: return TrackColumns.commentDefault
        default: return Double(fixedWidth ?? 52)
        }
    }
    var alignment: Alignment { (self == .bpm) ? .trailing : .leading }

    static func hidden(from raw: String) -> Set<TrackColumn> {
        Set(raw.split(separator: ",").compactMap { TrackColumn(rawValue: String($0)) })
    }
    static func raw(from hidden: Set<TrackColumn>) -> String {
        hidden.map(\.rawValue).sorted().joined(separator: ",")
    }
    /// The columns to draw, in order. Comments only appear when the window is wide.
    static func visible(layout: TrackColumnLayout, hiddenRaw: String) -> [TrackColumn] {
        let hidden = hidden(from: hiddenRaw)
        return allCases.filter { col in
            !hidden.contains(col) && !(col == .comment && layout != .full)
        }
    }
}

enum TrackSort: String, CaseIterable {
    case title, artist, year, genre, comment, bpm

    func compare(_ a: Track, _ b: Track) -> ComparisonResult {
        switch self {
        case .title: return a.displayTitle.localizedStandardCompare(b.displayTitle)
        case .artist: return a.artist.localizedStandardCompare(b.artist)
        case .year:
            switch (Int(a.year), Int(b.year)) {
            case (nil, nil): return .orderedSame
            case (nil, _): return .orderedDescending
            case (_, nil): return .orderedAscending
            case (let x?, let y?):
                return x < y ? .orderedAscending : (x > y ? .orderedDescending : .orderedSame)
            }
        case .genre: return a.genre.localizedStandardCompare(b.genre)
        case .comment: return a.comment.localizedStandardCompare(b.comment)
        case .bpm:
            switch (a.bpm, b.bpm) {
            case (nil, nil): return .orderedSame
            case (nil, _): return .orderedDescending
            case (_, nil): return .orderedAscending
            case (let x?, let y?):
                return x < y ? .orderedAscending : (x > y ? .orderedDescending : .orderedSame)
            }
        }
    }

    static func sort(_ tracks: [Track], by key: TrackSort, ascending: Bool) -> [Track] {
        tracks.sorted { a, b in
            var result = key.compare(a, b)
            if result == .orderedSame, key != .artist { result = TrackSort.artist.compare(a, b) }
            if result == .orderedSame { result = TrackSort.title.compare(a, b) }
            return ascending ? result == .orderedAscending : result == .orderedDescending
        }
    }
}

/// A thin divider between two column headers. Drag it to change the width of a column;
/// double-click (or double-tap) to put the column back to its normal width.
struct ColumnResizeHandle: View {
    @Environment(\.theme) private var theme
    @Binding var width: Double
    var inverted = false
    var defaultWidth: Double
    @State private var startWidth: Double?

    var body: some View {
        Color.clear
            .frame(width: TrackColumns.spacing, height: 16)   // fixed height: a bare Color would grow to fill the screen
            .overlay(Rectangle().fill(theme.textSecondary.opacity(0.45)).frame(width: 1))
            .contentShape(Rectangle())
            #if os(macOS)
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            #endif
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        if startWidth == nil { startWidth = width }
                        let delta = Double(value.translation.width) * (inverted ? -1 : 1)
                        width = min(600, max(50, (startWidth ?? width) + delta))
                    }
                    .onEnded { _ in startWidth = nil }
            )
            .onTapGesture(count: 2) { width = defaultWidth }
            .accessibilityHidden(true)
    }
}

struct TrackHeaderRow: View {
    @Environment(\.theme) private var theme
    @AppStorage(TrackColumns.artistKey) private var artistWidth = TrackColumns.artistDefault
    @AppStorage(TrackColumns.genreKey) private var genreWidth = TrackColumns.genreDefault
    @AppStorage(TrackColumns.commentKey) private var commentWidth = TrackColumns.commentDefault
    @AppStorage(TrackColumns.hiddenKey) private var hiddenRaw = ""
    let layout: TrackColumnLayout
    let sortKey: TrackSort?
    let ascending: Bool
    let onTap: (TrackSort) -> Void

    private var columns: [TrackColumn] { TrackColumn.visible(layout: layout, hiddenRaw: hiddenRaw) }

    var body: some View {
        HStack(spacing: 0) {
            cell("Title", .title).frame(maxWidth: .infinity, alignment: .leading).background(sortedFill(.title))
            ForEach(Array(columns.enumerated()), id: \.element) { index, column in
                divider(before: column, after: index > 0 ? columns[index - 1] : nil)
                cell(column.title, column.sort)
                    .frame(width: column.fixedWidth ?? CGFloat(width(of: column)), alignment: column.alignment)
                    .background(sortedFill(column.sort))
            }
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(headerText)
        .padding(.horizontal, TrackColumns.inset)
        .padding(.vertical, 6)
        .background(headerBackground, ignoresSafeAreaEdges: [])   // don't paint under the sidebar
        .contextMenu { columnMenu }
    }

    /// Right-click (or long-press) the header to choose which columns to show.
    @ViewBuilder
    private var columnMenu: some View {
        Section("Show columns") {
            ForEach(TrackColumn.allCases) { column in
                Toggle(column.title, isOn: Binding(
                    get: { !TrackColumn.hidden(from: hiddenRaw).contains(column) },
                    set: { show in
                        var hidden = TrackColumn.hidden(from: hiddenRaw)
                        if show { hidden.remove(column) } else { hidden.insert(column) }
                        hiddenRaw = TrackColumn.raw(from: hidden)
                    }))
            }
        }
        Button("Reset columns") {
            hiddenRaw = ""
            artistWidth = TrackColumns.artistDefault
            genreWidth = TrackColumns.genreDefault
            commentWidth = TrackColumns.commentDefault
        }
    }

    private func width(of column: TrackColumn) -> Double {
        switch column {
        case .artist: return artistWidth
        case .genre: return genreWidth
        case .comment: return commentWidth
        default: return column.defaultWidth
        }
    }

    private func binding(for column: TrackColumn) -> Binding<Double> {
        switch column {
        case .artist: return $artistWidth
        case .genre: return $genreWidth
        default: return $commentWidth
        }
    }

    /// The divider in front of a column resizes that column; if it is a fixed one, the
    /// column before it is resized instead.
    @ViewBuilder
    private func divider(before column: TrackColumn, after previous: TrackColumn?) -> some View {
        if column.isResizable {
            ColumnResizeHandle(width: binding(for: column), inverted: true, defaultWidth: column.defaultWidth)
        } else if let previous, previous.isResizable {
            ColumnResizeHandle(width: binding(for: previous), defaultWidth: previous.defaultWidth)
        } else {
            Color.clear.frame(width: TrackColumns.spacing, height: 16)
        }
    }

    private var headerText: Color {
        theme.skin == .deck97 ? theme.text : theme.textSecondary
    }

    private var headerBackground: AnyShapeStyle {
        switch theme.skin {
        case .classic: return AnyShapeStyle(.bar)
        case .deck97: return AnyShapeStyle(Color(hex: 0x4A5068))
        case .brushed:
            return AnyShapeStyle(LinearGradient(colors: [Color(hex: 0xF4F5F7), Color(hex: 0xCFD1D6)],
                                                startPoint: .top, endPoint: .bottom))
        default: return AnyShapeStyle(theme.panel)
        }
    }

    /// Brushed Silver paints the sorted column's header blue.
    @ViewBuilder
    private func sortedFill(_ key: TrackSort) -> some View {
        if theme.skin == .brushed && sortKey == key {
            LinearGradient(colors: [Color(hex: 0x7FADF2), Color(hex: 0x3875D7)], startPoint: .top, endPoint: .bottom)
        } else {
            Color.clear
        }
    }

    private func cell(_ title: String, _ key: TrackSort) -> some View {
        Button { onTap(key) } label: {
            HStack(spacing: 3) {
                Text(title)
                if sortKey == key {
                    Image(systemName: ascending ? "chevron.up" : "chevron.down").font(.caption2)
                }
            }
            .foregroundStyle(theme.skin == .brushed && sortKey == key ? Color.white : headerText)
        }
        .buttonStyle(.plain)
    }
}

struct TrackRow: View {
    @Environment(\.theme) private var theme
    @AppStorage(TrackColumns.artistKey) private var artistWidth = TrackColumns.artistDefault
    @AppStorage(TrackColumns.genreKey) private var genreWidth = TrackColumns.genreDefault
    @AppStorage(TrackColumns.commentKey) private var commentWidth = TrackColumns.commentDefault
    @AppStorage(TrackColumns.hiddenKey) private var hiddenRaw = ""
    let track: Track
    let layout: TrackColumnLayout

    var body: some View {
        switch layout {
        case .compact: compactRow
        case .full, .medium: columnRow
        }
    }

    private var bpmText: String { track.bpm.map { BPMFormat.string(from: $0) } ?? "" }

    private var columnRow: some View {
        HStack(spacing: TrackColumns.spacing) {
            HStack(spacing: 6) {
                if !track.isLocal {
                    Image(systemName: "icloud.and.arrow.down").foregroundStyle(theme.rowSecondary)
                }
                Text(track.displayTitle).lineLimit(1).foregroundStyle(theme.rowText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            ForEach(TrackColumn.visible(layout: layout, hiddenRaw: hiddenRaw)) { column in
                cellText(column)
                    .lineLimit(1)
                    .foregroundStyle(theme.rowSecondary)
                    .frame(width: column.fixedWidth ?? CGFloat(width(of: column)), alignment: column.alignment)
            }
        }
    }

    private func width(of column: TrackColumn) -> Double {
        switch column {
        case .artist: return artistWidth
        case .genre: return genreWidth
        case .comment: return commentWidth
        default: return column.defaultWidth
        }
    }

    @ViewBuilder
    private func cellText(_ column: TrackColumn) -> some View {
        switch column {
        case .artist: Text(track.artist)
        case .year: Text(track.year).monospacedDigit()
        case .genre: Text(track.genre)
        case .comment: Text(track.comment)
        case .bpm: Text(bpmText).monospacedDigit()
        }
    }

    private var compactRow: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if !track.isLocal {
                        Image(systemName: "icloud.and.arrow.down").foregroundStyle(theme.rowSecondary)
                    }
                    Text(track.displayTitle).lineLimit(1)
                }
                if !track.artist.isEmpty {
                    Text(track.artist).font(.subheadline).foregroundStyle(theme.rowSecondary).lineLimit(1)
                }
                if !track.genre.isEmpty || !track.comment.isEmpty {
                    HStack(spacing: 8) {
                        if !track.genre.isEmpty {
                            Text(track.genre)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(Color.accentColor.opacity(0.18)))
                        }
                        if !track.comment.isEmpty {
                            Text(track.comment).font(.caption).foregroundStyle(theme.rowSecondary).lineLimit(1)
                        }
                    }
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                if !bpmText.isEmpty {
                    Text(bpmText).font(.callout.monospacedDigit()).foregroundStyle(theme.rowSecondary)
                }
                if !track.year.isEmpty {
                    Text(track.year).font(.caption.monospacedDigit()).foregroundStyle(theme.rowSecondary)
                }
            }
        }
    }
}

/// Moves the search field's focus into a bool, so the space bar can be left to the
/// search box while you type. (Needs iOS 18 / macOS 15; older systems skip it.)
struct SearchFocusReporter: ViewModifier {
    var isFocused: FocusState<Bool>.Binding

    func body(content: Content) -> some View {
        if #available(iOS 18.0, macOS 15.0, *) {
            content.searchFocused(isFocused)
        } else {
            content
        }
    }
}
