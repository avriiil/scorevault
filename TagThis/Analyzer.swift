import Combine
import Foundation

nonisolated struct AnalyzeOptions: Sendable {
    /// Detect the tempo and write it into the file's BPM tag.
    var detectBPM = true
    /// Also overwrite a BPM that is already in the file. Off = only fill empty BPM tags.
    var replaceBPM = false
    /// Analyse again even if the result is already stored on this device.
    var redo = false
}

nonisolated struct AnalyzeOutcome: Sendable {
    var didWork = false
    var bpmWritten: Double? = nil
    var noTempo = false
}

nonisolated enum AnalyzeWorker {
    /// Analyses one downloaded file: builds the waveform, detects the BPM, stores the result
    /// in the cache and writes the BPM into the file's tag.
    static func process(_ url: URL, _ options: AnalyzeOptions) throws -> AnalyzeOutcome {
        guard let key = AnalysisCache.key(for: url) else {
            throw TagError(message: "Couldn't open the audio.")
        }
        var entry = AnalysisCache.load(key: key) ?? AnalysisCache.Entry()
        var outcome = AnalyzeOutcome()

        if options.redo || entry.points.isEmpty {
            entry.points = try Waveform.points(for: url)
            AnalysisCache.store(entry, key: key)
            outcome.didWork = true
        }

        if options.detectBPM {
            if options.redo || !entry.bpmAnalysed {
                entry.bpm = try BPMDetector.detect(url: url)
                entry.bpmAnalysed = true
                AnalysisCache.store(entry, key: key)
                outcome.didWork = true
            }
            if let value = entry.bpm {
                let current = try TagIO.read(url).bpm
                if (current == nil || options.replaceBPM) && current != value {
                    try TagIO.writeBPM(value, to: url)
                    outcome.bpmWritten = value
                    outcome.didWork = true
                }
            } else {
                outcome.noTempo = true
            }
        }
        return outcome
    }
}

/// Runs "Analyze" over one or many tracks, one at a time.
@MainActor
final class Analyzer: ObservableObject {
    enum Phase { case idle, ready, running, finished }

    @Published private(set) var phase: Phase = .idle
    @Published var options = AnalyzeOptions()
    @Published private(set) var scopeTitle = ""
    @Published private(set) var total = 0
    @Published private(set) var done = 0
    @Published private(set) var currentName = ""
    @Published private(set) var summary = ""
    @Published private(set) var problems: [String] = []

    private var urls: [URL] = []
    private var task: Task<Void, Never>?
    private let library: Library
    private let editor: EditorModel

    init(library: Library, editor: EditorModel) {
        self.library = library
        self.editor = editor
    }

    /// Opens the Analyze sheet for these tracks.
    func prepare(urls: [URL], title: String) {
        guard phase != .running, !urls.isEmpty else { return }
        self.urls = urls
        scopeTitle = title
        total = urls.count
        done = 0
        problems = []
        summary = ""
        phase = .ready
    }

    func close() {
        guard phase != .running else { return }
        phase = .idle
    }

    func stop() { task?.cancel() }

    func start() {
        guard phase == .ready else { return }
        phase = .running
        done = 0
        problems = []
        let options = options
        let urls = urls
        task = Task { [weak self] in
            await self?.run(urls, options)
        }
    }

    private func run(_ urls: [URL], _ options: AnalyzeOptions) async {
        await editor.flush()
        var analysed = 0, written = 0, skipped = 0, noTempo = 0
        var stopped = false

        for url in urls {
            if Task.isCancelled { stopped = true; break }
            currentName = url.deletingPathExtension().lastPathComponent
            do {
                try await ensureDownloaded(url)
                let outcome = try await Task.detached(priority: .utility) {
                    try AnalyzeWorker.process(url, options)
                }.value
                if outcome.didWork { analysed += 1 } else { skipped += 1 }
                if outcome.noTempo { noTempo += 1 }
                if let bpm = outcome.bpmWritten {
                    written += 1
                    library.setBPM(url, bpm)
                    editor.externalBPMChanged(url, to: bpm)
                }
            } catch {
                problems.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
            done += 1
        }

        var parts = ["\(analysed) analysed"]
        if written > 0 { parts.append("BPM written to \(written)") }
        if skipped > 0 { parts.append("\(skipped) already done") }
        if noTempo > 0 { parts.append("no steady tempo in \(noTempo)") }
        if !problems.isEmpty { parts.append("\(problems.count) failed") }
        summary = (stopped ? "Stopped. " : "Done. ") + parts.joined(separator: ", ") + "."
        currentName = ""
        phase = .finished
    }
}
