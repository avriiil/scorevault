import AVFoundation
import Foundation

/// Formatting and parsing of BPM values, with up to two decimals.
nonisolated enum BPMFormat {
    /// 128.0 -> "128", 127.98 -> "127.98", 127.5 -> "127.5"
    static func string(from value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        var s = String(format: "%.2f", rounded)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }

    /// Keeps only what can be a BPM: up to 3 digits, then optionally "." and up to 2 decimals.
    /// A comma is accepted as the decimal separator.
    static func clean(_ text: String) -> String {
        var out = ""
        var seenDot = false
        var integerDigits = 0
        var decimals = 0
        for ch in text {
            if ch.isASCII && ch.isNumber {
                if seenDot {
                    if decimals < 2 { out.append(ch); decimals += 1 }
                } else if integerDigits < 3 {
                    out.append(ch)
                    integerDigits += 1
                }
            } else if (ch == "." || ch == ","), !seenDot, !out.isEmpty {
                seenDot = true
                out.append(".")
            }
        }
        return out
    }

    static func value(from text: String) -> Double? {
        guard let v = Double(text), v > 0 else { return nil }
        return (v * 100).rounded() / 100
    }
}

/// Estimates the tempo of a track from the audio.
///
/// 1. Measures how sharply the low, mid and high frequencies change 200 times a second
///    (an "onset strength" curve; drum hits show up as peaks).
/// 2. Finds where that curve repeats (autocorrelation) and where a regular beat grid lines
///    up with the onsets, and combines both to pick the tempo. Only tempos inside the
///    chosen BPM range are considered.
/// 3. Fine-tunes in 0.01 BPM steps by checking how well a regular beat grid at each
///    tempo lines up with the peaks across the whole track.
///
/// It works best on music with a steady beat. If it picks half or double the real
/// tempo, narrow the BPM range in Settings.
nonisolated enum BPMDetector {
    /// The tempo range the detector may answer with (like rekordbox's "BPM range" setting).
    /// A narrower range is the best protection against half/double-tempo mistakes.
    static let rangeKey = "bpmRange"
    static let ranges: [(id: String, name: String, low: Double, high: Double)] = [
        ("wide", "60–200 (anything)", 60, 200),
        ("club", "75–155 (most club music)", 75, 155),
        ("fast", "85–175 (includes drum & bass)", 85, 175),
        ("slow", "60–130 (hip-hop, downtempo)", 60, 130),
    ]
    private static var selectedRange: (low: Double, high: Double) {
        let id = UserDefaults.standard.string(forKey: rangeKey) ?? "wide"
        let r = ranges.first { $0.id == id } ?? ranges[0]
        return (r.low, r.high)
    }
    static var minBPM: Double { selectedRange.low }
    static var maxBPM: Double { selectedRange.high }
    /// Centre of the range on a logarithmic scale, used only as a gentle tie-breaker.
    static var preferredBPM: Double { (minBPM * maxBPM).squareRoot() }

    /// Returns nil if no steady tempo could be found.
    static func detect(url: URL) throws -> Double? {
        let (flux, rate) = try onsetStrength(of: url)
        guard flux.count > Int(rate * 20) else { return nil }   // needs at least ~20 seconds
        let curve = prepare(flux, rate: rate)
        return tempo(curve, rate: rate)
    }

    // MARK: Step 1: onset strength

    private static let bandCutoffs: [Double] = [100, 250, 600, 1500, 4000]
    private static let bandWeights: [Float] = [1.6, 1.4, 1.0, 0.8, 0.6, 0.5]

    private static func onsetStrength(of url: URL) throws -> ([Float], Double) {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let sampleRate = format.sampleRate
        let hop = max(1, Int((sampleRate / 200).rounded()))
        let rate = sampleRate / Double(hop)
        let totalFrames = Int(file.length)
        guard totalFrames > 0 else { return ([], rate) }

        let chunk: AVAudioFrameCount = 32768
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else {
            throw TagError(message: "Couldn't analyse the audio.")
        }

        // Six frequency bands from cascaded one-pole filters.
        let bands = bandCutoffs.count + 1
        let coefficients = bandCutoffs.map { Float(1 - exp(-2 * Double.pi * $0 / sampleRate)) }
        var lowPasses = [Float](repeating: 0, count: bandCutoffs.count)
        var sums = [Float](repeating: 0, count: bands)
        var previous = [Float](repeating: 0, count: bands)
        var bandFlux = [[Float]](repeating: [], count: bands)
        for b in 0..<bands { bandFlux[b].reserveCapacity(totalFrames / hop + 1) }
        var inHop = 0

        var position = 0
        while position < totalFrames {
            do {
                try file.read(into: buffer, frameCount: chunk)
            } catch {
                break
            }
            let n = Int(buffer.frameLength)
            if n == 0 { break }
            guard let data = buffer.floatChannelData else { break }
            let channels = Int(format.channelCount)

            for i in 0..<n {
                var mono: Float = 0
                for c in 0..<channels { mono += data[c][i] }
                mono /= Float(channels)

                var lower: Float = 0
                for k in 0..<lowPasses.count {
                    lowPasses[k] += coefficients[k] * (mono - lowPasses[k])
                    let band = lowPasses[k] - lower
                    sums[k] += band * band
                    lower = lowPasses[k]
                }
                let top = mono - lower
                sums[bands - 1] += top * top
                inHop += 1

                if inHop == hop {
                    let scale = 1 / Float(hop)
                    for b in 0..<bands {
                        // Logarithm so loud and quiet passages both count.
                        let level = log(1 + 50 * (sums[b] * scale).squareRoot())
                        // Only increases in energy count as onsets.
                        bandFlux[b].append(max(0, level - previous[b]))
                        previous[b] = level
                        sums[b] = 0
                    }
                    inHop = 0
                }
            }
            position += n
        }

        // Every band is scaled to the same average strength, so a quiet hi-hat band
        // counts as much as a loud kick band; the weights then favour the low end.
        let count = bandFlux[0].count
        var flux = [Float](repeating: 0, count: count)
        for b in 0..<bands {
            let mean = bandFlux[b].reduce(0, +) / Float(max(1, count))
            guard mean > 1e-6 else { continue }
            let factor = bandWeights[b] / mean
            for i in 0..<count { flux[i] += bandFlux[b][i] * factor }
        }
        for i in 0..<min(4, flux.count) { flux[i] = 0 }   // the very first frames always look like a jump
        return (flux, rate)
    }

    /// Removes the slowly changing average (so loud sections don't dominate) and smooths lightly.
    private static func prepare(_ flux: [Float], rate: Double) -> [Float] {
        let n = flux.count
        let window = max(3, Int(rate))                    // about one second
        var cumulative = [Double](repeating: 0, count: n + 1)
        for i in 0..<n { cumulative[i + 1] = cumulative[i] + Double(flux[i]) }

        var detrended = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let a = max(0, i - window / 2)
            let b = min(n, i + window / 2 + 1)
            let mean = (cumulative[b] - cumulative[a]) / Double(b - a)
            detrended[i] = max(0, flux[i] - Float(mean))
        }

        var smooth = detrended
        if n > 2 {
            for i in 1..<(n - 1) {
                smooth[i] = (detrended[i - 1] + 2 * detrended[i] + detrended[i + 1]) / 4
            }
        }
        return smooth
    }

    // MARK: Steps 2 and 3: tempo from a beat grid

    /// How well a regular grid at `bpm` fits the onset curve: the best phase of
    /// (average onset strength on the beats) minus (strength half and quarter beats off the beats).
    /// Half-speed grids score badly because their "off" points land on real beats.
    private static func gridScore(_ p: UnsafeBufferPointer<Float>, rate: Double, bpm: Double) -> Float {
        let n = p.count
        let period = rate * 60 / bpm
        let phases = max(1, Int(period.rounded(.down)))
        let beats = Int(Double(n) / period) - 2
        guard beats > 8 else { return 0 }

        @inline(__always) func sample(_ position: Double) -> Float {
            let i = Int(position)
            let f = Float(position - Double(i))
            return p[i] * (1 - f) + p[i + 1] * f
        }

        var best: Float = -.greatestFiniteMagnitude
        for phase in 0..<phases {
            var on: Float = 0, half: Float = 0, quarter: Float = 0
            for k in 0..<beats {
                let position = Double(phase) + Double(k) * period
                on += sample(position)
                half += sample(position + period / 2)
                quarter += sample(position + period / 4) + sample(position + period * 0.75)
            }
            let count = Float(beats)
            let score = on / count - half / count - 0.125 * quarter / count
            if score > best { best = score }
        }
        return best
    }

    /// How regularly the onset curve repeats at each lag, 0...1, measured over the whole track.
    private static func autocorrelation(_ x: [Float], maxLag: Int) -> [Float] {
        let n = x.count
        let mean = x.reduce(0, +) / Float(max(1, n))
        let centred = x.map { $0 - mean }
        var ac = [Float](repeating: 0, count: maxLag + 1)
        centred.withUnsafeBufferPointer { p in
            for lag in 0...maxLag {
                let m = n - lag
                guard m > 0 else { break }
                var sum: Float = 0
                var i = 0
                while i < m {
                    sum += p[i] * p[i + lag]
                    i += 1
                }
                ac[lag] = sum / Float(m)
            }
        }
        let zero = ac[0]
        guard zero > 0 else { return ac }
        return ac.map { $0 / zero }
    }

    private static func tempo(_ x: [Float], rate: Double) -> Double? {
        let low = minBPM, high = maxBPM
        let step = 0.5
        let count = Int((high - low) / step) + 1
        let candidates = (0..<count).map { low + Double($0) * step }

        // Preference for typical tempos; used only to choose between candidates.
        let centre = (low...high).contains(120) ? 120.0 : (low * high).squareRoot()
        let prior: [Float] = candidates.map {
            let octaves = log2($0 / centre)
            return Float(exp(-0.5 * (octaves / 0.6) * (octaves / 0.6)))
        }

        // 1. Autocorrelation: where does the pattern repeat? A real tempo repeats every
        //    beat, 2 beats, 4 beats and 8 beats, so those are added up.
        let maxLag = Int((rate * 60 / low * 8).rounded(.up)) + 2
        guard x.count > maxLag * 2 else { return nil }
        let ac = autocorrelation(x, maxLag: maxLag)
        func value(_ lag: Double) -> Float {
            let i = Int(lag.rounded())
            guard i - 1 >= 0, i + 1 < ac.count else { return 0 }
            return max(ac[i - 1], ac[i], ac[i + 1])
        }
        let weights: [Float] = [1, 0.5, 0.25, 0.125]
        let multiples: [Double] = [1, 2, 4, 8]
        let repeatScore: [Float] = candidates.map { bpm in
            let lag = rate * 60 / bpm
            var total: Float = 0
            for k in 0..<4 { total += weights[k] * value(lag * multiples[k]) }
            return total
        }

        // 2. Beat grid: do beats land on onsets, and nothing in between?
        var gridScores = [Float](repeating: 0, count: count)
        x.withUnsafeBufferPointer { p in
            for k in 0..<count { gridScores[k] = max(0, gridScore(p, rate: rate, bpm: candidates[k])) }
        }

        // 3. The repeat pattern tells us the tempo up to half/double; the grid and the
        //    preference choose the octave. If nothing repeats clearly (loose or organic
        //    rhythm), the grid decides on its own.
        guard let strongest = repeatScore.indices.max(by: { repeatScore[$0] < repeatScore[$1] }) else { return nil }
        var chosen = -1
        var chosenScore: Float = -1
        if repeatScore[strongest] >= 0.4 {
            let base = candidates[strongest]
            for factor in [0.5, 1.0, 2.0] {
                let target = base * factor
                guard target >= low, target <= high else { continue }
                let k = min(count - 1, max(0, Int(((target - low) / step).rounded())))
                let score = gridScores[k] * prior[k]
                if score > chosenScore {
                    chosenScore = score
                    chosen = k
                }
            }
        }
        if chosen < 0 {
            for k in 0..<count {
                let score = gridScores[k] * prior[k]
                if score > chosenScore {
                    chosenScore = score
                    chosen = k
                }
            }
        }
        guard chosen >= 0, chosenScore > 0 else { return nil }
        let centreBPM = candidates[chosen]

        // 4. Fine tuning in 0.01 BPM steps on the whole track.
        var result: Double?
        x.withUnsafeBufferPointer { p in
            let span = 0.8
            let fineCount = Int(span * 2 / 0.01) + 1
            var scores = [Float](repeating: 0, count: fineCount)
            for k in 0..<fineCount {
                scores[k] = gridScore(p, rate: rate, bpm: centreBPM - span + Double(k) * 0.01)
            }
            var bestIndex = fineCount / 2
            var bestValue: Float = -.greatestFiniteMagnitude
            for k in 0..<fineCount {
                let lo = max(0, k - 3), hi = min(fineCount - 1, k + 3)
                var total: Float = 0
                for j in lo...hi { total += scores[j] }
                let value = total / Float(hi - lo + 1)
                if value > bestValue {
                    bestValue = value
                    bestIndex = k
                }
            }
            var fine = centreBPM - span + Double(bestIndex) * 0.01
            // Many tracks are exactly a whole BPM; snap when we are very close.
            if abs(fine - fine.rounded()) < 0.05 { fine = fine.rounded() }
            result = (fine * 100).rounded() / 100
        }
        return result
    }
}
