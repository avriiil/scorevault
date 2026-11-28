import Foundation
import AVFoundation
import Combine

/// Plays one track at a time. The file is loaded into memory first, so
/// writing tags to the file while it plays can never disturb playback.
@MainActor
final class Player: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var isPlaying = false
    @Published private(set) var position: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var errorMessage: String?

    /// Called when a track plays to its end (used to jump to the next track).
    var onFinished: (() -> Void)?

    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var loadID = UUID()

    override init() {
        super.init()
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
    }

    func load(_ url: URL, autoplay: Bool) async {
        stop()
        let id = UUID()
        loadID = id
        errorMessage = nil
        do {
            try await ensureDownloaded(url)
            let data = try await Task.detached(priority: .userInitiated) {
                try Data(contentsOf: url)
            }.value
            guard id == loadID else { return }
            let p = try AVAudioPlayer(data: data, fileTypeHint: Player.typeHint(for: url))
            p.delegate = self
            p.prepareToPlay()
            player = p
            duration = p.duration
            position = 0
            if autoplay { play() }
        } catch is CancellationError {
            // Another track was selected; nothing to report.
        } catch {
            if id == loadID { errorMessage = error.localizedDescription }
        }
    }

    func play() {
        guard let player else { return }
        player.play()
        isPlaying = true
        startTimer()
    }

    func pause() {
        player?.pause()
        isPlaying = false
        timer?.invalidate()
        timer = nil
    }

    func toggle() {
        isPlaying ? pause() : play()
    }

    func seek(to time: TimeInterval) {
        guard let player else { return }
        player.currentTime = min(max(0, time), player.duration)
        position = player.currentTime
    }

    func stop() {
        player?.stop()
        player = nil
        timer?.invalidate()
        timer = nil
        isPlaying = false
        position = 0
        duration = 0
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let p = self.player else { return }
                self.position = p.currentTime
            }
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.isPlaying = false
            self.timer?.invalidate()
            self.timer = nil
            self.position = 0
            if flag { self.onFinished?() }
        }
    }

    nonisolated static func typeHint(for url: URL) -> String? {
        switch url.pathExtension.lowercased() {
        case "mp3": return AVFileType.mp3.rawValue
        case "m4a": return AVFileType.m4a.rawValue
        case "wav": return AVFileType.wav.rawValue
        case "aif", "aiff", "aifc": return AVFileType.aiff.rawValue
        default: return nil
        }
    }
}
