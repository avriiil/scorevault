import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var config: TagConfig
    @Environment(\.dismiss) private var dismiss
    @AppStorage("autoplay") private var autoplay = true

    @State private var genresText = ""
    @State private var tagsText = ""
    @State private var separatorText = ""
    @State private var genreSeparatorText = ""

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
                    TextField("Genre separator", text: $genreSeparatorText)
                        .autocorrectionDisabled()
                    TextField("Comment tag separator", text: $separatorText)
                        .autocorrectionDisabled()
                } header: {
                    Text("Separators")
                } footer: {
                    Text("Example: \", \" gives \"House, Disco\" and \"Warm-up, Vocal\". Names can't contain their separator.")
                }

                Section {
                    Toggle("Start playing when I select a track", isOn: $autoplay)
                }

                Section {
                    Text("Genre and tag lists are saved on this device only. Enter them on your iPhone and your Mac separately.")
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
                genresText = config.genres.joined(separator: "\n")
                tagsText = config.tags.joined(separator: "\n")
                separatorText = config.separator
                genreSeparatorText = config.genreSeparator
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
        config.setSeparator(separatorText)
        config.setGenreSeparator(genreSeparatorText)
    }
}
