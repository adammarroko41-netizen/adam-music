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
                .miniPlayerInset(player: player, router: router)
                .tabItem { Label("Bibliothek", systemImage: "music.note.house.fill") }
                .tag(AppTab.library)
            NavigationStack { FavoritesView() }
                .miniPlayerInset(player: player, router: router)
                .tabItem { Label("Favoriten", systemImage: "star.fill") }
                .tag(AppTab.favorites)
            NavigationStack { SearchView() }
                .miniPlayerInset(player: player, router: router)
                .tabItem { Label("Suche", systemImage: "magnifyingglass") }
                .tag(AppTab.search)
        }
        .overlay(alignment: .top) { toast }
        .animation(.spring, value: player.toast)
        .sensoryFeedback(.success, trigger: player.enqueueCount)
        .songMenuSheet(active: !router.showPlayer)
        .fullScreenCover(isPresented: $router.showPlayer, onDismiss: { router.playerPanel = .artwork }) {
            PlayerView().environment(library).environment(player).environment(router)
        }
        .alert("Hinweis", isPresented: Binding(get: { library.message != nil }, set: { if !$0 { library.message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(library.message ?? "")
        }
        .task { await library.rescan() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await library.rescan() } }
        }
    }

    @ViewBuilder
    private var toast: some View {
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

private extension View {
    func miniPlayerInset(player: PlayerController, router: Router) -> some View {
        safeAreaInset(edge: .bottom) {
            if player.queue.current != nil {
                MiniPlayer { router.showPlayer = true }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)
            }
        }
    }
}
