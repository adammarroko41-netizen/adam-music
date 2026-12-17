import AVKit
import MediaPlayer
import SwiftUI

struct PlayerView: View {
    @Environment(PlayerController.self) private var player
    @Environment(LibraryController.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var showQueue = false
    @State private var dragOffset: CGFloat = 0

    var body: some View {
        let track = player.currentTrack
        VStack(spacing: 20) {
            header
            if showQueue { QueueView() } else { artwork(track) }
            titleRow(track)
            ScrubberView()
            transport
            VolumeSlider().frame(height: 34)
            bottomBar
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
        .foregroundStyle(.white)
        .background { background(track) }
        .offset(y: dragOffset)
        .environment(\.colorScheme, .dark)
        .onChange(of: player.queue.current) { _, current in
            if current == nil { dismiss() }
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
                Image(systemName: "chevron.down").font(.title3.weight(.semibold)).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Player schließen")
            .accessibilityIdentifier("closePlayer")
            Spacer()
            Capsule().fill(.white.opacity(0.4)).frame(width: 40, height: 5)
            Spacer()
            Color.clear.frame(width: 44, height: 44)
        }
        .contentShape(Rectangle())
        .gesture(dismissDrag)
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
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(track?.title ?? "").font(.title3.bold()).lineLimit(1)
                Text(track?.artist ?? "").font(.title3).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
            Spacer()
            if let track {
                let favorite = library.isFavorite(track.id)
                Button { library.toggleFavorite(track.id) } label: {
                    Image(systemName: favorite ? "heart.fill" : "heart").font(.title2).frame(width: 44, height: 44)
                }
                .accessibilityLabel(favorite ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen")
                .accessibilityIdentifier("favoriteButton")
            }
        }
    }

    private var transport: some View {
        HStack {
            Spacer()
            Button { player.previous() } label: { Image(systemName: "backward.fill").font(.system(size: 34)) }
                .accessibilityLabel("Zurück")
            Spacer()
            Button { player.togglePlayPause() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 52))
                    .frame(width: 70, height: 70)
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Wiedergabe")
            .accessibilityIdentifier("playPause")
            Spacer()
            Button { player.next() } label: { Image(systemName: "forward.fill").font(.system(size: 34)) }
                .accessibilityLabel("Weiter")
            Spacer()
        }
    }

    private var bottomBar: some View {
        HStack {
            Menu {
                ForEach(SleepTimer.allowedMinutes, id: \.self) { minutes in
                    Button("\(minutes) Minuten") { player.startSleepTimer(minutes: minutes) }
                }
                if player.sleepTimer.isActive {
                    Button("Timer aus", role: .destructive) { player.cancelSleepTimer() }
                }
            } label: {
                Group {
                    if player.sleepTimer.isActive {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Label(formatTime(player.sleepTimer.remaining(at: context.date) ?? 0), systemImage: "moon.zzz.fill")
                                .font(.subheadline.monospacedDigit())
                        }
                    } else {
                        Image(systemName: "moon.zzz").font(.title3)
                    }
                }
                .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Sleep-Timer")
            .accessibilityValue(player.sleepTimer.isActive ? "aktiv" : "aus")
            .accessibilityIdentifier("sleepTimerButton")
            Spacer()
            AirPlayButton().frame(width: 44, height: 44).accessibilityLabel("AirPlay")
            Spacer()
            Button { withAnimation(.spring) { showQueue.toggle() } } label: {
                Image(systemName: "list.bullet")
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(showQueue ? 0.2 : 0), in: RoundedRectangle(cornerRadius: 8))
            }
            .accessibilityLabel("Warteschlange")
            .accessibilityIdentifier("queueButton")
        }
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

struct VolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        view.tintColor = .white
        return view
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
struct ScrubberView: View {
    @Environment(PlayerController.self) private var player
    @State private var scrub: Double?

    var body: some View {
        let total = max(player.duration, 1)
        let position = min(scrub ?? player.elapsed, total)
        VStack(spacing: 4) {
            Slider(value: Binding(get: { position }, set: { scrub = $0 }), in: 0...total,
                   onEditingChanged: { editing in
                       if !editing, let target = scrub {
                           player.seek(to: target)
                           scrub = nil
                       }
                   })
                .tint(.white)
                .accessibilityLabel("Position")
            HStack {
                Text(formatTime(position))
                Spacer()
                Text("-" + formatTime(total - position))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white.opacity(0.6))
        }
    }
}

func formatTime(_ seconds: Double) -> String {
    let total = Int(max(0, seconds).rounded(.down))
    return String(format: "%d:%02d", total / 60, total % 60)
}
