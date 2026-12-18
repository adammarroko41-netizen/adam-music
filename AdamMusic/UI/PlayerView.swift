import AVKit
import MediaPlayer
import SwiftUI

struct PlayerView: View {
    @Environment(PlayerController.self) private var player
    @Environment(LibraryController.self) private var library
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var dragOffset: CGFloat = 0
    @State private var lyrics: String?

    var body: some View {
        let track = player.currentTrack
        VStack(spacing: 18) {
            header
            panel(track)
            titleRow(track)
            ScrubberView()
            transport
            VolumeBar()
            bottomBar
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 8)
        .foregroundStyle(.white)
        .background { background(track) }
        .offset(y: dragOffset)
        .environment(\.colorScheme, .dark)
        .songMenuSheet(active: true)
        .onChange(of: player.queue.current) { _, current in
            if current == nil { dismiss() }
        }
        .task(id: player.queue.current) {
            lyrics = nil
            guard let track = player.currentTrack, let url = library.url(for: track) else { return }
            lyrics = await MetadataReader.lyrics(url: url)
            if lyrics == nil, router.playerPanel == .lyrics { router.playerPanel = .artwork }
        }
    }

    private var dismissDrag: some Gesture {
        DragGesture()
            .onChanged { dragOffset = max(0, $0.translation.height) }
            .onEnded { value in
                if value.translation.height > 140 { dismiss() } else { withAnimation(.spring) { dragOffset = 0 } }
            }
    }

    private var header: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down").font(.body.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Player schließen")
            .accessibilityIdentifier("closePlayer")
            Spacer()
            Capsule().fill(.white.opacity(0.4)).frame(width: 40, height: 5)
            Spacer()
            Group {
                if player.sleepTimer.isActive {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Label(formatTime(player.sleepTimer.remaining(at: context.date) ?? 0), systemImage: "moon.zzz.fill")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Sleep-Timer aktiv")
                    .accessibilityIdentifier("sleepTimerIndicator")
                } else {
                    Color.clear
                }
            }
            .frame(width: 70, height: 44, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .gesture(dismissDrag)
    }

    @ViewBuilder
    private func panel(_ track: Track?) -> some View {
        switch router.playerPanel {
        case .queue: QueueView()
        case .lyrics: LyricsPanel(text: lyrics ?? "")
        case .artwork: artwork(track)
        }
    }

    private func artwork(_ track: Track?) -> some View {
        ArtworkView(albumKey: track?.albumKey, cornerRadius: 12)
            .shadow(color: .black.opacity(0.4), radius: 20, y: 10)
            .scaleEffect(player.isPlaying ? 1 : 0.8)
            .animation(.spring(response: 0.45, dampingFraction: 0.7), value: player.isPlaying)
            .frame(maxHeight: .infinity)
            .gesture(dismissDrag)
    }

    private func titleRow(_ track: Track?) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(track?.title ?? "").font(.title3.bold()).lineLimit(1)
                Text(track?.artist ?? "").font(.title3).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            }
            Spacer()
            if let track {
                let favorite = library.isFavorite(track.id)
                Button { library.toggleFavorite(track.id) } label: {
                    Image(systemName: favorite ? "star.fill" : "star")
                        .font(.body.weight(.semibold))
                        .frame(width: 32, height: 32)
                        .background(Color.white.opacity(0.15), in: Circle())
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(favorite ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen")
                .accessibilityIdentifier("favoriteButton")
                SongMenuButton(track: track, circled: true)
            }
        }
    }

    private var transport: some View {
        HStack {
            Spacer()
            Button { player.previous() } label: { Image(systemName: "backward.fill").font(.system(size: 32)) }
                .accessibilityLabel("Zurück")
            Spacer()
            Button { player.togglePlayPause() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 50))
                    .frame(width: 70, height: 70)
                    .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Wiedergabe")
            .accessibilityIdentifier("playPause")
            Spacer()
            Button { player.next() } label: { Image(systemName: "forward.fill").font(.system(size: 32)) }
                .accessibilityLabel("Weiter")
            Spacer()
        }
    }

    private var bottomBar: some View {
        HStack {
            panelButton(.lyrics, icon: "quote.bubble", onIcon: "quote.bubble.fill", label: "Songtext", id: "lyricsButton")
                .disabled(lyrics == nil)
                .opacity(lyrics == nil ? 0.35 : 1)
            Spacer()
            AirPlayButton().frame(width: 44, height: 44).accessibilityLabel("AirPlay")
            Spacer()
            panelButton(.queue, icon: "list.bullet", onIcon: "list.bullet", label: "Warteschlange", id: "queueButton")
        }
        .padding(.horizontal, 20)
    }

    private func panelButton(_ panel: Router.PlayerPanel, icon: String, onIcon: String, label: String, id: String) -> some View {
        let on = router.playerPanel == panel
        return Button {
            withAnimation(.spring) { router.playerPanel = on ? .artwork : panel }
        } label: {
            Image(systemName: on ? onIcon : icon)
                .font(.title3)
                .foregroundStyle(on ? .black : .white.opacity(0.8))
                .frame(width: 36, height: 36)
                .background(Color.white.opacity(on ? 0.9 : 0), in: Circle())
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel(label)
        .accessibilityValue(on ? "an" : "aus")
        .accessibilityIdentifier(id)
    }

    private func background(_ track: Track?) -> some View {
        ZStack {
            Color.black
            ArtworkView(albumKey: track?.albumKey, cornerRadius: 0)
                .scaleEffect(3)
                .blur(radius: 60)
                .opacity(0.8)
            LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.5)], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }
}

private struct LyricsPanel: View {
    let text: String

    var body: some View {
        ScrollView {
            Text(text)
                .font(.title2.bold())
                .foregroundStyle(.white.opacity(0.85))
                .lineSpacing(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
        }
        .scrollIndicators(.hidden)
        .frame(maxHeight: .infinity)
        .accessibilityIdentifier("lyricsText")
    }
}

extension Color {
    /// Pink-red bars of the player (time and volume).
    static let barFill = Color(red: 0.97, green: 0.62, blue: 0.70)
    static let barTrack = Color(red: 0.97, green: 0.62, blue: 0.70).opacity(0.3)
}

/// Thin rounded bar with speaker icons, drives the system volume through a restyled MPVolumeView.
struct VolumeBar: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "speaker.fill").accessibilityHidden(true)
            VolumeSlider().frame(height: 30)
            Image(systemName: "speaker.wave.3.fill").accessibilityHidden(true)
        }
        .font(.caption)
        .foregroundStyle(.white.opacity(0.6))
    }
}

struct VolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        view.setMinimumVolumeSliderImage(Self.capsule(UIColor(Color.barFill)), for: .normal)
        view.setMaximumVolumeSliderImage(Self.capsule(UIColor(Color.barTrack)), for: .normal)
        // Invisible but large thumb: the bar looks like Apple Music and stays easy to grab.
        view.setVolumeThumbImage(UIGraphicsImageRenderer(size: CGSize(width: 28, height: 28)).image { _ in }, for: .normal)
        return view
    }

    private static func capsule(_ color: UIColor) -> UIImage {
        let size = CGSize(width: 14, height: 7)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            color.setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 3.5).fill()
        }
        return image.resizableImage(withCapInsets: UIEdgeInsets(top: 0, left: 3.5, bottom: 0, right: 3.5))
    }

    func updateUIView(_ view: MPVolumeView, context: Context) {}
}

struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = UIColor(red: 0.98, green: 0.137, blue: 0.231, alpha: 1)
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}

/// Only this view reads `elapsed`, so the 0.5 s progress updates do not re-render the whole player.
/// Thin bar without a knob like Apple Music; grows while dragging.
struct ScrubberView: View {
    @Environment(PlayerController.self) private var player
    @State private var scrub: Double?

    var body: some View {
        let total = max(player.duration, 1)
        let position = min(scrub ?? player.elapsed, total)
        VStack(spacing: 4) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Color.barTrack
                    Color.barFill.frame(width: geo.size.width * CGFloat(position / total))
                }
                .frame(height: scrub == nil ? 7 : 12)
                .clipShape(Capsule())
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        scrub = Double(min(max(value.location.x / max(geo.size.width, 1), 0), 1)) * total
                    }
                    .onEnded { _ in
                        if let target = scrub { player.seek(to: target) }
                        scrub = nil
                    })
            }
            .frame(height: 22)
            .animation(.easeOut(duration: 0.15), value: scrub == nil)
            .accessibilityElement()
            .accessibilityLabel("Position")
            .accessibilityValue(formatTime(position))
            .accessibilityAdjustableAction { direction in
                let step: Double = direction == .increment ? 10 : -10
                player.seek(to: min(max(player.elapsed + step, 0), total))
            }
            HStack {
                Text(formatTime(position))
                Spacer()
                Text("-" + formatTime(total - position))
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.white.opacity(0.55))
        }
    }
}

func formatTime(_ seconds: Double) -> String {
    let total = Int(max(0, seconds).rounded(.down))
    return String(format: "%d:%02d", total / 60, total % 60)
}
