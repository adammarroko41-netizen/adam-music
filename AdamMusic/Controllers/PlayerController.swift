import Foundation
import Observation

/// Glue between queue, audio engine, lock screen and sleep timer. Views only talk to this.
@MainActor
@Observable
final class PlayerController {
    private(set) var queue = PlaybackQueue()
    private(set) var isPlaying = false
    private(set) var elapsed: Double = 0
    private(set) var duration: Double = 0
    private(set) var sleepTimer = SleepTimer()
    private(set) var contextName = ""
    /// Bumped on every enqueue; drives the haptic feedback.
    private(set) var enqueueCount = 0
    var toast: String?

    @ObservationIgnored var now: () -> Date = Date.init
    @ObservationIgnored private let library: LibraryController
    @ObservationIgnored private let engine = AudioEngine()
    @ObservationIgnored private var nowPlaying: NowPlayingBridge?
    @ObservationIgnored private let defaults: UserDefaults
    static let crossfadeRange = 1.0...12.0

    private(set) var autoplay = false
    private(set) var crossfade = false
    /// Length of the crossfade, 1–12 s, set in the settings.
    private(set) var crossfadeSeconds = 6.0

    init(library: LibraryController, defaults: UserDefaults = .standard) {
        self.library = library
        self.defaults = defaults
        autoplay = defaults.bool(forKey: "autoplay")
        crossfade = defaults.bool(forKey: "crossfade")
        if defaults.object(forKey: "crossfadeSeconds") != nil {
            crossfadeSeconds = Self.clampFade(defaults.double(forKey: "crossfadeSeconds"))
        }
        engine.crossfadeDuration = crossfade ? crossfadeSeconds : 0
        engine.onCrossfade = { [weak self] url in self?.crossfadeStarted(to: url) }
        engine.onEnded = { [weak self] in self?.handleEnded() }
        engine.onFailed = { [weak self] in self?.skipUnplayable() }
        engine.onTick = { [weak self] seconds in self?.tick(seconds) }
        engine.onExternalPause = { [weak self] in self?.setPlaying(false) }
        engine.onExternalResume = { [weak self] in self?.setPlaying(true) }
        nowPlaying = NowPlayingBridge(handlers: .init(
            play: { [weak self] in self?.resume() },
            pause: { [weak self] in self?.pause() },
            toggle: { [weak self] in self?.togglePlayPause() },
            next: { [weak self] in self?.next() },
            previous: { [weak self] in self?.previous() },
            seek: { [weak self] seconds in self?.seek(to: seconds) }))
    }

    var currentTrack: Track? { queue.current.flatMap { library.track(for: $0) } }

    /// `source`: what the start screen lists under „Zuletzt gespielt“; by default the song's album.
    func play(ids: [SongID], startAt index: Int, contextName name: String, source: RecentItem? = nil) {
        queue.play(context: ids, startAt: index)
        contextName = name
        if let item = source ?? currentTrack.map({ .album($0.albumKey) }) { library.notePlayed(item) }
        loadCurrent(autoplay: true)
    }

    /// Swipe right. Nothing loaded yet → the song is loaded (paused) so it does not vanish into an invisible queue.
    func enqueue(_ id: SongID) {
        let priority = queue.enqueue(id)
        enqueueCount += 1
        if queue.current == nil {
            queue.advance(auto: false)
            loadCurrent(autoplay: false)
            toast = "Bereit zum Abspielen"
        } else {
            toast = "Zur Warteschlange hinzugefügt – Platz \(priority)"
        }
    }

    func togglePlayPause() { isPlaying ? pause() : resume() }

    func resume() {
        guard queue.current != nil else { return }
        if sleepTimer.isExpired(at: now()) { sleepTimer.cancel() }
        engine.masterVolume = 1
        engine.play()
        setPlaying(true)
    }

    func pause() {
        engine.pause()
        setPlaying(false)
    }

    func next() {
        topUpAutoplay()
        queue.advance(auto: false)
        loadCurrent(autoplay: true)
    }

    func previous() {
        switch queue.back(elapsed: elapsed) {
        case .restart: seek(to: 0)
        case .previous: loadCurrent(autoplay: true)
        }
    }

    func seek(to seconds: Double) {
        engine.seek(to: seconds)
        elapsed = seconds
        refreshNowPlaying()
    }

    func setShuffle(_ on: Bool) { queue.setShuffle(on) }

    func cycleRepeat() {
        let modes = RepeatMode.allCases
        let i = modes.firstIndex(of: queue.repeatMode) ?? 0
        queue.repeatMode = modes[(i + 1) % modes.count]
    }

    func moveUpNext(from source: Int, to destination: Int) { queue.moveUpNext(from: source, to: destination) }
    func removeUpNext(at index: Int) { queue.removeUpNext(at: index) }
    func removeUpcoming(at offset: Int) { queue.removeUpcoming(at: offset) }
    func jumpToUpNext(at index: Int) { queue.jumpToUpNext(at: index); loadCurrent(autoplay: true) }
    func jumpToUpcoming(at offset: Int) { queue.jumpToUpcoming(at: offset); loadCurrent(autoplay: true) }

    /// ∞: when the queue runs dry, random songs from the library keep the music going.
    func setAutoplay(_ on: Bool) {
        autoplay = on
        defaults.set(on, forKey: "autoplay")
        topUpAutoplay()
    }

    func setCrossfade(_ on: Bool) {
        crossfade = on
        defaults.set(on, forKey: "crossfade")
        engine.crossfadeDuration = on ? crossfadeSeconds : 0
    }

    func setCrossfadeSeconds(_ seconds: Double) {
        crossfadeSeconds = Self.clampFade(seconds)
        defaults.set(crossfadeSeconds, forKey: "crossfadeSeconds")
        if crossfade { engine.crossfadeDuration = crossfadeSeconds }
    }

    private static func clampFade(_ seconds: Double) -> Double {
        min(max(seconds.rounded(), crossfadeRange.lowerBound), crossfadeRange.upperBound)
    }

    /// The engine already fades into `url`; move the queue along without reloading.
    func crossfadeStarted(to url: URL) {
        queue.advance(auto: true)
        guard let id = queue.current, self.url(for: id) == url else {
            loadCurrent(autoplay: true)
            return
        }
        elapsed = 0
        duration = library.track(for: id)?.duration ?? 0
        setPlaying(true)
        topUpAutoplay()
    }

    func startSleepTimer(minutes: Int) {
        if sleepTimer.start(minutes: minutes, now: now()) {
            engine.masterVolume = 1
            toast = "Sleep-Timer: \(minutes) Minuten"
        }
    }

    func cancelSleepTimer() {
        sleepTimer.cancel()
        engine.masterVolume = 1
    }

    /// The last seconds of the sleep timer fade the music out instead of cutting it off.
    static let sleepFadeSeconds = 8.0
    var volume: Float { engine.masterVolume }

    /// Called every 0.5 s while playing: progress, preloading of the next song, sleep timer.
    func tick(_ seconds: Double) {
        elapsed = seconds
        if duration > 0, duration - seconds < 10 {
            engine.prepareNext(url: queue.peekNext().flatMap { url(for: $0) })
        }
        if sleepTimer.isExpired(at: now()) {
            sleepTimer.cancel()
            pause()
            engine.masterVolume = 1
            toast = "Sleep-Timer abgelaufen"
        } else if let left = sleepTimer.remaining(at: now()), left < Self.sleepFadeSeconds {
            engine.masterVolume = Float(left / Self.sleepFadeSeconds)
        }
    }

    private func loadCurrent(autoplay: Bool) {
        var attempts = 0
        // One full pass at most: with repeat-all every song would otherwise come round forever.
        let limit = queue.upNext.count + queue.context.count + 1
        while let id = queue.current, attempts < limit {
            if !library.unplayable.contains(id), let url = url(for: id) {
                engine.load(url: url, autoplay: autoplay)
                elapsed = 0
                duration = library.track(for: id)?.duration ?? 0
                setPlaying(autoplay)
                topUpAutoplay()
                return
            }
            attempts += 1
            queue.advance(auto: false)
        }
        if queue.current != nil || attempts > 0 { toast = "Keine abspielbare Datei gefunden" }
        queue.stop()
        engine.stop()
        elapsed = 0
        duration = 0
        isPlaying = false
        nowPlaying?.clear()
    }

    private func handleEnded() {
        topUpAutoplay()
        queue.advance(auto: true)
        loadCurrent(autoplay: true)
    }

    private func skipUnplayable() {
        if let id = queue.current { library.markUnplayable(id) }
        queue.advance(auto: false)
        loadCurrent(autoplay: isPlaying)
    }

    /// Keeps a few random songs after the context while ∞ is on. Repeat-all already loops, so it wins.
    private func topUpAutoplay() {
        guard autoplay, queue.repeatMode != .all, queue.current != nil,
              queue.upNext.isEmpty, queue.upcomingContext.count < 3 else { return }
        let taken = Set(queue.upcomingContext + [queue.current].compactMap { $0 })
        let pool = library.index.tracks.map(\.id).filter { !taken.contains($0) && !library.unplayable.contains($0) }
        queue.appendToContext(Array(pool.shuffled().prefix(10)))
    }

    private func url(for id: SongID) -> URL? {
        library.track(for: id).flatMap { library.url(for: $0) }
    }

    private func setPlaying(_ playing: Bool) {
        isPlaying = playing
        refreshNowPlaying()
    }

    private func refreshNowPlaying() {
        guard let track = currentTrack else { nowPlaying?.clear(); return }
        nowPlaying?.update(track: track, elapsed: elapsed, duration: duration, isPlaying: isPlaying)
    }
}
