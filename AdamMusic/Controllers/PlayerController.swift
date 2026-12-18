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

    private(set) var autoplay = false
    private(set) var crossfade = false

    init(library: LibraryController, defaults: UserDefaults = .standard) {
        self.library = library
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

    func play(ids: [SongID], startAt index: Int, contextName name: String) {
        queue.play(context: ids, startAt: index)
        contextName = name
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
            toast = "Als Nächstes · Priorität \(priority)"
        }
    }

    func togglePlayPause() { isPlaying ? pause() : resume() }

    func resume() {
        guard queue.current != nil else { return }
        if sleepTimer.isExpired(at: now()) { sleepTimer.cancel() }
        engine.play()
        setPlaying(true)
    }

    func pause() {
        engine.pause()
        setPlaying(false)
    }

    func next() {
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

    func setAutoplay(_ on: Bool) {}
    func setCrossfade(_ on: Bool) {}
    func crossfadeStarted(to url: URL) {}

    func startSleepTimer(minutes: Int) {
        if sleepTimer.start(minutes: minutes, now: now()) { toast = "Sleep-Timer: \(minutes) Minuten" }
    }

    func cancelSleepTimer() { sleepTimer.cancel() }

    /// Called every 0.5 s while playing: progress, preloading of the next song, sleep timer.
    func tick(_ seconds: Double) {
        elapsed = seconds
        if duration > 0, duration - seconds < 10 {
            engine.prepareNext(url: queue.peekNext().flatMap { url(for: $0) })
        }
        if sleepTimer.isExpired(at: now()) {
            sleepTimer.cancel()
            pause()
            toast = "Sleep-Timer abgelaufen"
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
        queue.advance(auto: true)
        loadCurrent(autoplay: true)
    }

    private func skipUnplayable() {
        if let id = queue.current { library.markUnplayable(id) }
        queue.advance(auto: false)
        loadCurrent(autoplay: isPlaying)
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
