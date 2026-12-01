import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var config: TagConfig
    @EnvironmentObject private var themeStore: ThemeStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("autoplay") private var autoplay = true
    @AppStorage(BPMDetector.rangeKey) private var bpmRange = "wide"

    @State private var genresText = ""
    @State private var tagsText = ""
    @State private var tagSymbolText = ""
    @State private var tagSpaceBefore = false
    @State private var tagSpaceAfter = true
    @State private var genreSymbolText = ""
    @State private var genreSpaceBefore = false
    @State private var genreSpaceAfter = true
    @State private var cacheText = ""

    private static func describeCache() -> String {
        let usage = AnalysisCache.usage()
        let size = ByteCountFormatter.string(fromByteCount: Int64(usage.bytes), countStyle: .file)
        return "\(usage.count) tracks, \(size)"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $genresText)
                        .frame(minHeight: 150)
                        .font(.body)
                } header: {
                    Text("Genre buttons")
                } footer: {
                    Text("One per line. You can select several genres per track; they are joined into the file's Genre field.")
                }

                Section {
                    TextEditor(text: $tagsText)
                        .frame(minHeight: 150)
                        .font(.body)
                } header: {
                    Text("Comment tag buttons")
                } footer: {
                    Text("One per line. Selected tags are joined into one string in the Comments field. A tag can't contain the separator below.")
                }

                Section {
                    TextField("Genre separator symbol", text: $genreSymbolText)
                        .autocorrectionDisabled()
                    Toggle("Space before genre separator", isOn: $genreSpaceBefore)
                    Toggle("Space after genre separator", isOn: $genreSpaceAfter)
                    TextField("Comment tag separator symbol", text: $tagSymbolText)
                        .autocorrectionDisabled()
                    Toggle("Space before comment tag separator", isOn: $tagSpaceBefore)
                    Toggle("Space after comment tag separator", isOn: $tagSpaceAfter)
                } header: {
                    Text("Separators")
                } footer: {
                    Text("Type just the symbol, for example / or , and use the switches to add a space before and after it. With / and both spaces on you get \"House / Disco\". Names can't contain their separator.")
                }

                Section {
                    Picker("Skin", selection: $themeStore.skin) {
                        ForEach(Skin.allCases) { skin in
                            Text(skin.displayName).tag(skin)
                        }
                    }
                } header: {
                    Text("Look")
                } footer: {
                    Text(themeStore.skin.summary + " The skin is remembered on this device.")
                }

                Section {
                    Toggle("Start playing when I select a track", isOn: $autoplay)
                }

                Section {
                    Picker("BPM range", selection: $bpmRange) {
                        ForEach(BPMDetector.ranges, id: \.id) { range in
                            Text(range.name).tag(range.id)
                        }
                    }
                } header: {
                    Text("BPM detection")
                } footer: {
                    Text("Detection only answers with a tempo inside this range, like the BPM range in rekordbox. Pick the narrowest range that covers your music; it prevents half and double tempo mistakes. Run Analyze again with \"Analyse again\" and \"Replace BPM\" to apply it.")
                }

                Section {
                    Button("Reset genre and tag buttons to the built-in lists") {
                        genresText = TagConfig.defaultGenres.joined(separator: "\n")
                        tagsText = TagConfig.defaultTags.joined(separator: "\n")
                    }
                } footer: {
                    Text("Fills the two lists above with the built-in genres and tags. Tap Done to apply and sync them.")
                }

                Section {
                    LabeledContent("Stored analysis", value: cacheText)
                    Button("Clear stored analysis", role: .destructive) {
                        AnalysisCache.clear()
                        cacheText = Self.describeCache()
                    }
                } header: {
                    Text("Waveform cache")
                } footer: {
                    Text("Waveforms and detected BPMs are remembered on this device so tracks open faster. Clearing only removes this stored copy; it is rebuilt when needed.")
                }

                Section {
                    Text("Genre and tag lists, and the separators, are saved in your music folder and sync between your devices through iCloud Drive.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { apply(); dismiss() }
                }
            }
            .onAppear {
                cacheText = Self.describeCache()
                genresText = config.genres.joined(separator: "\n")
                tagsText = config.tags.joined(separator: "\n")
                tagSymbolText = config.tagSymbol
                tagSpaceBefore = config.tagSpaceBefore
                tagSpaceAfter = config.tagSpaceAfter
                genreSymbolText = config.genreSymbol
                genreSpaceBefore = config.genreSpaceBefore
                genreSpaceAfter = config.genreSpaceAfter
            }
            .onDisappear { apply() }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 640)
        #endif
    }

    private func lines(_ text: String) -> [String] {
        var seen = Set<String>()
        return text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private func apply() {
        guard !genresText.isEmpty || !tagsText.isEmpty else { return }
        config.genres = lines(genresText)
        config.tags = lines(tagsText)
        config.setTagSeparator(symbol: tagSymbolText, spaceBefore: tagSpaceBefore, spaceAfter: tagSpaceAfter)
        config.setGenreSeparator(symbol: genreSymbolText, spaceBefore: genreSpaceBefore, spaceAfter: genreSpaceAfter)
        config.saveToFolder()
    }
}
