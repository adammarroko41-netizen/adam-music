import AVKit
import LNPopupUI
import MediaPlayer
import SwiftUI

struct PlayerView: View {
    @Environment(PlayerController.self) private var player
    @Environment(LibraryController.self) private var library
    @Environment(Router.self) private var router
    @State private var lyrics: [LyricLine]?

    var body: some View {
        let track = player.currentTrack
        // Bars take the cover's colour: white cover → white, purple cover → purple.
        let tint = ArtworkColor.color(for: track?.albumKey).map(Color.init) ?? .white
        VStack(spacing: 0) {
            header
            panel(track)
            VStack(spacing: 22) {
                titleRow(track)
                ScrubberView(tint: tint, quality: track?.quality?.label)
                transport
                VolumeBar(tint: tint)
                bottomBar
            }
            .padding(.bottom, 30)
        }
        .padding(.horizontal, 22)
        .foregroundStyle(.white)
        .background { background(track) }
        .overlay(alignment: .top) { ToastView().padding(.top, 30) }
        .animation(.spring, value: player.toast)
        // Swiping down closes the player (LNPopupUI); VoiceOver users use the escape gesture.
        .accessibilityAction(.escape) { router.showPlayer = false }
        .environment(\.colorScheme, .dark)
        .popupItem { nowPlayingItem(track) }
        .onChange(of: player.queue.current) { _, current in
            if current == nil { router.showPlayer = false }
        }
        .task(id: player.queue.current) {
            lyrics = nil
            guard let track = player.currentTrack, let url = library.sourceURL(for: track) else { return }
            lyrics = await MetadataReader.lyrics(url: url)
            if lyrics == nil, router.playerPanel == .lyrics { router.playerPanel = .artwork }
        }
    }

    /// Mini player: title, cover and big play/next buttons (large touch targets, e.g. in the car).
    private func nowPlayingItem(_ track: Track?) -> PopupItem<String> {
        let cover = track.flatMap { ArtworkCache.image(for: $0.albumKey) }.map { Image(uiImage: $0) }
            ?? Image(systemName: "music.note")
        return PopupItem(id: track?.id.rawValue ?? "", title: track?.title ?? "", subtitle: track?.artist ?? "",
                         image: cover) {
            ToolbarItemGroup(placement: .popupBar) {
                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                }
                .accessibilityLabel(player.isPlaying ? "Pause" : "Wiedergabe")
                Button { player.next() } label: { Image(systemName: "forward.fill") }
                    .accessibilityLabel("Nächster Titel")
            }
        }
    }

    /// Room for the popup's grabber; the sleep timer shows on the right while it runs.
    private var header: some View {
        HStack {
            Spacer()
            if player.sleepTimer.isActive {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Label(player.sleepTimer.remaining(at: context.date).map(formatTime) ?? "Songende", systemImage: "moon.zzz.fill")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.7))
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Sleep-Timer aktiv")
                .accessibilityIdentifier("sleepTimerIndicator")
            }
        }
        .frame(height: 34)
    }

    @ViewBuilder
    private func panel(_ track: Track?) -> some View {
        switch router.playerPanel {
        case .queue: QueueView().padding(.top, 8).padding(.bottom, 16)
        case .lyrics: LyricsPanel(lines: lyrics ?? []).padding(.bottom, 12)
        case .artwork: artwork(track)
        }
    }

    private func artwork(_ track: Track?) -> some View {
        ArtworkView(albumKey: track?.albumKey, cornerRadius: 12)
            .shadow(color: .black.opacity(0.4), radius: 20, y: 10)
            .scaleEffect(player.isPlaying ? 1 : 0.82)
            .animation(.spring(response: 0.45, dampingFraction: 0.7), value: player.isPlaying)
            .padding(.top, 6)
            .frame(maxHeight: .infinity, alignment: .top)
    }

    private func titleRow(_ track: Track?) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                MarqueeText(text: track?.title ?? "").font(.title2.bold())
                Button {
                    if let track { router.open(.artist(Normalizer.norm(track.primaryArtist))) }
                } label: {
                    MarqueeText(text: track?.artist ?? "").font(.title3).foregroundStyle(.white.opacity(0.65))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Öffnet den Künstler")
                .accessibilityIdentifier("playerArtist")
            }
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
            modeButton("shuffle", on: player.queue.isShuffled, label: "Zufall", id: "shuffleButton") {
                player.setShuffle(!player.queue.isShuffled)
            }
            Spacer()
            Button { player.previous() } label: {
                Image(systemName: "backward.fill").font(.system(size: 40)).frame(width: 64, height: 64)
            }
            .accessibilityLabel("Zurück")
            Spacer()
            Button { player.togglePlayPause() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 62))
                    .frame(width: 84, height: 84)
                    .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Wiedergabe")
            .accessibilityIdentifier("playPause")
            Spacer()
            Button { player.next() } label: {
                Image(systemName: "forward.fill").font(.system(size: 40)).frame(width: 64, height: 64)
            }
            .accessibilityLabel("Weiter")
            Spacer()
            modeButton(player.queue.repeatMode == .one ? "repeat.1" : "repeat", on: player.queue.repeatMode != .off,
                       label: "Wiederholen", id: "repeatButton") { player.cycleRepeat() }
        }
    }

    /// Small button at the edge: bright with a dot below when on.
    private func modeButton(_ icon: String, on: Bool, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white.opacity(on ? 1 : 0.5))
                .overlay(alignment: .bottom) { Circle().frame(width: 5, height: 5).offset(y: 10).opacity(on ? 1 : 0) }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
        .accessibilityValue(player.queue.repeatMode == .one && id == "repeatButton" ? "ein Song" : on ? "an" : "aus")
        .accessibilityIdentifier(id)
    }

    private var bottomBar: some View {
        HStack {
            panelButton(.lyrics, icon: "quote.bubble", onIcon: "quote.bubble.fill", label: "Songtext", id: "lyricsButton")
                .disabled(lyrics == nil)
                .opacity(lyrics == nil ? 0.35 : 1)
            Spacer()
            sleepMenu
            Spacer()
            AirPlayButton().frame(width: 44, height: 44).accessibilityLabel("AirPlay")
            Spacer()
            panelButton(.queue, icon: "list.bullet", onIcon: "list.bullet", label: "Warteschlange", id: "queueButton")
        }
        .padding(.horizontal, 20)
    }

    /// Moon: sleep timer right in the player.
    private var sleepMenu: some View {
        Menu {
            ForEach(SleepTimer.presets, id: \.self) { minutes in
                Button("\(minutes) Minuten") { player.startSleepTimer(minutes: minutes) }
            }
            Button("Ende des Songs") { player.startSleepTimerAtEndOfSong() }
            Button("Eigene Zeit …") { router.sheet = .sleepTimer }
            if player.sleepTimer.isActive {
                Button("Timer aus", role: .destructive) { player.cancelSleepTimer() }
            }
        } label: {
            let on = player.sleepTimer.isActive
            Image(systemName: on ? "moon.zzz.fill" : "moon.zzz")
                .font(.title2)
                .foregroundStyle(on ? .black : .white.opacity(0.8))
                .frame(width: 40, height: 40)
                .background(Color.white.opacity(on ? 0.9 : 0), in: Circle())
                .frame(width: 48, height: 48)
        }
        .accessibilityLabel("Sleep-Timer")
        .accessibilityValue(player.sleepTimer.isActive ? "an" : "aus")
        .accessibilityIdentifier("sleepButton")
    }

    private func panelButton(_ panel: Router.PlayerPanel, icon: String, onIcon: String, label: String, id: String) -> some View {
        let on = router.playerPanel == panel
        return Button {
            withAnimation(.spring) { router.playerPanel = on ? .artwork : panel }
        } label: {
            Image(systemName: on ? onIcon : icon)
                .font(.title2)
                .foregroundStyle(on ? .black : .white.opacity(0.8))
                .frame(width: 40, height: 40)
                .background(Color.white.opacity(on ? 0.9 : 0), in: Circle())
                .frame(width: 48, height: 48)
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

/// Synced lyrics like Apple Music: the sung line is bright, the rest dim, the view follows the song and a tap jumps there.
/// Plain lyrics are shown as text. Only this view reads `elapsed`.
private struct LyricsPanel: View {
    let lines: [LyricLine]
    @Environment(PlayerController.self) private var player

    var body: some View {
        let synced = Lyrics.isSynced(lines)
        let active = synced ? Lyrics.activeIndex(lines, at: player.elapsed) : nil
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: synced ? 24 : 10) {
                    ForEach(lines.indices, id: \.self) { i in
                        let line = lines[i]
                        Text(line.text.isEmpty && synced ? "♪" : line.text)
                            .font(synced ? .title.bold() : .title2.bold())
                            .foregroundStyle(.white.opacity(!synced ? 0.85 : i == active ? 1 : 0.35))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture { if let time = line.time { player.seek(to: time) } }
                            .animation(.easeInOut(duration: 0.3), value: active)
                            .id(i)
                    }
                }
                .padding(.vertical, 24)
            }
            .scrollIndicators(.hidden)
            .onChange(of: active) { _, index in
                guard let index else { return }
                withAnimation(.easeInOut(duration: 0.5)) { proxy.scrollTo(index, anchor: UnitPoint(x: 0.5, y: 0.25)) }
            }
            .onAppear {
                if let active { proxy.scrollTo(active, anchor: UnitPoint(x: 0.5, y: 0.25)) }
            }
        }
        .frame(maxHeight: .infinity)
        .accessibilityIdentifier("lyricsText")
    }
}

/// Thin rounded bar with speaker icons, drives the system volume through a restyled MPVolumeView.
struct VolumeBar: View {
    var tint: Color = .white

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "speaker.fill").accessibilityHidden(true)
            VolumeSlider(tint: UIColor(tint)).frame(height: 30)
            Image(systemName: "speaker.wave.3.fill").accessibilityHidden(true)
        }
        .font(.caption)
        .foregroundStyle(.white.opacity(0.6))
    }
}

/// MPVolumeView puts its slider at the top; centred it lines up with the speaker icons.
private final class CenteredVolumeView: MPVolumeView {
    override func volumeSliderRect(forBounds bounds: CGRect) -> CGRect { bounds }
}

struct VolumeSlider: UIViewRepresentable {
    let tint: UIColor

    func makeUIView(context: Context) -> MPVolumeView {
        let view = CenteredVolumeView(frame: .zero)
        // Invisible but large thumb: the bar looks like Apple Music and stays easy to grab.
        view.setVolumeThumbImage(UIGraphicsImageRenderer(size: CGSize(width: 28, height: 28)).image { _ in }, for: .normal)
        paint(view)
        return view
    }

    func updateUIView(_ view: MPVolumeView, context: Context) { paint(view) }

    private func paint(_ view: MPVolumeView) {
        view.setMinimumVolumeSliderImage(Self.capsule(tint), for: .normal)
        view.setMaximumVolumeSliderImage(Self.capsule(tint.withAlphaComponent(0.3)), for: .normal)
    }

    private static func capsule(_ color: UIColor) -> UIImage {
        let size = CGSize(width: 18, height: 9)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            color.setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 4.5).fill()
        }
        return image.resizableImage(withCapInsets: UIEdgeInsets(top: 0, left: 4.5, bottom: 0, right: 4.5))
    }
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
/// Thin bar without a knob like Apple Music; grows while dragging. Colour comes from the cover.
struct ScrubberView: View {
    var tint: Color = .white
    /// Between the times, e.g. „FLAC 24 Bit / 96 kHz“.
    var quality: String?
    @Environment(PlayerController.self) private var player
    @State private var scrub: Double?

    var body: some View {
        let total = max(player.duration, 1)
        let position = min(scrub ?? player.elapsed, total)
        VStack(spacing: 4) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    tint.opacity(0.3)
                    tint.frame(width: geo.size.width * CGFloat(position / total))
                }
                .frame(height: scrub == nil ? 9 : 14)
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
            .frame(height: 24)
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
            .overlay {
                if let quality {
                    Text(quality).fontWeight(.semibold).lineLimit(1)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                        .accessibilityIdentifier("qualityLabel")
                }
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
