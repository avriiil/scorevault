import SwiftUI

struct AnalyzeSheet: View {
    @EnvironmentObject private var analyzer: Analyzer

    var body: some View {
        NavigationStack {
            Form {
                switch analyzer.phase {
                case .idle:
                    EmptyView()
                case .ready:
                    setup
                case .running:
                    progress
                case .finished:
                    results
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Analyze")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if analyzer.phase == .running {
                        Button("Stop") { analyzer.stop() }
                    } else {
                        Button(analyzer.phase == .finished ? "Close" : "Cancel") { analyzer.close() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if analyzer.phase == .ready {
                        Button("Start") { analyzer.start() }
                    }
                }
            }
        }
        .frame(minWidth: 420, minHeight: 380)
        .interactiveDismissDisabled(analyzer.phase == .running)
    }

    @ViewBuilder
    private var setup: some View {
        Section {
            Text("\(analyzer.total) \(analyzer.total == 1 ? "track" : "tracks") · \(analyzer.scopeTitle)")
        } footer: {
            Text("Builds the waveform so it opens instantly next time, and detects the tempo.")
        }
        Section {
            Toggle("Detect BPM and write it to the file", isOn: $analyzer.options.detectBPM)
            Toggle("Replace BPM that is already in the file", isOn: $analyzer.options.replaceBPM)
                .disabled(!analyzer.options.detectBPM)
            Toggle("Analyse again even if already done", isOn: $analyzer.options.redo)
        } footer: {
            Text("With the replace switch off, only tracks with an empty BPM get a value, so BPMs you set or checked yourself stay as they are. Files still in iCloud are downloaded first. Keep the app open while it runs.")
        }
    }

    @ViewBuilder
    private var progress: some View {
        Section {
            ProgressView(value: Double(analyzer.done), total: Double(max(analyzer.total, 1)))
            Text("\(analyzer.done) of \(analyzer.total)")
                .monospacedDigit()
            if !analyzer.currentName.isEmpty {
                Text(analyzer.currentName).foregroundStyle(.secondary).lineLimit(1)
            }
        } footer: {
            Text("Stop finishes the current track and then halts. Work already done is kept.")
        }
    }

    @ViewBuilder
    private var results: some View {
        Section { Text(analyzer.summary) }
        if !analyzer.problems.isEmpty {
            Section("Problems") {
                ForEach(analyzer.problems, id: \.self) { Text($0).font(.footnote) }
            }
        }
    }
}
