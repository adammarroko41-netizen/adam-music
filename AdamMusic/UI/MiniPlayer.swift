import SwiftUI

struct MiniPlayer: View {
    let open: () -> Void
    @Environment(PlayerController.self) private var player

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(albumKey: player.currentTrack?.albumKey).frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 1) {
                Text(player.currentTrack?.title ?? "").font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(player.currentTrack?.artist ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { player.togglePlayPause() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title2).frame(width: 44, height: 44)
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Wiedergabe")
            Button { player.next() } label: {
                Image(systemName: "forward.fill").font(.title3).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Nächster Titel")
        }
        .foregroundStyle(.primary)
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("miniPlayer")
        .accessibilityAddTraits(.isButton)
    }
}
