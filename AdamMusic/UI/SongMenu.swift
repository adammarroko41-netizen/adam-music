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

/// Only as tall as its entries: the sheet measures its content and stops there, nothing empty below.
struct SongMenuSheet: View {
    let track: Track
    @Environment(PlayerController.self) private var player
    @Environment(LibraryController.self) private var library
    @Environment(Router.self) private var router
    @State private var height: CGFloat = 420

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    Divider().padding(.bottom, 4)
                    NavigationLink { PlaylistPicker(songs: [track.id]) { router.menuTrack = nil } } label: {
                        item("Zu Playlist hinzufügen", "plus.circle", chevron: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("menu.addToPlaylist")
                    action("Direkt danach spielen", "text.line.first.and.arrowtriangle.forward", id: "menu.playNext") {
                        player.playNext(track.id)
                    }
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
                        item("Sleeptimer", "timer", detail: player.sleepTimer.isActive ? "aktiv" : nil, chevron: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("menu.sleepTimer")
                    .accessibilityValue(player.sleepTimer.isActive ? "aktiv" : "aus")
                }
                .padding(.horizontal, 20)
                .padding(.top, 22)
                .padding(.bottom, 8)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .toolbar(.hidden, for: .navigationBar)
        }
        // + room for the home indicator, which the sheet keeps free at the bottom.
        .presentationDetents([.height(height + 34)])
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
        .padding(.bottom, 12)
    }

    private func item(_ title: String, _ icon: String, detail: String? = nil, chevron: Bool = false) -> some View {
        HStack(spacing: 18) {
            Image(systemName: icon).font(.title3).frame(width: 28)
            Text(title).font(.body.weight(.semibold))
            Spacer(minLength: 0)
            if let detail { Text(detail).foregroundStyle(.secondary) }
            if chevron { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) }
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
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
        .accessibilityIdentifier(id)
    }
}

/// Adds one or several songs to a playlist: a new one, an own one or one from SpotiFLAC.
struct PlaylistPicker: View {
    let songs: [SongID]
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
            ForEach(library.playlists.filter { $0.source != .atmos }) { playlist in
                Button { add(to: playlist) } label: {
                    HStack(spacing: 12) {
                        PlaylistCoverView(playlist: playlist).frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(playlist.name).lineLimit(1)
                            Text("\(playlist.items.count) Songs").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        if songs.count == 1, let song = songs.first, playlist.playableIDs.contains(song) {
                            Image(systemName: "checkmark").foregroundStyle(.secondary).accessibilityLabel("schon drin")
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("picker.\(playlist.name)")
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
                let id = library.createPlaylist(name: title)
                songs.forEach { library.add($0, to: id) }
                toast(added: songs.count, name: title)
            }
        }
    }

    private func add(to playlist: ResolvedPlaylist) {
        toast(added: library.add(songs, to: playlist), name: playlist.name)
    }

    private func toast(added: Int, name: String) {
        player.toast = switch added {
        case 0: songs.count == 1 ? "Schon in „\(name)“" : "Alle schon in „\(name)“"
        case 1: "Zu „\(name)“ hinzugefügt"
        default: "\(added) Songs zu „\(name)“ hinzugefügt"
        }
        close()
    }
}

/// Fixed times, the end of the song or any other time.
struct SleepTimerPicker: View {
    let close: () -> Void
    @Environment(PlayerController.self) private var player
    @State private var minutes = 20

    var body: some View {
        List {
            if player.sleepTimer.isActive {
                Button("Timer aus", role: .destructive) {
                    player.cancelSleepTimer()
                    close()
                }
            }
            ForEach(SleepTimer.presets, id: \.self) { minutes in
                Button("\(minutes) Minuten") {
                    player.startSleepTimer(minutes: minutes)
                    close()
                }
            }
            Button("Ende des Songs") {
                player.startSleepTimerAtEndOfSong()
                close()
            }
            Section("Eigene Zeit") {
                HStack {
                    Picker("Minuten", selection: $minutes) {
                        ForEach(Array(SleepTimer.range), id: \.self) { Text("\($0) Min.") }
                    }
                    .pickerStyle(.wheel)
                    .frame(height: 110)
                    Button("Starten") {
                        player.startSleepTimer(minutes: minutes)
                        close()
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("sleep.startCustom")
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Sleeptimer")
        .navigationBarTitleDisplayMode(.inline)
    }
}
