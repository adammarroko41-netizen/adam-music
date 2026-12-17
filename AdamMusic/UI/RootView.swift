import SwiftUI

struct RootView: View {
    @Environment(LibraryController.self) private var library
    @Environment(PlayerController.self) private var player
    @Environment(\.scenePhase) private var scenePhase
    @State private var showPlayer = false

    var body: some View {
        TabView {
            tab { LibraryHomeView() }
                .tabItem { Label("Bibliothek", systemImage: "music.note.house.fill") }
            tab { FavoritesView() }
                .tabItem { Label("Favoriten", systemImage: "heart.fill") }
            tab { SearchView() }
                .tabItem { Label("Suche", systemImage: "magnifyingglass") }
        }
        .overlay(alignment: .top) { toast }
        .animation(.spring, value: player.toast)
        .sensoryFeedback(.success, trigger: player.enqueueCount)
        .fullScreenCover(isPresented: $showPlayer) {
            PlayerView().environment(library).environment(player)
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

    private func tab<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        NavigationStack { content() }
            .safeAreaInset(edge: .bottom) {
                if player.queue.current != nil {
                    MiniPlayer { showPlayer = true }
                        .padding(.horizontal, 8)
                        .padding(.bottom, 4)
                }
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
