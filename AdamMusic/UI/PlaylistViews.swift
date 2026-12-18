import SwiftUI

struct PlaylistsView: View {
    @Environment(LibraryController.self) private var library
    @State private var showNew = false
    @State private var newName = ""

    var body: some View {
        List(library.playlists) { playlist in
            NavigationLink { PlaylistDetailView(playlistID: playlist.id) } label: {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(playlist.name)
                        Text("\(playlist.items.count) Songs").font(.subheadline).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: icon(for: playlist.source))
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

    private func icon(for source: ResolvedPlaylist.Source) -> String {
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
                    Text("Aus dem SpotiFLAC-Backup. Änderungen bitte in SpotiFLAC machen und neu importieren.")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("Playlist-Optionen")
        }
        .alert("Umbenennen", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Abbrechen", role: .cancel) {}
            Button("Sichern") { if let id = ownID(playlist) { library.renamePlaylist(id, to: newName) } }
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
            .swipeActions(edge: .trailing) {
                if let own = ownID(playlist) {
                    Button(role: .destructive) { library.removeItem(at: i, from: own) } label: {
                        Label("Entfernen", systemImage: "trash")
                    }
                }
            }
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
            .swipeActions(edge: .trailing) {
                if let own = ownID(playlist) {
                    Button(role: .destructive) { library.removeItem(at: i, from: own) } label: {
                        Label("Entfernen", systemImage: "trash")
                    }
                }
            }
        }
    }
}
