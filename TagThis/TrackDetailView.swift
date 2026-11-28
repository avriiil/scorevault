import SwiftUI

struct TrackDetailView: View {
    let track: Track
    let onPrevious: () -> Void
    let onNext: () -> Void

    @EnvironmentObject private var config: TagConfig
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var editor: EditorModel
    @AppStorage("autoplay") private var autoplay = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                playerControls
                genreSection
                tagSection
                commentPreview
            }
            .padding()
            .frame(maxWidth: 700, alignment: .leading)
        }
        .navigationTitle(track.displayName)
        .task(id: track.url) {
            async let tagsLoaded: Void = editor.switchTo(track)
            async let audioLoaded: Void = player.load(track.url, autoplay: autoplay)
            await tagsLoaded
            await audioLoaded
        }
        .onDisappear { Task { await editor.flush() } }
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(track.displayName).font(.title2.weight(.semibold))
            Text(track.url.lastPathComponent).font(.footnote).foregroundStyle(.secondary)
            statusLabel
        }
    }

    @ViewBuilder
    private var statusLabel: some View {
        switch editor.status {
        case .idle:
            EmptyView()
        case .loading:
            Label("Loading tags…", systemImage: "arrow.triangle.2.circlepath").font(.footnote).foregroundStyle(.secondary)
        case .saving:
            Label("Saving…", systemImage: "arrow.up.circle").font(.footnote).foregroundStyle(.secondary)
        case .saved:
            Label("Saved to file", systemImage: "checkmark.circle.fill").font(.footnote).foregroundStyle(.green)
        case .error(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.red)
        }
    }

    private var playerControls: some View {
        VStack(spacing: 10) {
            Slider(
                value: Binding(get: { player.position }, set: { player.seek(to: $0) }),
                in: 0...max(player.duration, 1)
            )
            HStack {
                Text(format(player.position)).monospacedDigit()
                Spacer()
                Text(format(player.duration)).monospacedDigit()
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            HStack(spacing: 32) {
                Button(action: onPrevious) { Image(systemName: "backward.fill") }
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 44))
                }
                Button(action: onNext) { Image(systemName: "forward.fill") }
            }
            .buttonStyle(.plain)
            .font(.title2)

            if let message = player.errorMessage {
                Text(message).font(.footnote).foregroundStyle(.red)
            }
        }
    }

    private var genreSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Genres").font(.headline)
            FlowLayout {
                // Genres already in the file that aren't one of your buttons are shown too.
                ForEach(editor.genreExtras, id: \.self) { extra in
                    ChipButton(title: extra, isSelected: true) { editor.removeGenreExtra(extra) }
                }
                ForEach(config.genres, id: \.self) { genre in
                    ChipButton(title: genre, isSelected: editor.selectedGenres.contains(genre)) {
                        editor.toggleGenre(genre)
                    }
                }
            }
            .disabled(!editor.isReady)
            Text("Genre field: \(editor.genrePreview.isEmpty ? "(empty)" : editor.genrePreview)")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }

    private var tagSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Comment tags").font(.headline)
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

    private var commentPreview: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Comments field").font(.headline)
            Text(editor.commentPreview.isEmpty ? "(empty)" : editor.commentPreview)
                .font(.body)
                .foregroundStyle(editor.commentPreview.isEmpty ? .secondary : .primary)
                .textSelection(.enabled)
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
