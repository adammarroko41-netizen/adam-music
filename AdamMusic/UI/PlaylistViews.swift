import PhotosUI
import SwiftUI

struct PlaylistsView: View {
    @Environment(LibraryController.self) private var library
    @State private var showNew = false
    @State private var newName = ""

    var body: some View {
        List(library.playlists) { playlist in
            NavigationLink { PlaylistDetailView(playlistID: playlist.id) } label: {
                HStack(spacing: 12) {
                    PlaylistCoverView(playlist: playlist).frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(playlist.name).lineLimit(1)
                        HStack(spacing: 4) {
                            Image(systemName: Self.icon(for: playlist.source)).font(.caption)
                            Text("\(playlist.items.count) Songs")
                        }
                        .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Playlists")
        .toolbar {
            Button { newName = ""; showNew = true } label: { Image(systemName: "plus") }
                .accessibilityLabel("Neue Playlist")
        }
        .alert("Neue Playlist", isPresented: $showNew) {
            TextField("Name", text: $newName)
            Button("Abbrechen", role: .cancel) {}
            Button("Erstellen") {
                if !newName.trimmingCharacters(in: .whitespaces).isEmpty { library.createPlaylist(name: newName) }
            }
        }
        .overlay {
            if library.playlists.isEmpty {
                ContentUnavailableView("Keine Playlists", systemImage: "music.note.list",
                                       description: Text("Importiere dein SpotiFLAC-Backup oder erstelle eine eigene Playlist."))
            }
        }
    }

    static func icon(for source: ResolvedPlaylist.Source) -> String {
        switch source {
        case .own: "music.note.list"
        case .backup: "arrow.down.doc"
        case .folder: "folder"
        case .file: "doc.plaintext"
        }
    }
}

struct PlaylistDetailView: View {
    let playlistID: String
    @Environment(LibraryController.self) private var library
    @Environment(PlayerController.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var renaming = false
    @State private var newName = ""
    @State private var pickPhoto = false
    @State private var photo: PhotosPickerItem?

    private var playlist: ResolvedPlaylist? { library.playlists.first { $0.id == playlistID } }

    var body: some View {
        if let playlist {
            content(playlist)
        } else {
            ContentUnavailableView("Playlist nicht gefunden", systemImage: "music.note.list")
        }
    }

    private func ownID(_ playlist: ResolvedPlaylist) -> UUID? {
        if case .own(let id) = playlist.source { return id }
        return nil
    }

    @ViewBuilder
    private func content(_ playlist: ResolvedPlaylist) -> some View {
        List {
            Button { pickPhoto = true } label: {
                PlaylistCoverView(playlist: playlist, cornerRadius: 10)
                    .frame(width: 230, height: 230)
                    .shadow(color: .black.opacity(0.25), radius: 10, y: 5)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .listRowSeparator(.hidden)
            .accessibilityLabel("Playlist-Bild ändern")
            .accessibilityIdentifier("playlist.cover")
            PlayShuffleButtons(ids: playlist.playableIDs, contextName: playlist.name, source: .playlist(playlist.id))
                .listRowSeparator(.hidden)
            ForEach(Array(playlist.items.enumerated()), id: \.offset) { i, item in
                row(playlist, item, i)
            }
            .onMove(perform: ownID(playlist).map { id -> (IndexSet, Int) -> Void in
                { source, destination in
                    if let from = source.first { library.moveItem(from: from, to: destination, in: id) }
                }
            })
        }
        .listStyle(.plain)
        .navigationTitle(playlist.name)
        .toolbar {
            // Rows carry a context menu, which takes the long press; reordering needs edit mode.
            if ownID(playlist) != nil { EditButton() }
            Menu {
                Button { pickPhoto = true } label: {
                    Label(library.hasCustomCover(playlist.key) ? "Anderes Bild wählen" : "Bild auswählen", systemImage: "photo")
                }
                if library.hasCustomCover(playlist.key) {
                    Button { library.removeCover(for: playlist.key) } label: {
                        Label("Bild entfernen (Album-Cover zeigen)", systemImage: "square.grid.2x2")
                    }
                }
                Divider()
                switch playlist.source {
                case .own(let id):
                    Button { newName = playlist.name; renaming = true } label: { Label("Umbenennen", systemImage: "pencil") }
                    Button(role: .destructive) { library.deletePlaylist(id); dismiss() } label: {
                        Label("Löschen", systemImage: "trash")
                    }
                case .folder, .file:
                    Button { library.hideFolder(playlist.name); dismiss() } label: {
                        Label("Ordner ausblenden", systemImage: "eye.slash")
                    }
                case .backup:
                    Text("Aus dem SpotiFLAC-Backup. Eigene Songs kommen über „Zu Playlist hinzufügen“ dazu und bleiben beim nächsten Import erhalten.")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("Playlist-Optionen")
        }
        .photosPicker(isPresented: $pickPhoto, selection: $photo, matching: .images)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    library.setCover(data, for: playlist.key)
                } else {
                    library.message = "Das Bild konnte nicht geladen werden."
                }
                photo = nil
            }
        }
        .alert("Umbenennen", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Abbrechen", role: .cancel) {}
            Button("Sichern") { if let id = ownID(playlist) { library.renamePlaylist(id, to: newName) } }
        }
    }

    /// Own playlists: every song. Imported ones: only the songs added in the app.
    @ViewBuilder
    private func removeButton(_ playlist: ResolvedPlaylist, _ item: PlaylistItem, _ i: Int) -> some View {
        if let own = ownID(playlist) {
            Button(role: .destructive) { library.removeItem(at: i, from: own) } label: {
                Label("Entfernen", systemImage: "trash")
            }
        } else if let added = item.addedIndex {
            Button(role: .destructive) { library.removeAddition(at: added, from: playlist.key) } label: {
                Label("Entfernen", systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private func row(_ playlist: ResolvedPlaylist, _ item: PlaylistItem, _ i: Int) -> some View {
        if let id = item.songID, let track = library.track(for: id) {
            let start = playlist.items[..<i].filter { !$0.isMissing }.count
            Button { player.play(ids: playlist.playableIDs, startAt: start, contextName: playlist.name, source: .playlist(playlist.id)) } label: {
                SongRow(track: track)
            }
            .buttonStyle(.plain)
            .songActions(track)
            .swipeActions(edge: .trailing) { removeButton(playlist, item, i) }
        } else {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.circle").frame(width: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).lineLimit(1)
                    Text(item.artist).font(.subheadline).lineLimit(1)
                }
            }
            .foregroundStyle(.secondary)
            .frame(minHeight: 56)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(item.title), fehlt")
            .swipeActions(edge: .trailing) { removeButton(playlist, item, i) }
        }
    }
}

/// The playlist's picture: an own photo, else four album covers of its songs (2 × 2), else one, else a note.
struct PlaylistCoverView: View {
    let playlist: ResolvedPlaylist
    var cornerRadius: CGFloat = 6
    @Environment(LibraryController.self) private var library

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { picture }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var picture: some View {
        let _ = library.coverRevision
        if library.hasCustomCover(playlist.key),
           let image = PlaylistCoverStore.image(for: playlist.key, in: library.coverDirectory) {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            let albums = library.coverAlbums(for: playlist)
            if albums.count >= 4 {
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        ArtworkView(albumKey: albums[0], cornerRadius: 0)
                        ArtworkView(albumKey: albums[1], cornerRadius: 0)
                    }
                    GridRow {
                        ArtworkView(albumKey: albums[2], cornerRadius: 0)
                        ArtworkView(albumKey: albums[3], cornerRadius: 0)
                    }
                }
            } else {
                ArtworkView(albumKey: albums.first, cornerRadius: 0)
            }
        }
    }
}
