import SwiftUI
import UniformTypeIdentifiers

struct LibraryHomeView: View {
    @Environment(LibraryController.self) private var library
    @Environment(Router.self) private var router
    @State private var showImporter = false
    private let columns = [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)]

    var body: some View {
        Group {
            if library.needsFolder && library.index.tracks.isEmpty {
                ContentUnavailableView {
                    Label("Keine Musik", systemImage: "music.note.house")
                } description: {
                    Text("Wähle deinen SpotiFLAC-Ordner in der Dateien-App aus (Auf meinem iPhone → SpotiFLAC). Weitere Ordner und einzelne Dateien fügst du in den Einstellungen hinzu.")
                } actions: {
                    Button("SpotiFLAC-Ordner auswählen") { showImporter = true }.buttonStyle(.borderedProminent)
                }
            } else {
                List {
                    if library.folderAccessLost {
                        Section {
                            Button { showImporter = true } label: {
                                Label("Kein Zugriff auf den SpotiFLAC-Ordner – Ordner neu auswählen",
                                      systemImage: "exclamationmark.triangle.fill")
                            }
                        }
                    }
                    Section {
                        NavigationLink { PlaylistsView() } label: { Label("Playlists", systemImage: "music.note.list") }
                        NavigationLink { ArtistsView() } label: { Label("Künstler", systemImage: "music.mic") }
                        NavigationLink { AlbumsView() } label: { Label("Alben", systemImage: "square.stack") }
                        NavigationLink {
                            SongList(tracks: library.index.tracks, contextName: "Songs").navigationTitle("Songs")
                        } label: { Label("Songs", systemImage: "music.note") }
                    }
                    .font(.title3)
                    recentSection
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("Bibliothek")
        .toolbar {
            if library.isScanning || library.isConverting {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 6) {
                        if let progress = library.progress {
                            Text(progress).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        }
                        ProgressView()
                    }
                }
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.folder]) { result in
            guard case .success(let url) = result else { return }
            Task { await library.setFolder(url) }
        }
    }

    /// Like Apple Music: covers of what was played last (albums and playlists), newest first.
    @ViewBuilder
    private var recentSection: some View {
        let items = library.userData.recentlyPlayed.compactMap(resolve)
        if !items.isEmpty {
            Section {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                    ForEach(items, id: \.id) { item in
                        // A Button, not a NavigationLink: the grid is one List row, and SwiftUI fires
                        // every NavigationLink in a row on a tap – that pushed all recents at once.
                        Button { router.libraryPath.append(item.route) } label: {
                            Tile(title: item.title, subtitle: item.subtitle) { item.cover }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("recent.\(item.title)")
                    }
                }
                .padding(.vertical, 8)
                .listRowSeparator(.hidden)
            } header: {
                Text("Zuletzt gespielt").font(.title2.bold()).foregroundStyle(.primary).textCase(nil)
            }
        }
    }

    private struct Recent {
        let id: String
        let title: String
        let subtitle: String
        let route: LibraryRoute
        let cover: AnyView
    }

    private func resolve(_ item: RecentItem) -> Recent? {
        switch item {
        case .album(let key):
            guard let album = library.index.albums.first(where: { $0.id == key }) else { return nil }
            return Recent(id: "a:" + key, title: album.title, subtitle: album.artist, route: .album(key),
                          cover: AnyView(ArtworkView(albumKey: album.id, cornerRadius: 8)))
        case .playlist(let id):
            guard let playlist = library.playlists.first(where: { $0.id == id }) else { return nil }
            return Recent(id: "p:" + id, title: playlist.name, subtitle: "Playlist", route: .playlist(id),
                          cover: AnyView(PlaylistCoverView(playlist: playlist, cornerRadius: 8)))
        }
    }
}

struct AlbumsView: View {
    @Environment(LibraryController.self) private var library
    private let columns = [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 20) {
                ForEach(library.index.albums) { album in
                    NavigationLink { AlbumDetailView(album: album) } label: {
                        Tile(title: album.title, subtitle: album.artist) { ArtworkView(albumKey: album.id, cornerRadius: 8) }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .navigationTitle("Alben")
    }
}

struct AlbumDetailView: View {
    let album: Album
    @Environment(PlayerController.self) private var player

    @ViewBuilder
    private func number(_ track: Track) -> some View {
        if player.queue.current == track.id {
            Image(systemName: "waveform").foregroundStyle(.tint).accessibilityLabel("Läuft gerade")
        } else {
            Text(track.trackNumber.map { "\($0)" } ?? "–").foregroundStyle(.secondary)
        }
    }

    var body: some View {
        List {
            VStack(spacing: 8) {
                ArtworkView(albumKey: album.id, cornerRadius: 10)
                    .frame(width: 240, height: 240)
                    .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
                Text(album.title).font(.title2.bold()).multilineTextAlignment(.center)
                Text(album.artist).font(.title3).foregroundStyle(.tint)
                PlayShuffleButtons(ids: album.tracks.map(\.id), contextName: album.title, source: .album(album.id)).padding(.top, 8)
            }
            .frame(maxWidth: .infinity)
            .listRowSeparator(.hidden)
            ForEach(Array(album.tracks.enumerated()), id: \.element.id) { i, track in
                Button { player.play(ids: album.tracks.map(\.id), startAt: i, contextName: album.title, source: .album(album.id)) } label: {
                    HStack(spacing: 16) {
                        number(track).frame(width: 24)
                        Text(track.title).lineLimit(1)
                        Spacer()
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .songActions(track)
            }
        }
        .listStyle(.plain)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ArtistsView: View {
    @Environment(LibraryController.self) private var library

    var body: some View {
        List(library.index.artists) { artist in
            NavigationLink(artist.name) { ArtistDetailView(artist: artist) }
        }
        .listStyle(.plain)
        .navigationTitle("Künstler")
    }
}

/// Albums on top, all songs below.
struct ArtistDetailView: View {
    let artist: Artist
    @Environment(LibraryController.self) private var library

    var body: some View {
        let keys = Set(artist.tracks.map(\.albumKey))
        SongList(tracks: artist.tracks, contextName: artist.name, albums: library.index.albums.filter { keys.contains($0.id) })
            .navigationTitle(artist.name)
    }
}

struct FavoritesView: View {
    @Environment(LibraryController.self) private var library

    var body: some View {
        SongList(tracks: library.favorites, contextName: "Favoriten", hasOwnOrder: true)
            .overlay {
                if library.favorites.isEmpty {
                    ContentUnavailableView("Noch keine Favoriten", systemImage: "star",
                                           description: Text("Tippe im Player auf den Stern."))
                }
            }
            .navigationTitle("Favoriten")
    }
}

struct SearchView: View {
    @Environment(LibraryController.self) private var library
    @Environment(PlayerController.self) private var player
    @State private var query = ""

    var body: some View {
        let q = Normalizer.norm(query)
        let songs = library.index.search(query)
        let albums = q.isEmpty ? [] : library.index.albums.filter { Normalizer.norm($0.title + " " + $0.artist).contains(q) }
        let artists = q.isEmpty ? [] : library.index.artists.filter { $0.id.contains(q) }
        let playlists = q.isEmpty ? [] : library.playlists.filter { Normalizer.norm($0.name).contains(q) }
        List {
            if !artists.isEmpty {
                Section("Künstler") {
                    ForEach(artists) { artist in
                        NavigationLink(artist.name) { ArtistDetailView(artist: artist) }
                    }
                }
            }
            if !albums.isEmpty {
                Section("Alben") {
                    ForEach(albums) { album in
                        NavigationLink { AlbumDetailView(album: album) } label: {
                            Label { Text(album.title) } icon: { ArtworkView(albumKey: album.id).frame(width: 32, height: 32) }
                        }
                    }
                }
            }
            if !playlists.isEmpty {
                Section("Playlists") {
                    ForEach(playlists) { playlist in
                        NavigationLink(playlist.name) { PlaylistDetailView(playlistID: playlist.id) }
                    }
                }
            }
            if !songs.isEmpty {
                Section("Songs") {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { i, track in
                        Button { player.play(ids: songs.map(\.id), startAt: i, contextName: "Suche") } label: {
                            SongRow(track: track)
                        }
                        .buttonStyle(.plain)
                        .songActions(track)
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Suche")
        .searchable(text: $query, prompt: "Songs, Alben, Künstler")
        .overlay {
            if !q.isEmpty && songs.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
    }
}

/// Big cover with title and subtitle below, as under „Zuletzt gespielt“, in Alben and Playlists.
struct Tile<Cover: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let cover: () -> Cover

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            cover()
            Text(title).font(.subheadline).foregroundStyle(.primary).lineLimit(1)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}
