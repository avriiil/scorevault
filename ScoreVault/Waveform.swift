import AVFoundation
import Combine
import Foundation

/// One slice of the track: how tall its bar is and what colour it has.
/// The colour comes from which frequencies dominate: red = low (bass),
/// green = mid, blue = high.
nonisolated struct WavePoint: Sendable {
    var amplitude: Float   // 0...1, bar height
    var red: Float         // 0...1
    var green: Float       // 0...1
    var blue: Float        // 0...1
}

/// Reads a whole audio file once and reduces it to a couple of thousand
/// slices that the waveform view draws.
nonisolated enum Waveform {
    // Band edges for the three colours.
    static let lowCutoff = 250.0
    static let highCutoff = 2500.0

    // Music has far less energy in the highs than in the bass. These gains even that out
    // so highs can still turn a slice blue. Raise a gain to make that colour show up more.
    static let lowGain: Float = 1.0
    static let midGain: Float = 1.5
    static let highGain: Float = 4.0

    // 0 = pastel colours that drift towards white, 1 = fully saturated colours.
    static let saturation: Float = 0.75

    static let defaultBuckets = 2000

    static func points(for url: URL, buckets: Int = defaultBuckets) throws -> [WavePoint] {
        let file = try AVAudioFile(forReading: url)
        var totalFrames = Int(file.length)
        if totalFrames <= 0 {
            // Some files (for example MP3s without a length header) report no length.
            // Estimate it from the duration; reading simply stops at the real end.
            let seconds = CMTimeGetSeconds(AVURLAsset(url: url).duration)
            if seconds.isFinite, seconds > 0 {
                totalFrames = Int(seconds * file.processingFormat.sampleRate)
            }
        }
        guard totalFrames > 0, buckets > 0 else {
            throw TagError(message: "Couldn't work out the length of this file.")
        }

        let framesPerBucket = max(1, Int((Double(totalFrames) / Double(buckets)).rounded(.up)))
        let chunk: AVAudioFrameCount = 32768
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunk) else {
            throw TagError(message: "Couldn't analyse the audio.")
        }

        // Two one-pole low-pass filters split the signal into three bands:
        // low = below lowCutoff, mid = between the cutoffs, high = above highCutoff.
        let sampleRate = file.processingFormat.sampleRate
        let lowCoefficient = Float(1 - exp(-2 * Double.pi * lowCutoff / sampleRate))
        let highCoefficient = Float(1 - exp(-2 * Double.pi * highCutoff / sampleRate))
        var lowPass: Float = 0
        var highPass: Float = 0

        var totalEnergy = [Float](repeating: 0, count: buckets)
        var lowEnergy = [Float](repeating: 0, count: buckets)
        var midEnergy = [Float](repeating: 0, count: buckets)
        var highEnergy = [Float](repeating: 0, count: buckets)
        var counts = [Float](repeating: 0, count: buckets)

        var position = 0
        while position < totalFrames {
            do {
                try file.read(into: buffer, frameCount: chunk)
            } catch {
                break   // some MP3s report a slightly wrong length; stop at the end of the data
            }
            let n = Int(buffer.frameLength)
            if n == 0 { break }
            guard let data = buffer.floatChannelData else { break }
            let channels = Int(buffer.format.channelCount)

            for i in 0..<n {
                var mono: Float = 0
                for c in 0..<channels { mono += data[c][i] }
                mono /= Float(channels)

                lowPass += lowCoefficient * (mono - lowPass)
                highPass += highCoefficient * (mono - highPass)
                let low = lowPass
                let mid = highPass - lowPass
                let high = mono - highPass

                let b = min(buckets - 1, (position + i) / framesPerBucket)
                totalEnergy[b] += mono * mono
                lowEnergy[b] += low * low
                midEnergy[b] += mid * mid
                highEnergy[b] += high * high
                counts[b] += 1
            }
            position += n
        }

        // Bar height: overall loudness (RMS) of each slice, scaled so loud sections fill
        // most of the height and quiet sections stay visibly lower.
        var loudness = [Float](repeating: 0, count: buckets)
        for b in 0..<buckets where counts[b] > 0 {
            loudness[b] = (totalEnergy[b] / counts[b]).squareRoot()
        }
        let loudnessReference = reference(loudness)

        var points: [WavePoint] = []
        points.reserveCapacity(buckets)
        for b in 0..<buckets {
            let amplitude = pow(min(1, loudness[b] / loudnessReference), 0.9)

            var r: Float = 0, g: Float = 0, bl: Float = 0
            if counts[b] > 0 {
                r = (lowEnergy[b] / counts[b]).squareRoot() * lowGain
                g = (midEnergy[b] / counts[b]).squareRoot() * midGain
                bl = (highEnergy[b] / counts[b]).squareRoot() * highGain
            }
            let strongest = max(r, g, bl)
            if strongest > 0.000_001 {
                r /= strongest; g /= strongest; bl /= strongest
                // Remove part of the shared level so the strongest band stands out
                // instead of everything mixing into white, then scale back to full.
                let shared = min(r, g, bl) * saturation
                r -= shared; g -= shared; bl -= shared
                let top = max(r, g, bl, 0.000_001)
                r /= top; g /= top; bl /= top
            }
            points.append(WavePoint(amplitude: amplitude, red: r, green: g, blue: bl))
        }
        return points
    }

    /// A loud-but-not-extreme value (98th percentile) to scale against.
    private static func reference(_ values: [Float]) -> Float {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 1 }
        let index = min(sorted.count - 1, Int(Float(sorted.count) * 0.98))
        return max(sorted[index], 0.000_001)
    }
}

@MainActor
final class WaveformModel: ObservableObject {
    @Published private(set) var points: [WavePoint] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private var cache: [URL: [WavePoint]] = [:]
    private var currentURL: URL?

    func load(_ url: URL) async {
        currentURL = url
        points = []
        errorMessage = nil
        if let cached = cache[url] {
            points = cached
            isLoading = false
            return
        }
        isLoading = true
        do {
            try await ensureDownloaded(url)
            let result = try await Task.detached(priority: .utility) { () -> [WavePoint] in
                // Use the stored waveform if this track was analysed before.
                let key = AnalysisCache.key(for: url)
                if let key, let stored = AnalysisCache.load(key: key), !stored.points.isEmpty {
                    return stored.points
                }
                let fresh = try Waveform.points(for: url)
                if let key { AnalysisCache.storeWaveform(fresh, key: key) }
                return fresh
            }.value
            guard currentURL == url else { return }   // a different track was selected meanwhile
            cache[url] = result
            points = result
        } catch {
            // No waveform for this file; playback and tagging still work.
            if currentURL == url { errorMessage = "No waveform: \(error.localizedDescription)" }
        }
        if currentURL == url { isLoading = false }
    }
}
