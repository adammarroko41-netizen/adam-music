import SwiftUI

@main
struct AdamMusicApp: App {
    @State private var library: LibraryController
    @State private var player: PlayerController
    @State private var router = Router()

    init() {
        let uiTest = ProcessInfo.processInfo.arguments.contains("-uitest-library")
        let library = uiTest
            ? LibraryController.uiTestInstance()
            : LibraryController(store: .appDefault(),
                                localRoot: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0])
        _library = State(initialValue: library)
        // UI tests get throw-away settings so ∞/crossfade never leak into the next run.
        let defaults = uiTest ? UserDefaults(suiteName: "uitest-\(UUID().uuidString)") ?? .standard : .standard
        _player = State(initialValue: PlayerController(library: library, defaults: defaults))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(player)
                .environment(router)
        }
    }
}
