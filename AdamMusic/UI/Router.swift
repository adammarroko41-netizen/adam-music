import SwiftUI
import Observation

enum AppTab: Hashable { case library, favorites, search, settings }
enum LibraryRoute: Hashable { case album(String), artist(String), playlist(String) }

/// App-wide navigation, so the „•••“ menu can jump to an album, an artist or the queue from anywhere.
@MainActor
@Observable
final class Router {
    var tab = AppTab.library
    var libraryPath: [LibraryRoute] = []
    var showPlayer = false
    var playerPanel = PlayerPanel.artwork
    /// Song whose „•••“ menu is open.
    var menuTrack: Track?
    /// Other sheets over the whole app (the player cannot show any itself).
    var sheet: RootSheet?
    var searchPath: [LibraryRoute] = []

    enum RootSheet: Identifiable, Hashable {
        case addToPlaylist(SongID), sleepTimer
        var id: Self { self }
    }

    enum PlayerPanel { case artwork, queue, lyrics }

    func open(_ route: LibraryRoute) {
        showPlayer = false
        tab = .library
        libraryPath.append(route)
    }

    func openQueue() {
        playerPanel = .queue
        showPlayer = true
    }
}

extension View {
    /// Presents the „•••“ sheet (only the root does, see RootView).
    func songMenuSheet(active: Bool) -> some View { modifier(SongMenuPresenter(active: active)) }

    /// Destinations the router can push onto the library stack.
    func libraryRoutes() -> some View { modifier(LibraryRoutes()) }
}

private struct SongMenuPresenter: ViewModifier {
    let active: Bool
    @Environment(Router.self) private var router
    @Environment(LibraryController.self) private var library
    @Environment(PlayerController.self) private var player

    func body(content: Content) -> some View {
        content.sheet(item: Binding(get: { active ? router.menuTrack : nil }, set: { router.menuTrack = $0 })) { track in
            SongMenuSheet(track: track).environment(router).environment(library).environment(player)
        }
    }
}

private struct LibraryRoutes: ViewModifier {
    @Environment(LibraryController.self) private var library

    func body(content: Content) -> some View {
        content.navigationDestination(for: LibraryRoute.self) { route in
            switch route {
            case .album(let key):
                if let album = library.index.albums.first(where: { $0.id == key }) {
                    AlbumDetailView(album: album)
                } else {
                    ContentUnavailableView("Album nicht gefunden", systemImage: "square.stack")
                }
            case .playlist(let id):
                PlaylistDetailView(playlistID: id)
            case .artist(let id):
                if let artist = library.index.artists.first(where: { $0.id == id }) {
                    ArtistDetailView(artist: artist)
                } else {
                    ContentUnavailableView("Künstler nicht gefunden", systemImage: "music.mic")
                }
            }
        }
    }
}
