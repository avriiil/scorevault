import Foundation
import SFBAudioEngine

nonisolated struct FileTags: Sendable {
    var title = ""
    var artist = ""
    var genre = ""
    var comment = ""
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
            comment: m.comment ?? ""
        )
    }

    /// Writes genre and comment into the file. Empty values clear the field.
    /// The write is coordinated so iCloud Drive picks up the change.
    static func write(genre: String?, comment: String?, to url: URL) throws {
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
