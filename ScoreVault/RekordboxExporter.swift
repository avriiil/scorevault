import Combine
import Foundation

/// Watches the library, playlists and smart playlists, and a few seconds after
/// anything changes, rewrites "ScoreVault Rekordbox.xml" in the music folder so
/// Rekordbox can read it (Preferences > Advanced > Database > Imported Library).
@MainActor
final class RekordboxExporter: ObservableObject {
    static let fileName = "ScoreVault Rekordbox.xml"

    @Published var errorMessage: String?

    private var fileURL: URL?
    private var cancellables = Set<AnyCancellable>()

    func attach(root: URL, library: Library, playlistStore: PlaylistStore,
               smartStore: SmartPlaylistStore, config: TagConfig) {
        fileURL = root.appendingPathComponent(Self.fileName)
        cancellables.removeAll()

        Publishers.Merge3(
            library.$tracks.map { _ in () },
            playlistStore.$playlists.map { _ in () },
            smartStore.$playlists.map { _ in () }
        )
        .debounce(for: .seconds(3), scheduler: DispatchQueue.main)
        .sink { [weak self] _ in
            self?.export(library: library, playlistStore: playlistStore, smartStore: smartStore, config: config)
        }
        .store(in: &cancellables)
    }

    private func export(library: Library, playlistStore: PlaylistStore,
                        smartStore: SmartPlaylistStore, config: TagConfig) {
        guard let fileURL else { return }
        let tracks = library.tracks

        let manualPlaylists: [(String, [Track])] = playlistStore.playlists.map { playlist in
            var byPath: [String: Track] = [:]
            for t in tracks {
                if let rel = playlistStore.relativePath(of: t.url) { byPath[rel] = t }
            }
            return (playlist.name, playlist.trackPaths.compactMap { byPath[$0] })
        }
        let smartPlaylists: [(String, [Track])] = smartStore.playlists.map { smart in
            (smart.name, tracks.filter { smart.matches($0, config: config) })
        }

        Task.detached(priority: .utility) { [weak self] in
            let xml = RekordboxXML.build(tracks: tracks, manualPlaylists: manualPlaylists,
                                         smartPlaylists: smartPlaylists)
            guard let data = xml.data(using: .utf8) else { return }
            var coordinationError: NSError?
            NSFileCoordinator().coordinate(writingItemAt: fileURL, options: .forReplacing, error: &coordinationError) { writeURL in
                try? data.write(to: writeURL, options: .atomic)
            }
            if let coordinationError {
                let message = "Couldn't update the Rekordbox export: \(coordinationError.localizedDescription)"
                await self?.report(message)
            }
        }
    }

    private func report(_ message: String) {
        errorMessage = message
    }
}

/// Builds the Rekordbox "DJ_PLAYLISTS" XML text. Pure and nonisolated so the string
/// building can happen off the main actor; everything it needs is passed in as plain
/// values already resolved from the library, playlists and smart playlists.
nonisolated enum RekordboxXML {
    static func build(tracks: [Track], manualPlaylists: [(String, [Track])],
                      smartPlaylists: [(String, [Track])]) -> String {
        // Only tracks whose tags we've actually read, and that exist locally, have
        // anything useful to show in Rekordbox yet.
        let usable = tracks.filter { $0.tagsLoaded && $0.isLocal }
            .sorted { $0.url.path.localizedStandardCompare($1.url.path) == .orderedAscending }

        var trackID: [URL: Int] = [:]
        for (i, t) in usable.enumerated() { trackID[t.url] = i + 1 }

        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n\n"
        xml += "<DJ_PLAYLISTS Version=\"1.0.0\">\n"
        xml += "  <PRODUCT Name=\"ScoreVault\" Version=\"1.0\" Company=\"ScoreVault\"/>\n"
        xml += "  <COLLECTION Entries=\"\(usable.count)\">\n"
        for t in usable {
            xml += "    " + trackElement(t, id: trackID[t.url] ?? 0) + "\n"
        }
        xml += "  </COLLECTION>\n"
        xml += "  <PLAYLISTS>\n"
        xml += "    <NODE Type=\"0\" Name=\"ROOT\" Count=\"2\">\n"
        xml += folderNode(name: "ScoreVault Playlists", playlists: manualPlaylists, trackID: trackID, indent: "      ")
        xml += folderNode(name: "ScoreVault Smart Playlists", playlists: smartPlaylists, trackID: trackID, indent: "      ")
        xml += "    </NODE>\n"
        xml += "  </PLAYLISTS>\n"
        xml += "</DJ_PLAYLISTS>\n"
        return xml
    }

    private static func folderNode(name: String, playlists: [(String, [Track])],
                                   trackID: [URL: Int], indent: String) -> String {
        var s = "\(indent)<NODE Type=\"0\" Name=\"\(escape(name))\" Count=\"\(playlists.count)\">\n"
        for (playlistName, playlistTracks) in playlists {
            let keys = playlistTracks.compactMap { trackID[$0.url] }
            s += "\(indent)  <NODE Type=\"1\" Name=\"\(escape(playlistName))\" KeyType=\"0\" Entries=\"\(keys.count)\">\n"
            for key in keys {
                s += "\(indent)    <TRACK Key=\"\(key)\"/>\n"
            }
            s += "\(indent)  </NODE>\n"
        }
        s += "\(indent)</NODE>\n"
        return s
    }

    private static func trackElement(_ t: Track, id: Int) -> String {
        var attrs: [(String, String)] = []
        func add(_ name: String, _ value: String) { attrs.append((name, value)) }

        add("TrackID", String(id))
        add("Name", escape(t.displayTitle))
        add("Artist", escape(t.artist))
        add("Genre", escape(t.genre))
        add("Comments", escape(t.comment))
        add("Kind", kind(for: t.url))
        add("Size", "0")
        add("TotalTime", "0")
        if !t.year.isEmpty { add("Year", t.year) }
        if let bpm = t.bpm { add("AverageBpm", String(format: "%.2f", bpm)) }
        add("Location", location(for: t.url))

        let body = attrs.map { "\($0.0)=\"\($0.1)\"" }.joined(separator: " ")
        return "<TRACK \(body)/>"
    }

    private static func kind(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "mp3": return "MP3 File"
        case "wav": return "WAV File"
        case "aif", "aiff", "aifc": return "AIFF File"
        case "m4a": return "M4A File"
        default: return "File"
        }
    }

    /// Rekordbox expects "file://localhost/..." with the path percent-encoded;
    /// reusing Foundation's own encoding avoids hand-rolled escaping bugs.
    private static func location(for url: URL) -> String {
        let encoded = url.absoluteString  // "file:///Users/..." already percent-encoded
        guard encoded.hasPrefix("file://") else { return escape(encoded) }
        return escape("file://localhost" + encoded.dropFirst("file://".count))
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
