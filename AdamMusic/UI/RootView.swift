import LNPopupUI
import SwiftUI

struct RootView: View {
    @Environment(LibraryController.self) private var library
    @Environment(PlayerController.self) private var player
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            NavigationStack(path: $router.libraryPath) { LibraryHomeView().libraryRoutes() }
                .tabItem { Label("Bibliothek", systemImage: "music.note.house.fill") }
                .tag(AppTab.library)
            NavigationStack { FavoritesView() }
                .tabItem { Label("Favoriten", systemImage: "star.fill") }
                .tag(AppTab.favorites)
            NavigationStack(path: $router.searchPath) { SearchView().libraryRoutes() }
                .tabItem { Label("Suche", systemImage: "magnifyingglass") }
                .tag(AppTab.search)
            NavigationStack { SettingsView() }
                .tabItem { Label("Einstellungen", systemImage: "gearshape.fill") }
                .tag(AppTab.settings)
        }
        // Apple-Music-style floating mini player; tap or swipe up opens the player, swipe down closes it.
        .popup(isBarPresented: Binding(get: { player.queue.current != nil }, set: { _ in }),
               isPopupOpen: $router.showPlayer, onClose: { router.playerPanel = .artwork }) {
            PlayerView()
                .environment(library).environment(player).environment(router)
        }
        .popupBarStyle(.floating)
        .popupCloseButtonStyle(.grabber)
        .popupInteractionStyle(.drag)
        .overlay(alignment: .top) { if !router.showPlayer { ToastView() } }
        .animation(.spring, value: player.toast)
        .sensoryFeedback(.success, trigger: player.enqueueCount)
        // Always from here: a sheet inside the LNPopupUI player never shows, one from the root covers the player too.
        .songMenuSheet(active: true)
        .sheet(item: $router.sheet) { sheet in
            NavigationStack {
                switch sheet {
                case .addToPlaylist(let song): PlaylistPicker(songs: [song]) { router.sheet = nil }
                case .sleepTimer: SleepTimerPicker { router.sheet = nil }
                }
            }
            .environment(library).environment(player)
            .presentationDetents([.medium, .large])
        }
        .alert("Hinweis", isPresented: Binding(get: { library.message != nil }, set: { if !$0 { library.message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(library.message ?? "")
        }
        .task { await library.rescan() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await library.rescan() } } else { player.savePlayback() }
        }
        // iOS stops the conversion when the screen locks, so keep it on until all songs are ready.
        .onChange(of: library.isConverting, initial: true) { _, converting in
            UIApplication.shared.isIdleTimerDisabled = converting
        }
    }
}

/// Short confirmation at the top („Zur Warteschlange hinzugefügt – Platz 2“). Root and player each show it
/// while they are in front, so it is visible with the player open too.
struct ToastView: View {
    @Environment(PlayerController.self) private var player

    var body: some View {
        if let text = player.toast {
            Text(text)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.thinMaterial, in: Capsule())
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .accessibilityIdentifier("toast")
                .task(id: text) {
                    try? await Task.sleep(for: .seconds(1.6))
                    if player.toast == text { player.toast = nil }
                }
        }
    }
}
