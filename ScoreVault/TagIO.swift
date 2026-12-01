import Foundation
import SFBAudioEngine

nonisolated struct FileTags: Sendable {
    var title = ""
    var artist = ""
    var genre = ""
    var comment = ""
    var bpm: Double? = nil
    var composer = ""
    var lyrics = ""          // used for "Notes to Self"
    var year = ""            // four digits, from the release date / year tag
}

nonisolated enum YearFormat {
    /// The first four digits of a date such as "2018" or "2018-05-04", or "" if there are none.
    static func year(from text: String?) -> String {
        guard let text else { return "" }
        let digits = text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(4)
        return digits.count == 4 && digits.allSatisfy(\.isNumber) ? String(digits) : ""
    }
}

/// Whether a save should touch the BPM tag. It is only written when you edit it,
/// so a BPM stored with decimals in the file is never rounded by an unrelated save.
nonisolated enum BPMUpdate: Sendable {
    case unchanged
    case set(Double?)
}

/// Whether a save should touch a text field that isn't always written (like Composer).
nonisolated enum FieldUpdate: Sendable {
    case unchanged
    case set(String)
}

nonisolated struct TagError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Reads and writes the tags inside the audio file itself (ID3 for MP3, AIFF
/// and WAV; MP4 atoms for M4A) using SFBAudioEngine, which wraps TagLib.
nonisolated enum TagIO {
    static let supportedExtensions: Set<String> = ["mp3", "aif", "aiff", "aifc", "wav", "m4a"]

    static func read(_ url: URL) throws -> FileTags {
        let file = try AudioFile(readingPropertiesAndMetadataFrom: url)
        let m = file.metadata
        return FileTags(
            title: m.title ?? "",
            artist: m.artist ?? "",
            genre: m.genre ?? "",
            comment: m.comment ?? "",
            bpm: m.__bpm?.doubleValue,
            composer: m.composer ?? "",
            lyrics: m.lyrics ?? "",
            year: YearFormat.year(from: m.releaseDate)
        )
    }

    /// Writes genre and comment (and BPM, if asked) into the file. Empty values clear the field.
    /// The write is coordinated so iCloud Drive picks up the change.
    static func write(genre: String?, comment: String?, bpm: BPMUpdate = .unchanged,
                      composer: FieldUpdate = .unchanged,
                      title: FieldUpdate = .unchanged, artist: FieldUpdate = .unchanged,
                      lyrics: FieldUpdate = .unchanged,
                      year: FieldUpdate = .unchanged, to url: URL) throws {
        var coordinationError: NSError?
        var failure: Error?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: url, options: .forMerging, error: &coordinationError) { writeURL in
            do {
                let file = try AudioFile(readingPropertiesAndMetadataFrom: writeURL)
                let g = genre?.trimmingCharacters(in: .whitespacesAndNewlines)
                let c = comment?.trimmingCharacters(in: .whitespacesAndNewlines)
                file.metadata.genre = (g?.isEmpty ?? true) ? nil : g
                file.metadata.comment = (c?.isEmpty ?? true) ? nil : c
                if case .set(let text) = composer {
                    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    file.metadata.composer = t.isEmpty ? nil : t
                }
                if case .set(let text) = lyrics {
                    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    file.metadata.lyrics = t.isEmpty ? nil : t
                }
                if case .set(let text) = year {
                    let y = YearFormat.year(from: text)
                    file.metadata.releaseDate = y.isEmpty ? nil : y
                }
                if case .set(let text) = title {
                    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    file.metadata.title = t.isEmpty ? nil : t
                }
                if case .set(let text) = artist {
                    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    file.metadata.artist = t.isEmpty ? nil : t
                }
                if case .set(let value) = bpm { file.metadata.__bpm = value.map { NSNumber(value: $0) } }
                try file.writeMetadata()
            } catch {
                failure = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let failure { throw failure }
    }
}

extension TagIO {
    /// Writes only the BPM tag (decimals allowed in ID3; M4A stores whole numbers).
    static func writeBPM(_ value: Double, to url: URL) throws {
        var coordinationError: NSError?
        var failure: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forMerging, error: &coordinationError) { writeURL in
            do {
                let file = try AudioFile(readingPropertiesAndMetadataFrom: writeURL)
                file.metadata.__bpm = NSNumber(value: value)
                try file.writeMetadata()
            } catch {
                failure = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let failure { throw failure }
    }
}

/// Makes sure an iCloud Drive file is downloaded to this device (no-op for
/// normal local files). Waits up to about two minutes.
nonisolated func ensureDownloaded(_ url: URL) async throws {
    let keys: Set<URLResourceKey> = [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]

    func isReady() -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        guard let v = try? url.resourceValues(forKeys: keys), v.isUbiquitousItem == true else { return true }
        return v.ubiquitousItemDownloadingStatus == .current
    }

    if isReady() { return }
    try FileManager.default.startDownloadingUbiquitousItem(at: url)
    for _ in 0..<240 {
        try await Task.sleep(nanoseconds: 500_000_000)
        if isReady() { return }
    }
    throw TagError(message: "Timed out waiting for iCloud to download \(url.lastPathComponent).")
}

/// The app used to be called DJTagger, and its shared files had that prefix. When the
/// ScoreVault-named file doesn't exist yet, the old one is read instead; the next save
/// writes the new name. The old file is left in place.
nonisolated func sharedReadURL(_ url: URL) -> URL {
    let name = url.lastPathComponent
    guard name.hasPrefix("ScoreVault ") else { return url }
    let fm = FileManager.default
    let folder = url.deletingLastPathComponent()
    func exists(_ n: String) -> Bool {
        fm.fileExists(atPath: folder.appendingPathComponent(n).path)
            || fm.fileExists(atPath: folder.appendingPathComponent("." + n + ".icloud").path)
    }
    if exists(name) { return url }
    let legacy = "DJTagger " + name.dropFirst("ScoreVault ".count)
    return exists(legacy) ? folder.appendingPathComponent(legacy) : url
}

/// Reads a small shared file (playlists, settings) from the music folder, downloading it
/// from iCloud first if needed. Returns nil if the file doesn't exist.
nonisolated func readSharedFile(_ requested: URL) async -> Data? {
    let url = sharedReadURL(requested)
    let fm = FileManager.default
    let placeholder = url.deletingLastPathComponent()
        .appendingPathComponent("." + url.lastPathComponent + ".icloud")
    if fm.fileExists(atPath: placeholder.path) || fm.fileExists(atPath: url.path) {
        try? await ensureDownloaded(url)
    }
    return await Task.detached(priority: .userInitiated) { () -> Data? in
        var result: Data?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readURL in
            result = try? Data(contentsOf: readURL)
        }
        return result
    }.value
}

/// Writes a small shared file into the music folder so iCloud Drive syncs it.
nonisolated func writeSharedFile(_ data: Data, to url: URL) {
    var coordinationError: NSError?
    NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { writeURL in
        try? data.write(to: writeURL, options: .atomic)
    }
}
