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
                    newestSection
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

    /// New downloads at a glance.
    @ViewBuilder
    private var newestSection: some View {
        if !library.index.newestAlbums.isEmpty {
            Section {
                AlbumRow(albums: library.index.newestAlbums, idPrefix: "newest", size: 110) { router.libraryPath.append(.album($0.id)) }
                    .listRowSeparator(.hidden)
            } header: {
                Text("Zuletzt hinzugefügt").font(.title2.bold()).foregroundStyle(Color.primary).textCase(nil)
            }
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
                Text("Zuletzt gespielt").font(.title2.bold()).foregroundStyle(Color.primary).textCase(nil)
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
        case .artist, .song: return nil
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
    @Environment(LibraryController.self) private var library
    @State private var openArtist: Artist?

    /// nil for collections by „Various Artists“ and the like.
    private var artist: Artist? {
        let id = Normalizer.norm(Normalizer.primaryArtist(album.artist))
        return library.index.artists.first { $0.id == id }
    }

    /// „2024 · 12 Songs · 43 Min.“
    private var facts: String {
        let minutes = Int((album.tracks.reduce(0) { $0 + $1.duration } / 60).rounded())
        let length = minutes >= 60 ? "\(minutes / 60) Std. \(minutes % 60) Min." : "\(max(minutes, 1)) Min."
        return [album.tracks.compactMap(\.year).max().map(String.init),
                album.tracks.count == 1 ? "1 Song" : "\(album.tracks.count) Songs", length]
            .compactMap { $0 }.joined(separator: " · ")
    }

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
                if let artist {
                    Button(album.artist) { openArtist = artist }
                        .buttonStyle(.borderless).font(.title3).tint(.accentColor)
                        .accessibilityIdentifier("albumArtist")
                } else {
                    Text(album.artist).font(.title3).foregroundStyle(.secondary)
                }
                Text(facts).font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("albumFacts")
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
        .navigationDestination(item: $openArtist) { ArtistDetailView(artist: $0) }
    }
}

struct ArtistsView: View {
    @Environment(LibraryController.self) private var library

    var body: some View {
        let artists = library.index.artists
        let letters = firstOfEachLetter(artists)
        ScrollViewReader { proxy in
            List(artists) { artist in
                NavigationLink { ArtistDetailView(artist: artist) } label: { ArtistRow(artist: artist) }
            }
            .listStyle(.plain)
            .overlay(alignment: .trailing) {
                if artists.count >= 30, letters.count > 1 {
                    LetterBar(letters: letters.map(\.letter)) { proxy.scrollTo(letters[$0].id, anchor: .top) }
                }
            }
        }
        .navigationTitle("Künstler")
    }
}

extension ArtistsView {
    /// First artist of every letter.
    private func firstOfEachLetter(_ artists: [Artist]) -> [(letter: String, id: String)] {
        var seen = Set<String>()
        return artists.compactMap { artist in
            let letter = LibraryIndex.letter(artist.id)
            return seen.insert(letter).inserted ? (letter, artist.id) : nil
        }
    }
}

/// Round picture (first album with a cover) and name.
struct ArtistRow: View {
    let artist: Artist

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(albumKey: (artist.tracks.first { ArtworkCache.hasArtwork(for: $0.albumKey) })?.albumKey, cornerRadius: 24)
                .frame(width: 48, height: 48)
            Text(artist.name).lineLimit(1)
        }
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
    @Environment(Router.self) private var router
    @State private var query = ""

    var body: some View {
        let q = Normalizer.norm(query)
        let songs = library.index.search(query)
        let albums = q.isEmpty ? [] : library.index.albums.filter { Normalizer.matches(Normalizer.norm($0.title + " " + $0.artist), q) }
        let artists = q.isEmpty ? [] : library.index.artists.filter { Normalizer.matches($0.id, q) }
        let playlists = q.isEmpty ? [] : library.playlists.filter { Normalizer.matches(Normalizer.norm($0.name), q) }
        let recents = q.isEmpty ? library.userData.recentSearches.filter(exists) : []
        List {
            if !recents.isEmpty {
                Section {
                    ForEach(recents, id: \.self) { item in
                        recentRow(item)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) { library.removeSearch(item) } label: { Label("Entfernen", systemImage: "trash") }
                            }
                    }
                } header: {
                    HStack {
                        title("Zuletzt gesucht")
                        Spacer()
                        Button("Löschen") { library.clearSearches() }
                            .font(.body).accessibilityIdentifier("clearSearches")
                    }
                    .textCase(nil)
                }
            }
            if !artists.isEmpty { Section { ForEach(artists) { artistRow($0) } } header: { title("Künstler") } }
            if !albums.isEmpty { Section { ForEach(albums) { albumRow($0) } } header: { title("Alben") } }
            if !playlists.isEmpty { Section { ForEach(playlists) { playlistRow($0) } } header: { title("Playlists") } }
            if !songs.isEmpty {
                Section {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { i, track in
                        songRow(track) { player.play(ids: songs.map(\.id), startAt: i, contextName: "Suche") }
                    }
                } header: { title("Songs") }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Suche")
        .searchable(text: $query, prompt: "Songs, Alben, Künstler")
        .scrollDismissesKeyboard(.immediately)
        .overlay {
            if !q.isEmpty && songs.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty {
                ContentUnavailableView.search(text: query)
            } else if q.isEmpty && recents.isEmpty {
                ContentUnavailableView("Noch nichts gesucht", systemImage: "magnifyingglass",
                                       description: Text("Was du in der Suche antippst, steht danach hier."))
            }
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.title3.bold()).foregroundStyle(Color.primary).textCase(nil)
    }

    // MARK: Rows, the same for results and „Zuletzt gesucht“. Every tap is remembered.

    private func open(_ item: RecentItem, _ route: LibraryRoute) {
        remember(item)
        router.searchPath.append(route)
    }

    /// Also puts the keyboard away, it would cover the mini player.
    private func remember(_ item: RecentItem) {
        library.noteSearched(item)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func artistRow(_ artist: Artist) -> some View {
        Button { open(.artist(artist.id), .artist(artist.id)) } label: { row { ArtistRow(artist: artist) } }
            .buttonStyle(.plain)
            .accessibilityIdentifier("search.artist.\(artist.name)")
    }

    private func albumRow(_ album: Album) -> some View {
        Button { open(.album(album.id), .album(album.id)) } label: {
            row { pictureRow(album.title, "Album · \(album.artist)") { ArtworkView(albumKey: album.id) } }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("search.album.\(album.title)")
    }

    private func playlistRow(_ playlist: ResolvedPlaylist) -> some View {
        Button { open(.playlist(playlist.id), .playlist(playlist.id)) } label: {
            row { pictureRow(playlist.name, "Playlist") { PlaylistCoverView(playlist: playlist) } }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("search.playlist.\(playlist.name)")
    }

    private func songRow(_ track: Track, play: @escaping () -> Void) -> some View {
        Button {
            remember(.song(track.id))
            play()
        } label: { SongRow(track: track) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("search.song.\(track.title)")
            .songActions(track)
    }

    private func row(@ViewBuilder _ content: () -> some View) -> some View {
        HStack {
            content()
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }

    private func pictureRow(_ title: String, _ subtitle: String, @ViewBuilder picture: () -> some View) -> some View {
        HStack(spacing: 12) {
            picture().frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineLimit(1)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    // MARK: „Zuletzt gesucht“

    /// Songs or playlists may be gone since.
    private func exists(_ item: RecentItem) -> Bool {
        switch item {
        case .song(let id): library.track(for: id) != nil
        case .album(let id): library.index.albums.contains { $0.id == id }
        case .artist(let id): library.index.artists.contains { $0.id == id }
        case .playlist(let id): library.playlists.contains { $0.id == id }
        }
    }

    @ViewBuilder
    private func recentRow(_ item: RecentItem) -> some View {
        switch item {
        case .song(let id):
            if let track = library.track(for: id) {
                songRow(track) { player.play(ids: [id], startAt: 0, contextName: "Suche") }
            }
        case .album(let id):
            if let album = library.index.albums.first(where: { $0.id == id }) { albumRow(album) }
        case .artist(let id):
            if let artist = library.index.artists.first(where: { $0.id == id }) { artistRow(artist) }
        case .playlist(let id):
            if let playlist = library.playlists.first(where: { $0.id == id }) { playlistRow(playlist) }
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
