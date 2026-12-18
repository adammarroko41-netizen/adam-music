import SwiftUI

/// The „•••“ button: opens the song menu as a sheet over the whole screen.
struct SongMenuButton: View {
    let track: Track
    var circled = false
    @Environment(Router.self) private var router

    var body: some View {
        Button { router.menuTrack = track } label: {
            Image(systemName: "ellipsis")
                .font(circled ? .body.weight(.bold) : .body)
                .frame(width: circled ? 32 : 44, height: circled ? 32 : 44)
                .background(circled ? Color.white.opacity(0.15) : .clear, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(circled ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
        .accessibilityLabel("Mehr zu \(track.title)")
        .accessibilityIdentifier(circled ? "moreButton" : "more.\(track.title)")
    }
}

struct SongMenuSheet: View {
    let track: Track
    @Environment(PlayerController.self) private var player
    @Environment(LibraryController.self) private var library
    @Environment(Router.self) private var router

    var body: some View {
        NavigationStack {
            List {
                header
                NavigationLink { PlaylistPicker(track: track) { router.menuTrack = nil } } label: {
                    item("Zu Playlist hinzufügen", "plus.circle")
                }
                .accessibilityIdentifier("menu.addToPlaylist")
                action("Zur Warteschlange hinzufügen", "text.line.last.and.arrowtriangle.forward", id: "menu.enqueue") {
                    player.enqueue(track.id)
                }
                action("Zur Warteschlange", "list.bullet", id: "menu.showQueue", navigates: true) { router.openQueue() }
                let favorite = library.isFavorite(track.id)
                action(favorite ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen",
                       favorite ? "star.slash" : "star", id: "menu.favorite") {
                    library.toggleFavorite(track.id)
                }
                action("Zum Album", "square.stack", id: "menu.album", navigates: true) { router.open(.album(track.albumKey)) }
                action("Zum Künstler", "music.mic", id: "menu.artist", navigates: true) {
                    router.open(.artist(Normalizer.norm(track.primaryArtist)))
                }
                NavigationLink { SleepTimerPicker { router.menuTrack = nil } } label: {
                    item("Sleeptimer", "timer", detail: player.sleepTimer.isActive ? "aktiv" : nil)
                }
                .accessibilityIdentifier("menu.sleepTimer")
                .accessibilityValue(player.sleepTimer.isActive ? "aktiv" : "aus")
            }
            .listStyle(.plain)
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        HStack(spacing: 14) {
            ArtworkView(albumKey: track.albumKey, cornerRadius: 6).frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title).font(.headline).lineLimit(1)
                Text("\(track.artist) • \(track.album)").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 6)
        .listRowSeparator(.visible, edges: .bottom)
    }

    private func item(_ title: String, _ icon: String, detail: String? = nil) -> some View {
        HStack(spacing: 18) {
            Image(systemName: icon).font(.title3).frame(width: 28)
            Text(title).font(.body.weight(.semibold))
            if let detail {
                Spacer()
                Text(detail).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
    }

    /// `navigates`: wait for the sheet to close, a second presentation at the same moment would be dropped.
    private func action(_ title: String, _ icon: String, id: String, navigates: Bool = false,
                        _ run: @escaping () -> Void) -> some View {
        Button {
            router.menuTrack = nil
            if navigates {
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    run()
                }
            } else {
                run()
            }
        } label: {
            item(title, icon).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowSeparator(.hidden)
        .accessibilityIdentifier(id)
    }
}

private struct PlaylistPicker: View {
    let track: Track
    let close: () -> Void
    @Environment(LibraryController.self) private var library
    @Environment(PlayerController.self) private var player
    @State private var askName = false
    @State private var name = ""

    var body: some View {
        List {
            Button { askName = true } label: {
                Label("Neue Playlist", systemImage: "plus").font(.body.weight(.semibold))
            }
            ForEach(library.userData.ownPlaylists) { playlist in
                Button(playlist.name) { add(to: playlist.id, name: playlist.name) }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Zu Playlist hinzufügen")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Neue Playlist", isPresented: $askName) {
            TextField("Name", text: $name)
            Button("Abbrechen", role: .cancel) {}
            Button("Erstellen") {
                let title = name.trimmingCharacters(in: .whitespaces).isEmpty ? "Neue Playlist" : name
                add(to: library.createPlaylist(name: title), name: title)
            }
        }
    }

    private func add(to id: UUID, name: String) {
        library.add(track.id, to: id)
        player.toast = "Zu „\(name)“ hinzugefügt"
        close()
    }
}

private struct SleepTimerPicker: View {
    let close: () -> Void
    @Environment(PlayerController.self) private var player

    var body: some View {
        List {
            ForEach(SleepTimer.allowedMinutes, id: \.self) { minutes in
                Button("\(minutes) Minuten") {
                    player.startSleepTimer(minutes: minutes)
                    close()
                }
            }
            if player.sleepTimer.isActive {
                Button("Timer aus", role: .destructive) {
                    player.cancelSleepTimer()
                    close()
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Sleeptimer")
        .navigationBarTitleDisplayMode(.inline)
    }
}
