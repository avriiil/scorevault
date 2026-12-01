import SwiftUI

@main
struct ScoreVaultApp: App {
    @StateObject private var config: TagConfig
    @StateObject private var library: Library
    @StateObject private var player: Player
    @StateObject private var editor: EditorModel
    @StateObject private var playlistStore: PlaylistStore
    @StateObject private var analyzer: Analyzer
    @StateObject private var smartStore: SmartPlaylistStore
    @StateObject private var rekordboxExporter: RekordboxExporter
    @StateObject private var themeStore = ThemeStore()

    init() {
        let config = TagConfig()
        let playlistStore = PlaylistStore()
        let smartStore = SmartPlaylistStore()
        let rekordboxExporter = RekordboxExporter()
        let library = Library(playlistStore: playlistStore, smartStore: smartStore, config: config,
                              rekordboxExporter: rekordboxExporter)
        _smartStore = StateObject(wrappedValue: smartStore)
        _rekordboxExporter = StateObject(wrappedValue: rekordboxExporter)
        _playlistStore = StateObject(wrappedValue: playlistStore)
        _config = StateObject(wrappedValue: config)
        _library = StateObject(wrappedValue: library)
        _player = StateObject(wrappedValue: Player())
        let editor = EditorModel(library: library, config: config)
        _editor = StateObject(wrappedValue: editor)
        _analyzer = StateObject(wrappedValue: Analyzer(library: library, editor: editor))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(config)
                .environmentObject(library)
                .environmentObject(player)
                .environmentObject(editor)
                .environmentObject(playlistStore)
                .environmentObject(analyzer)
                .environmentObject(smartStore)
                .environmentObject(rekordboxExporter)
                .environmentObject(themeStore)
                .environment(\.theme, themeStore.theme)
                .preferredColorScheme(themeStore.theme.scheme)
                .tint(themeStore.theme.tint)
        }
    }
}
