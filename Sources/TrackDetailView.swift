import SwiftUI

struct TrackDetailView: View {
    let track: Track
    @Binding var fieldActive: Bool
    let onPrevious: () -> Void
    let onNext: () -> Void

    @EnvironmentObject private var config: TagConfig
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var editor: EditorModel
    @AppStorage("autoplay") private var autoplay = true
    @StateObject private var waveform = WaveformModel()
    @Environment(\.theme) private var theme
    private enum Field: Hashable { case extra, title, artist, year, played, notes }
    @FocusState private var focusedField: Field?
    @State private var titleDraft = ""
    @State private var artistDraft = ""
    @State private var yearDraft = ""
    @State private var showSettings = false

    private static let bpmColumnWidth: CGFloat = 116

    // iPhone top-bar title sizes.
    #if os(iOS)
    private static let titleSize: CGFloat = 26
    private static let artistSize: CGFloat = 24
    #endif

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if theme.skin == .deck97 { DeckTitleBar() }
                #if os(macOS)
                macHeader
                #endif
                playerControls
                genreSection
                tagSection
                playedSection
                notesSection
                titleArtistSection
                commentPreview
            }
            .padding()
            .frame(maxWidth: 700, alignment: .leading)
            .foregroundStyle(theme.text)
        }
        .fontDesign(theme.design)
        .skinBackground()
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            #if os(iOS)
            ToolbarItem(placement: .principal) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(track.displayTitle).font(.system(size: Self.titleSize, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    if !track.artist.isEmpty || !track.year.isEmpty {
                        HStack(alignment: .firstTextBaseline) {
                            Text(track.artist).font(.system(size: Self.artistSize)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
                            Spacer(minLength: 8)
                            if !track.year.isEmpty {
                                Text(track.year).font(.system(size: 13).monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            #endif
            ToolbarItemGroup(placement: .primaryAction) {
                statusIcon
                Menu {
                    Button("Edit Genres & Comment Tags…", systemImage: "tag") { showSettings = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .onChange(of: focusedField) { _, focused in fieldActive = focused != nil }
        .onChange(of: track.displayName) { _, _ in
            player.setNowPlaying(title: track.displayTitle, artist: track.artist)
        }
        .task(id: track.url) {
            player.setNowPlaying(title: track.displayTitle, artist: track.artist)
            async let tagsLoaded: Void = editor.switchTo(track)
            // Playback first: the waveform is only calculated once the track is playing,
            // so it can never delay the start of the music.
            await player.load(track.url, autoplay: autoplay)
            guard !Task.isCancelled else { return }
            await waveform.load(track.url)
            await tagsLoaded
        }
        .onDisappear {
            fieldActive = false
            Task { await editor.flush() }
        }
    }

    // MARK: Sections

    #if os(macOS)
    /// On the Mac the title sits at the top of the page, in large type.
    private var macHeader: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(track.displayTitle)
                .font(.system(size: 30, weight: .semibold))
                .lineLimit(2)
            if !track.artist.isEmpty || !track.year.isEmpty {
                HStack(alignment: .firstTextBaseline) {
                    Text(track.artist)
                        .font(.system(size: 22))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 12)
                    if !track.year.isEmpty {
                        Text(track.year)
                            .font(.system(size: 14).monospacedDigit())
                            .foregroundStyle(theme.textSecondary)
                    }
                }
            }
        }
        .textSelection(.enabled)
        .modifier(DeckReadoutIfNeeded())
    }
    #endif

    /// Small save indicator in the top bar (no layout space needed).
    @ViewBuilder
    private var statusIcon: some View {
        switch editor.status {
        case .idle:
            EmptyView()
        case .loading:
            ProgressView().controlSize(.small)
        case .saving:
            Image(systemName: "arrow.up.circle").foregroundStyle(.secondary)
        case .saved:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .error(let message):
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .help(message)
        }
    }

    private var playerControls: some View {
        VStack(spacing: 10) {
            WaveformView(
                points: waveform.points,
                progress: player.duration > 0 ? min(1, player.position / player.duration) : 0,
                isLoading: waveform.isLoading,
                onSeek: { fraction in player.seek(to: fraction * player.duration) }
            )
            if let message = waveform.errorMessage {
                HStack {
                    Text(message).font(.footnote).foregroundStyle(theme.textSecondary)
                    Button("Retry") { Task { await waveform.load(track.url) } }
                        .font(.footnote)
                }
            }
            HStack {
                Text(format(player.position)).monospacedDigit()
                Spacer()
                BandLegend()
                Spacer()
                Text(format(player.duration)).monospacedDigit()
            }
            .font(.caption)
            .foregroundStyle(theme.textSecondary)

            // The controls are centred in the space left of the BPM box.
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                TransportControls(isPlaying: player.isPlaying,
                                  onPrevious: onPrevious,
                                  onToggle: { player.toggle() },
                                  onNext: onNext)
                Spacer(minLength: 8)
                bpmField
            }

            if let message = player.errorMessage {
                Text(message).font(.footnote).foregroundStyle(.red)
            }
        }
    }

    private var bpmField: some View {
        VStack(alignment: .trailing, spacing: 6) {
            Text("BPM")
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.textSecondary)
            TextField("—", text: Binding(get: { editor.bpmText }, set: { editor.setBPM($0) }))
                .font(.system(size: 28, weight: .bold, design: theme.readoutDesign).monospacedDigit())
                .foregroundStyle(theme.readout)
                .shadow(color: theme.skin == .deck97 ? theme.readout.opacity(0.2) : .clear, radius: 1.5)
                .multilineTextAlignment(.trailing)
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
                .textFieldStyle(.plain)
                .focused($focusedField, equals: .extra)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(width: Self.bpmColumnWidth)
                .skinField()

            Button {
                Task { await editor.detectBPM() }
            } label: {
                if editor.isDetectingBPM {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Analysing…")
                    }
                } else {
                    Label("Detect", systemImage: "waveform")
                }
            }
            .skinSmallButton()
            .disabled(editor.isDetectingBPM)

            #if os(macOS)
            HStack(spacing: 6) {
                Button("÷2") { editor.halveBPM() }
                    .skinSmallButton()
                Button("×2") { editor.doubleBPM() }
                    .skinSmallButton()
            }
            .disabled(editor.isDetectingBPM || editor.bpmText.isEmpty)
            #endif

            if let note = editor.bpmNote {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.trailing)
            }
        }
        .frame(width: Self.bpmColumnWidth, alignment: .trailing)
        .disabled(!editor.isReady)
    }

    private var genreSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Genres")
            FlowLayout {
                // Genres already in the file that aren't one of your buttons are shown too.
                ForEach(editor.genreExtras, id: \.self) { extra in
                    ChipButton(title: extra, isSelected: true) { editor.removeGenreExtra(extra) }
                }
                ForEach(config.genres, id: \.self) { genre in
                    ChipButton(title: genre, isSelected: editor.selectedGenres.contains(genre), isGenre: true) {
                        editor.toggleGenre(genre)
                    }
                }
            }
            .disabled(!editor.isReady)
        }
    }

    private var tagSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Comment tags")
            FlowLayout {
                ForEach(config.tags, id: \.self) { tag in
                    ChipButton(title: tag, isSelected: editor.selectedTags.contains(tag)) {
                        editor.toggleTag(tag)
                    }
                }
            }
            .disabled(!editor.isReady)
        }
    }

    private var titleArtistSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Title & artist")
                .onAppear { titleDraft = editor.titleText; artistDraft = editor.artistText; yearDraft = editor.yearText }
            TextField("Title", text: $titleDraft)
                .skinTextField()
                .focused($focusedField, equals: .title)
                .disabled(!editor.isReady)
                .onChange(of: titleDraft) { _, value in editor.setTitle(value) }
                .onChange(of: editor.titleText) { _, value in if value != titleDraft { titleDraft = value } }
            TextField("Artist", text: $artistDraft)
                .skinTextField()
                .focused($focusedField, equals: .artist)
                .disabled(!editor.isReady)
                .onChange(of: artistDraft) { _, value in editor.setArtist(value) }
                .onChange(of: editor.artistText) { _, value in if value != artistDraft { artistDraft = value } }
            TextField("Year", text: $yearDraft)
                .skinTextField()
                .focused($focusedField, equals: .year)
                .disabled(!editor.isReady)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .onChange(of: yearDraft) { _, value in editor.setYear(value) }
                .onChange(of: editor.yearText) { _, value in if value != yearDraft { yearDraft = value } }
            Text("Fix typos here. Saved in the file's Title, Artist and Year tags.")
                .font(.footnote)
                .foregroundStyle(theme.textSecondary)
        }
    }

    private var playedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Played")
            TextField("Venue / event and date", text: Binding(get: { editor.playedText },
                                                              set: { editor.setPlayed($0) }),
                      axis: .vertical)
                .lineLimit(1...4)
                .skinTextField()
                .focused($focusedField, equals: .played)
                .disabled(!editor.isReady)
            HStack {
                Button("Add today's date") { editor.addTodayToPlayed() }
                    .skinSmallButton()
                    .disabled(!editor.isReady)
                Text("Saved in the Composer field")
                    .font(.footnote)
                    .foregroundStyle(theme.textSecondary)
            }
        }
    }

    private var notesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Notes to self")
            TextField("Things to remember about this track", text: Binding(get: { editor.notesText },
                                                                          set: { editor.setNotes($0) }),
                      axis: .vertical)
                .lineLimit(3...10)
                .skinTextField()
                .focused($focusedField, equals: .notes)
                .disabled(!editor.isReady)
            Text("Saved in the file's Lyrics tag")
                .font(.footnote)
                .foregroundStyle(theme.textSecondary)
        }
    }

    private var commentPreview: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(text: "Comments field")
            Text(editor.commentPreview.isEmpty ? "(empty)" : editor.commentPreview)
                .font(.body)
                .foregroundStyle(editor.commentPreview.isEmpty ? theme.textSecondary : theme.text)
                .textSelection(.enabled)
                .skinReadout()
            if !editor.extras.isEmpty {
                HStack {
                    Text("Includes existing text that isn't one of your tags.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("Remove it") { editor.clearOtherText() }
                        .font(.footnote)
                }
            }
        }
    }

    private func format(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
