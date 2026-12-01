import AVFoundation
import Foundation

/// Remembers the result of analysing a track (its waveform and detected BPM) on this
/// device, so it doesn't have to be calculated again. The cache lives in the app's own
/// storage, not in your music folder, and can be rebuilt at any time.
///
/// A track is recognised by its file name plus the length of its audio, not by its
/// modification date, so editing genre/comment tags does not throw the cache away.
nonisolated enum AnalysisCache {
    struct Entry: Sendable {
        var points: [WavePoint] = []
        var bpm: Double? = nil
        /// true once BPM detection has run for this track (even if it found no steady tempo)
        var bpmAnalysed = false
    }

    private static let magic = Data("TTA1".utf8)
    private static let headerSize = 4 + 4 + 1 + 8

    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("ScoreVault", isDirectory: true)
            .appendingPathComponent("Analysis", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Needs the file to be on this device (it opens it to read the audio length).
    static func key(for url: URL) -> String? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let text = "\(url.lastPathComponent)|\(file.length)|\(Int(file.processingFormat.sampleRate))"
        // FNV-1a: a stable hash (Swift's own hashValue changes on every launch).
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return String(hash, radix: 16)
    }

    static func load(key: String) -> Entry? {
        guard let data = try? Data(contentsOf: fileURL(key)) else { return nil }
        return decode(data)
    }

    static func store(_ entry: Entry, key: String) {
        try? encode(entry).write(to: fileURL(key), options: .atomic)
    }

    /// Saves a waveform and keeps any BPM result already stored for the track.
    static func storeWaveform(_ points: [WavePoint], key: String) {
        var entry = load(key: key) ?? Entry()
        entry.points = points
        store(entry, key: key)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Number of cached tracks and the space they use.
    static func usage() -> (count: Int, bytes: Int) {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        var bytes = 0
        for f in files { bytes += (try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
        return (files.count, bytes)
    }

    private static func fileURL(_ key: String) -> URL {
        directory.appendingPathComponent(key + ".tta")
    }

    // MARK: Binary format: magic, count, bpm state, bpm, then 4 bytes per slice

    private static func encode(_ entry: Entry) -> Data {
        var data = magic
        var count = UInt32(entry.points.count).littleEndian
        withUnsafeBytes(of: &count) { data.append(contentsOf: $0) }
        data.append(entry.bpmAnalysed ? (entry.bpm == nil ? 1 : 2) : 0)
        var bits = (entry.bpm ?? 0).bitPattern.littleEndian
        withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
        func q(_ v: Float) -> UInt8 { UInt8(max(0, min(255, (v * 255).rounded()))) }
        for p in entry.points {
            data.append(contentsOf: [q(p.amplitude), q(p.red), q(p.green), q(p.blue)])
        }
        return data
    }

    private static func decode(_ data: Data) -> Entry? {
        guard data.count >= headerSize, data.prefix(4) == magic else { return nil }
        let count = Int(data.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self)) })
        guard data.count == headerSize + count * 4 else { return nil }
        let state = data[8]
        let bits = data.withUnsafeBytes { UInt64(littleEndian: $0.loadUnaligned(fromByteOffset: 9, as: UInt64.self)) }
        var entry = Entry()
        entry.bpmAnalysed = state != 0
        entry.bpm = state == 2 ? Double(bitPattern: bits) : nil
        entry.points.reserveCapacity(count)
        var i = headerSize
        for _ in 0..<count {
            entry.points.append(WavePoint(amplitude: Float(data[i]) / 255, red: Float(data[i + 1]) / 255,
                                          green: Float(data[i + 2]) / 255, blue: Float(data[i + 3]) / 255))
            i += 4
        }
        return entry
    }
}
