import SwiftUI

@main
struct AdamMusicApp: App {
    @State private var library: LibraryController
    @State private var player: PlayerController

    init() {
        let library = ProcessInfo.processInfo.arguments.contains("-uitest-library")
            ? LibraryController.uiTestInstance()
            : LibraryController(store: .appDefault(),
                                localRoot: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0])
        _library = State(initialValue: library)
        _player = State(initialValue: PlayerController(library: library))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(player)
        }
    }
}
