import SwiftUI

struct QueueView: View {
    @Environment(PlayerController.self) private var player
    @Environment(LibraryController.self) private var library

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                toggle("Zufall", systemImage: "shuffle", on: player.queue.isShuffled) {
                    player.setShuffle(!player.queue.isShuffled)
                }
                .accessibilityIdentifier("shuffleButton")
                toggle("Wiederholen", systemImage: player.queue.repeatMode == .one ? "repeat.1" : "repeat",
                       on: player.queue.repeatMode != .off) {
                    player.cycleRepeat()
                }
                .accessibilityIdentifier("repeatButton")
                toggle("Endlos", systemImage: "infinity", on: player.autoplay) {
                    player.setAutoplay(!player.autoplay)
                }
                .accessibilityIdentifier("autoplayButton")
                toggle("Überblenden", systemImage: "circle.circle", on: player.crossfade) {
                    player.setCrossfade(!player.crossfade)
                }
                .accessibilityIdentifier("crossfadeButton")
            }
            List {
                if !player.queue.upNext.isEmpty { Section("Als Nächstes") {
                    ForEach(Array(player.queue.upNext.enumerated()), id: \.offset) { i, id in
                        HStack(spacing: 10) {
                            Text("\(i + 1)")
                                .font(.caption.bold())
                                .frame(width: 22, height: 22)
                                .background(Color.accentColor, in: Circle())
                                .accessibilityHidden(true)
                            title(for: id, identifier: "upnext-\(i + 1)")
                        }
                        .tappable { player.jumpToUpNext(at: i) }
                        .listRowBackground(Color.clear)
                    }
                    .onMove { source, destination in
                        if let from = source.first { player.moveUpNext(from: from, to: destination) }
                    }
                    .onDelete { $0.sorted(by: >).forEach { player.removeUpNext(at: $0) } }
                } }
                Section(player.contextName.isEmpty ? "Danach" : "Aus „\(player.contextName)“") {
                    ForEach(Array(player.queue.upcomingContext.enumerated()), id: \.offset) { i, id in
                        title(for: id, identifier: "upcoming-\(i + 1)")
                            .tappable { player.jumpToUpcoming(at: i) }
                            .listRowBackground(Color.clear)
                    }
                    .onDelete { $0.sorted(by: >).forEach { player.removeUpcoming(at: $0) } }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .frame(maxHeight: .infinity)
    }

    private func title(for id: SongID, identifier: String?) -> some View {
        let track = library.track(for: id)
        return HStack(spacing: 10) {
            ArtworkView(albumKey: track?.albumKey, cornerRadius: 4).frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 1) {
            Text(track?.title ?? "Nicht verfügbar")
                .lineLimit(1)
                .accessibilityIdentifier(identifier ?? "")
            Text(track?.artist ?? "")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
            }
        }
    }

    /// Apple-Music-style pill: white when on, translucent when off.
    private func toggle(_ title: String, systemImage: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(on ? .black : .white)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(Color.white.opacity(on ? 0.9 : 0.15), in: Capsule())
        }
        .accessibilityLabel(title)
        .accessibilityValue(on ? "an" : "aus")
    }
}

private extension View {
    /// Whole row plays the song on tap; swipe-to-delete and drag-to-move keep working.
    func tappable(_ action: @escaping () -> Void) -> some View {
        // A tap gesture, not a Button: a Button would merge the texts and hide their identifiers.
        frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
            .accessibilityAddTraits(.isButton)
    }
}
