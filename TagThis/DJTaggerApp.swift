import SwiftUI

@main
struct DJTaggerApp: App {
    @StateObject private var config: TagConfig
    @StateObject private var library: Library
    @StateObject private var player: Player
    @StateObject private var editor: EditorModel

    init() {
        let config = TagConfig()
        let library = Library()
        _config = StateObject(wrappedValue: config)
        _library = StateObject(wrappedValue: library)
        _player = StateObject(wrappedValue: Player())
        _editor = StateObject(wrappedValue: EditorModel(library: library, config: config))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(config)
                .environmentObject(library)
                .environmentObject(player)
                .environmentObject(editor)
        }
    }
}
