import SwiftUI

struct ArtworkView: View {
    let albumKey: String?
    var cornerRadius: CGFloat = 6

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let albumKey, let image = ArtworkCache.image(for: albumKey) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    ZStack {
                        LinearGradient(colors: [Color(.systemGray4), Color(.systemGray5)], startPoint: .top, endPoint: .bottom)
                        Image(systemName: "music.note").font(.title2).foregroundStyle(.secondary)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct SongRow: View {
    let track: Track
    @Environment(LibraryController.self) private var library

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(albumKey: track.albumKey).frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title).font(.body).lineLimit(1)
                Text(track.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if library.isFavorite(track.id) {
                Image(systemName: "star.fill").font(.caption).foregroundStyle(.tint).accessibilityLabel("Favorit")
            }
            if library.unplayable.contains(track.id) {
                Image(systemName: "exclamationmark.circle").foregroundStyle(.secondary).accessibilityLabel("Nicht abspielbar")
            }
        }
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }
}

/// Swipe right = „Als Nächstes“ (full swipe allowed), „•••“ = song menu, long press = context menu. Used on every song row.
struct SongActions: ViewModifier {
    let track: Track
    @Environment(PlayerController.self) private var player
    @Environment(LibraryController.self) private var library

    func body(content: Content) -> some View {
        HStack(spacing: 0) {
            content
            SongMenuButton(track: track)
        }
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                Button { player.enqueue(track.id) } label: {
                    Label("Als Nächstes", systemImage: "text.line.first.and.arrowtriangle.forward")
                }
                .tint(.accentColor)
            }
            .contextMenu {
                Button { player.enqueue(track.id) } label: {
                    Label("Als Nächstes", systemImage: "text.line.first.and.arrowtriangle.forward")
                }
                Menu {
                    ForEach(library.userData.ownPlaylists) { playlist in
                        Button(playlist.name) { library.add(track.id, to: playlist.id) }
                    }
                    Button { library.add(track.id, to: library.createPlaylist(name: "Neue Playlist")) } label: {
                        Label("Neue Playlist", systemImage: "plus")
                    }
                } label: {
                    Label("Zur Playlist hinzufügen", systemImage: "text.badge.plus")
                }
                Button { library.toggleFavorite(track.id) } label: {
                    library.isFavorite(track.id)
                        ? Label("Aus Favoriten entfernen", systemImage: "star.slash")
                        : Label("Zu Favoriten", systemImage: "star")
                }
            }
    }
}

extension View {
    func songActions(_ track: Track) -> some View { modifier(SongActions(track: track)) }
}

/// Tap = play, „Auswählen“ = pick several songs and add them to a playlist in one go.
struct SongList: View {
    let tracks: [Track]
    let contextName: String
    @Environment(PlayerController.self) private var player
    @State private var selecting = false
    @State private var selection = Set<SongID>()
    @State private var showPicker = false

    var body: some View {
        List(selection: $selection) {
            ForEach(Array(tracks.enumerated()), id: \.element.id) { i, track in
                if selecting {
                    SongRow(track: track).tag(track.id).accessibilityIdentifier("select.\(track.title)")
                } else {
                    Button { player.play(ids: tracks.map(\.id), startAt: i, contextName: contextName) } label: {
                        SongRow(track: track)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("song.\(track.title)")
                    .accessibilityValue(player.queue.upNext.firstIndex(of: track.id)
                        .map { "In der Warteschlange: Platz \($0 + 1)" } ?? "")
                    .songActions(track)
                }
            }
        }
        .listStyle(.plain)
        .environment(\.editMode, .constant(selecting ? .active : .inactive))
        .toolbar {
            if !tracks.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(selecting ? "Fertig" : "Auswählen") { setSelecting(!selecting) }
                        .accessibilityIdentifier("selectButton")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if selecting {
                Button { showPicker = true } label: {
                    Label(selection.isEmpty ? "Songs auswählen" : "\(selection.count) zur Playlist hinzufügen",
                          systemImage: "text.badge.plus")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(selection.isEmpty)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .accessibilityIdentifier("addSelectionToPlaylist")
            }
        }
        .sheet(isPresented: $showPicker) {
            NavigationStack {
                // Keep the list order, not the order of tapping.
                PlaylistPicker(songs: tracks.map(\.id).filter(selection.contains)) {
                    showPicker = false
                    setSelecting(false)
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func setSelecting(_ on: Bool) {
        selection.removeAll()
        withAnimation { selecting = on }
    }
}

struct PlayShuffleButtons: View {
    let ids: [SongID]
    let contextName: String
    var source: RecentItem?
    @Environment(PlayerController.self) private var player

    var body: some View {
        HStack(spacing: 12) {
            Button { start(shuffled: false) } label: {
                Label("Wiedergeben", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            Button { start(shuffled: true) } label: {
                Label("Zufällig", systemImage: "shuffle").frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(ids.isEmpty)
    }

    private func start(shuffled: Bool) {
        guard !ids.isEmpty else { return }
        player.setShuffle(shuffled)
        player.play(ids: ids, startAt: shuffled ? Int.random(in: ids.indices) : 0, contextName: contextName, source: source)
    }
}
