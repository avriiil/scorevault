import SwiftUI

struct SmartPlaylistEditor: View {
    @State var draft: SmartPlaylist
    let onSave: (SmartPlaylist) -> Void

    @EnvironmentObject private var library: Library
    @EnvironmentObject private var config: TagConfig
    @Environment(\.dismiss) private var dismiss

    private var matchCount: Int {
        library.tracks.filter { $0.tagsLoaded && draft.matches($0, config: config) }.count
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $draft.name)
                }
                Section {
                    Picker("Match", selection: $draft.matchAll) {
                        Text("all of the rules").tag(true)
                        Text("any of the rules").tag(false)
                    }
                    ForEach($draft.rules) { $rule in
                        RuleRow(rule: $rule) {
                            draft.rules.removeAll { $0.id == rule.id }
                        }
                    }
                    Button("Add Rule", systemImage: "plus") {
                        draft.rules.append(SmartRule(label: config.genres.first ?? ""))
                    }
                } header: {
                    Text("Rules")
                } footer: {
                    Text("\"Has\" matches whole buttons. \"Contains\" also finds a value inside a field with several values, like 1 in \"1 / 7\", whatever separator the file uses. Tracks without a BPM never match a BPM rule. Cloud-only tracks match once their tags have been read.")
                }
                Section {
                    Text("\(matchCount) matching \(matchCount == 1 ? "track" : "tracks") right now")
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Smart Playlist")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        onSave(draft)
                        dismiss()
                    }
                    .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .frame(minWidth: 480, minHeight: 520)
    }
}

private struct RuleRow: View {
    @Binding var rule: SmartRule
    let onRemove: () -> Void
    @EnvironmentObject private var config: TagConfig

    private var options: [String] {
        let base = rule.field == .genre ? config.genres : config.tags
        // Keep a value that is no longer one of your buttons so the rule stays visible.
        return (rule.label.isEmpty || base.contains(rule.label)) ? base : base + [rule.label]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("Field", selection: $rule.field) {
                    Text("BPM").tag(SmartRule.Field.bpm)
                    Text("Genre").tag(SmartRule.Field.genre)
                    Text("Comment").tag(SmartRule.Field.tag)
                }
                .labelsHidden()
                .fixedSize()
                .onChange(of: rule.field) { _, field in
                    if field != .bpm { rule.label = (field == .genre ? config.genres : config.tags).first ?? "" }
                }

                if rule.field == .bpm {
                    Picker("Condition", selection: $rule.bpmMode) {
                        Text("is between").tag(SmartRule.BPMMode.between)
                        Text("is at least").tag(SmartRule.BPMMode.atLeast)
                        Text("is at most").tag(SmartRule.BPMMode.atMost)
                        Text("is about").tag(SmartRule.BPMMode.equals)
                    }
                    .labelsHidden()
                    .fixedSize()
                } else {
                    Picker("Condition", selection: condition) {
                        Text("has").tag(Condition.has)
                        Text("contains").tag(Condition.contains)
                        Text("doesn't have").tag(Condition.doesNotHave)
                        Text("doesn't contain").tag(Condition.doesNotContain)
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                Spacer()
                Button(role: .destructive, action: onRemove) {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.borderless)
            }

            if rule.field == .bpm {
                HStack {
                    bpmField($rule.low)
                    if rule.bpmMode == .between {
                        Text("and")
                        bpmField($rule.high)
                    }
                    Text("BPM").foregroundStyle(.secondary)
                }
            } else {
                Picker("Value", selection: $rule.label) {
                    ForEach(options, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
        }
        .padding(.vertical, 4)
    }

    private enum Condition: Hashable { case has, contains, doesNotHave, doesNotContain }

    /// One menu for the two switches stored in the rule ("doesn't" and "contains").
    private var condition: Binding<Condition> {
        Binding(
            get: {
                switch (rule.negate, rule.contains) {
                case (false, false): .has
                case (false, true): .contains
                case (true, false): .doesNotHave
                case (true, true): .doesNotContain
                }
            },
            set: { c in
                rule.negate = (c == .doesNotHave || c == .doesNotContain)
                rule.contains = (c == .contains || c == .doesNotContain)
            }
        )
    }

    private func bpmField(_ value: Binding<Double>) -> some View {
        TextField("BPM", value: value, format: .number)
            .multilineTextAlignment(.trailing)
            .frame(width: 70)
            #if os(iOS)
            .keyboardType(.decimalPad)
            #endif
            .textFieldStyle(.roundedBorder)
    }
}
