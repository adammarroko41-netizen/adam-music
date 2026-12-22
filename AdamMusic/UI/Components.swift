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
    @Environment(PlayerController.self) private var player

    var body: some View {
        let isCurrent = player.queue.current == track.id
        HStack(spacing: 12) {
            ArtworkView(albumKey: track.albumKey).frame(width: 48, height: 48)
                .overlay {
                    if isCurrent {
                        ZStack {
                            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.black.opacity(0.45))
                            Image(systemName: "waveform").font(.title3.bold()).foregroundStyle(.white)
                        }
                        .accessibilityLabel("Läuft gerade")
                    }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title).font(.body).lineLimit(1)
                    .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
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

/// Swipe right = into the queue (full swipe allowed), „•••“ = song menu, long press = context menu. Used on every song row.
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
                    Label("Einreihen", systemImage: "text.line.last.and.arrowtriangle.forward")
                }
                .tint(.accentColor)
            }
            .contextMenu {
                Button { player.playNext(track.id) } label: {
                    Label("Direkt danach spielen", systemImage: "text.line.first.and.arrowtriangle.forward")
                }
                Button { player.enqueue(track.id) } label: {
                    Label("Zur Warteschlange hinzufügen", systemImage: "text.line.last.and.arrowtriangle.forward")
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

struct LetterEntry: Identifiable, Equatable {
    let letter: String
    /// First song under this letter.
    let song: SongID
    var id: String { letter }
}

enum SongSort: String, CaseIterable {
    /// The order the list came in, e.g. favourites newest first.
    case own = "Zuletzt markiert"
    case title = "Titel", artist = "Künstler", added = "Zuletzt hinzugefügt"

    func sorted(_ tracks: [Track], by keys: [SongID: LibraryIndex.SortKey]) -> [Track] {
        switch self {
        case .own: tracks
        case .title: tracks.map { ($0, keys[$0.id]?.title ?? .max) }.sorted { $0.1 < $1.1 }.map(\.0)
        case .artist: tracks.map { ($0, keys[$0.id]?.artist ?? .max) }.sorted { $0.1 < $1.1 }.map(\.0)
        case .added: tracks.sorted { $0.created > $1.created }
        }
    }

    /// First song of every letter; empty where letters make no sense.
    func letters(_ sorted: [Track], by keys: [SongID: LibraryIndex.SortKey]) -> [LetterEntry] {
        guard self == .title || self == .artist else { return [] }
        var seen = Set<String>()
        return sorted.compactMap { track in
            guard let key = keys[track.id] else { return nil }
            let letter = self == .title ? key.titleLetter : key.artistLetter
            return seen.insert(letter).inserted ? LetterEntry(letter: letter, song: track.id) : nil
        }
    }
}

/// A–Z at the right edge: tap or drag to jump.
private struct LetterBar: View {
    let letters: [LetterEntry]
    let jump: (SongID) -> Void
    @State private var current: String?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(letters) { Text($0.letter).font(.system(size: 11, weight: .semibold)).frame(width: 16, height: 14) }
        }
        .foregroundStyle(.tint)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { value in
                let entry = letters[min(max(Int(value.location.y / 14), 0), letters.count - 1)]
                guard entry.letter != current else { return }
                current = entry.letter
                jump(entry.song)
            }
            .onEnded { _ in current = nil })
        .sensoryFeedback(trigger: current) { _, new in new == nil ? nil : .selection }
        .accessibilityHidden(true)
    }
}

/// Tap = play, „Auswählen“ = pick several songs and add them to a playlist in one go.
struct SongList: View {
    let tracks: [Track]
    let contextName: String
    /// The given order means something (favourites) and is the default.
    var hasOwnOrder = false
    /// Shown above the songs (artist page).
    var albums: [Album] = []
    @Environment(LibraryController.self) private var library
    @State private var chosenSort: SongSort?
    @State private var openAlbum: Album?
    @Environment(PlayerController.self) private var player
    @State private var selecting = false
    @State private var selection = Set<SongID>()
    @State private var showPicker = false

    var body: some View {
        let sort = chosenSort ?? (hasOwnOrder ? .own : .title)
        let keys = library.index.sortKeys
        let tracks = sort.sorted(self.tracks, by: keys)
        let letters = tracks.count >= 30 && !selecting ? sort.letters(tracks, by: keys) : []
        ScrollViewReader { proxy in
            list(tracks, sort: sort)
                .overlay(alignment: .trailing) {
                    if letters.count > 1 { LetterBar(letters: letters) { proxy.scrollTo($0, anchor: .top) } }
                }
        }
        .navigationDestination(item: $openAlbum) { AlbumDetailView(album: $0) }
    }

    /// Buttons, not NavigationLinks: all links in one List row would open at once.
    private var albumRow: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(albums) { album in
                    Button { openAlbum = album } label: {
                        Tile(title: album.title, subtitle: album.artist) { ArtworkView(albumKey: album.id, cornerRadius: 8) }
                            .frame(width: 140)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("artistAlbum.\(album.title)")
                }
            }
        }
        .scrollIndicators(.hidden)
        .frame(height: 190)
    }

    private func list(_ tracks: [Track], sort: SongSort) -> some View {
        List(selection: $selection) {
            if !selecting && !tracks.isEmpty {
                if !albums.isEmpty { albumRow.listRowSeparator(.hidden) }
                PlayShuffleButtons(ids: tracks.map(\.id), contextName: contextName).listRowSeparator(.hidden)
            }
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
                    Menu {
                        Picker("Sortieren", selection: Binding(get: { sort }, set: { chosenSort = $0 })) {
                            ForEach(SongSort.allCases.filter { hasOwnOrder || $0 != .own }, id: \.self) { Text($0.rawValue) }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sortieren")
                    .accessibilityIdentifier("sortButton")
                }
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
