import SwiftUI

struct QueueView: View {
    @Environment(PlayerController.self) private var player
    @Environment(LibraryController.self) private var library

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                toggle("Zufall", systemImage: "shuffle", on: player.queue.isShuffled) {
                    player.setShuffle(!player.queue.isShuffled)
                }
                .accessibilityIdentifier("shuffleButton")
                toggle("Wiederholen", systemImage: player.queue.repeatMode == .one ? "repeat.1" : "repeat",
                       on: player.queue.repeatMode != .off) {
                    player.cycleRepeat()
                }
                .accessibilityIdentifier("repeatButton")
            }
            List {
                Section("Als Nächstes") {
                    ForEach(Array(player.queue.upNext.enumerated()), id: \.offset) { i, id in
                        HStack(spacing: 10) {
                            Text("\(i + 1)")
                                .font(.caption.bold())
                                .frame(width: 22, height: 22)
                                .background(Color.accentColor, in: Circle())
                                .accessibilityHidden(true)
                            title(for: id, identifier: "upnext-\(i + 1)")
                        }
                        .listRowBackground(Color.clear)
                    }
                    .onMove { source, destination in
                        if let from = source.first { player.moveUpNext(from: from, to: destination) }
                    }
                    .onDelete { $0.sorted(by: >).forEach { player.removeUpNext(at: $0) } }
                }
                Section(player.contextName.isEmpty ? "Danach" : "Aus „\(player.contextName)“") {
                    ForEach(Array(player.queue.upcomingContext.enumerated()), id: \.offset) { _, id in
                        title(for: id, identifier: nil).listRowBackground(Color.clear)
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
        return VStack(alignment: .leading, spacing: 1) {
            Text(track?.title ?? "Nicht verfügbar")
                .lineLimit(1)
                .accessibilityIdentifier(identifier ?? "")
            Text(track?.artist ?? "")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
        }
    }

    private func toggle(_ title: String, systemImage: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(Color.white.opacity(on ? 0.3 : 0.1), in: RoundedRectangle(cornerRadius: 8))
        }
        .accessibilityValue(on ? "an" : "aus")
    }
}
