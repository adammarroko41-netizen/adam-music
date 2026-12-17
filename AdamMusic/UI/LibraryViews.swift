import SwiftUI
import UniformTypeIdentifiers

struct LibraryHomeView: View {
    private enum ImportMode { case folder, backup }

    @Environment(LibraryController.self) private var library
    @State private var showImporter = false
    @State private var importMode = ImportMode.folder

    var body: some View {
        Group {
            if library.needsFolder && library.index.tracks.isEmpty {
                ContentUnavailableView {
                    Label("Keine Musik", systemImage: "music.note.house")
                } description: {
                    Text("Wähle deinen SpotiFLAC-Ordner in der Dateien-App aus (Auf meinem iPhone → SpotiFLAC).")
                } actions: {
                    Button("SpotiFLAC-Ordner auswählen") { pick(.folder) }.buttonStyle(.borderedProminent)
                }
            } else {
                List {
                    if library.folderAccessLost {
                        Section {
                            Button { pick(.folder) } label: {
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
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("Bibliothek")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { pick(.folder) } label: { Label("SpotiFLAC-Ordner wählen", systemImage: "folder") }
                    Button { pick(.backup) } label: { Label("SpotiFLAC-Backup importieren", systemImage: "square.and.arrow.down") }
                    Button { Task { await library.rescan() } } label: { Label("Neu einlesen", systemImage: "arrow.clockwise") }
                } label: {
                    if library.isScanning { ProgressView() } else { Image(systemName: "ellipsis.circle") }
                }
                .accessibilityLabel("Mehr")
            }
        }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: importMode == .backup ? [.zip] : [.folder]) { result in
            guard case .success(let url) = result else { return }
            let mode = importMode
            Task {
                switch mode {
                case .folder: await library.setFolder(url)
                case .backup: await library.importBackup(from: url)
                }
            }
        }
    }

    private func pick(_ mode: ImportMode) {
        importMode = mode
        showImporter = true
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
                        VStack(alignment: .leading, spacing: 4) {
                            ArtworkView(albumKey: album.id, cornerRadius: 8)
                            Text(album.title).font(.subheadline).foregroundStyle(.primary).lineLimit(1)
                            Text(album.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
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

    var body: some View {
        List {
            VStack(spacing: 8) {
                ArtworkView(albumKey: album.id, cornerRadius: 10)
                    .frame(width: 240, height: 240)
                    .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
                Text(album.title).font(.title2.bold()).multilineTextAlignment(.center)
                Text(album.artist).font(.title3).foregroundStyle(.tint)
                PlayShuffleButtons(ids: album.tracks.map(\.id), contextName: album.title).padding(.top, 8)
            }
            .frame(maxWidth: .infinity)
            .listRowSeparator(.hidden)
            ForEach(Array(album.tracks.enumerated()), id: \.element.id) { i, track in
                Button { player.play(ids: album.tracks.map(\.id), startAt: i, contextName: album.title) } label: {
                    HStack(spacing: 16) {
                        Text(track.trackNumber.map { "\($0)" } ?? "–").foregroundStyle(.secondary).frame(width: 24)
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
            NavigationLink(artist.name) {
                SongList(tracks: artist.tracks, contextName: artist.name).navigationTitle(artist.name)
            }
        }
        .listStyle(.plain)
        .navigationTitle("Künstler")
    }
}

struct FavoritesView: View {
    @Environment(LibraryController.self) private var library

    var body: some View {
        SongList(tracks: library.favorites, contextName: "Favoriten")
            .overlay {
                if library.favorites.isEmpty {
                    ContentUnavailableView("Noch keine Favoriten", systemImage: "heart",
                                           description: Text("Tippe im Player auf das Herz."))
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
                        NavigationLink(artist.name) {
                            SongList(tracks: artist.tracks, contextName: artist.name).navigationTitle(artist.name)
                        }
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
