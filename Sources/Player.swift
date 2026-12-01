import Combine
import Foundation
import AVFoundation
import MediaPlayer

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
    /// Called by the keyboard's next/previous media keys.
    var onNext: (() -> Void)?
    var onPrevious: (() -> Void)?

    private var nowTitle = ""
    private var nowArtist = ""

    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var loadID = UUID()

    override init() {
        super.init()
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        setupRemoteCommands()
    }

    /// Name shown in the system's Now Playing controls (media keys, lock screen).
    func setNowPlaying(title: String, artist: String) {
        nowTitle = title
        nowArtist = artist
        updateNowPlaying()
    }

    /// Makes the play/pause, next and previous keys on the keyboard (and headphones,
    /// lock screen, Control Centre) control ScoreVault.
    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.play() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.toggle() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onNext?() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onPrevious?() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: event.positionTime) }
            return .success
        }
    }

    private func updateNowPlaying() {
        let center = MPNowPlayingInfoCenter.default()
        guard let player else {
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            return
        }
        center.nowPlayingInfo = [
            MPMediaItemPropertyTitle: nowTitle,
            MPMediaItemPropertyArtist: nowArtist,
            MPMediaItemPropertyPlaybackDuration: player.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        center.playbackState = isPlaying ? .playing : .paused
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
            if autoplay { play() } else { updateNowPlaying() }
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
        updateNowPlaying()
    }

    func pause() {
        player?.pause()
        isPlaying = false
        timer?.invalidate()
        timer = nil
        updateNowPlaying()
    }

    func toggle() {
        isPlaying ? pause() : play()
    }

    func seek(to time: TimeInterval) {
        guard let player else { return }
        player.currentTime = min(max(0, time), player.duration)
        position = player.currentTime
        updateNowPlaying()
    }

    func stop() {
        player?.stop()
        player = nil
        timer?.invalidate()
        timer = nil
        isPlaying = false
        position = 0
        duration = 0
        updateNowPlaying()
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
