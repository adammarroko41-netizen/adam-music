import AVFoundation

/// Two AVPlayers (the second only for crossfades) plus the audio session:
/// background playback, interruptions, headphones.
@MainActor
final class AudioEngine {
    var onEnded: (@MainActor () -> Void)?
    var onFailed: (@MainActor () -> Void)?
    var onTick: (@MainActor (Double) -> Void)?
    var onExternalPause: (@MainActor () -> Void)?
    var onExternalResume: (@MainActor () -> Void)?
    /// Fired when a crossfade into the prepared song begins.
    var onCrossfade: (@MainActor (URL) -> Void)?
    /// 0 = off: songs follow each other without fading.
    var crossfadeDuration: Double = 0
    /// Overall loudness 0…1; the sleep timer lowers it during the last seconds.
    var masterVolume: Float = 1 {
        didSet { if fadeTimer == nil { player.volume = masterVolume } }
    }

    private let players = [AVPlayer(), AVPlayer()]
    private var active = 0
    private var player: AVPlayer { players[active] }
    var hasItem: Bool { player.currentItem != nil }
    private var fadingOut: AVPlayer?
    private var fadeTimer: Timer?
    private var fadeStep = 0
    private static let fadeSteps = 40
    private var observers: [NSObjectProtocol] = []
    private var timeObservers: [Any] = []
    private var statusObservation: NSKeyValueObservation?
    private var prepared: (url: URL, item: AVPlayerItem)?
    private var wantsToPlay = false
    private var resumeAfterInterruption = false
    private var sessionActive = false

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        // Lets iOS play Dolby Atmos and 5.1 as spatial audio where the headphones or speakers can.
        try? AVAudioSession.sharedInstance().setSupportsMultichannelContent(true)
        players.forEach { $0.automaticallyWaitsToMinimizeStalling = false }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { self?.handleInterruption(note) }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { self?.handleRouteChange(note) }
        })
        observers.append(center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, (note.object as? AVPlayerItem) === self.player.currentItem else { return }
                self.onEnded?()
            }
        })
        observers.append(center.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, (note.object as? AVPlayerItem) === self.player.currentItem else { return }
                self.onFailed?()
            }
        })
        for p in players {
            timeObservers.append(p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self, weak p] time in
                MainActor.assumeIsolated {
                    guard let self, p === self.player else { return }
                    let seconds = time.seconds.isFinite ? time.seconds : 0
                    self.onTick?(seconds)
                    self.crossfadeIfDue(at: seconds)
                }
            })
        }
    }

    func load(url: URL, autoplay: Bool) {
        finishFade()
        let item: AVPlayerItem
        if let prepared, prepared.url == url { item = prepared.item } else { item = AVPlayerItem(url: url) }
        prepared = nil
        observeFailure(of: item)
        player.replaceCurrentItem(with: item)
        if autoplay { play() } else { pause() }
    }

    func play() {
        finishFade()
        if !sessionActive {
            sessionActive = (try? AVAudioSession.sharedInstance().setActive(true)) != nil
        }
        wantsToPlay = true
        player.play()
    }

    func pause() {
        finishFade()
        wantsToPlay = false
        player.pause()
    }

    func stop() {
        pause()
        statusObservation = nil
        player.replaceCurrentItem(with: nil)
    }

    func seek(to seconds: Double) {
        finishFade()
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
    }

    /// Prepares the next song ~10 s before the end to keep the gap between songs small.
    func prepareNext(url: URL?) {
        guard let url else { prepared = nil; return }
        guard prepared?.url != url else { return }
        prepared = (url, AVPlayerItem(asset: AVURLAsset(url: url), automaticallyLoadedAssetKeys: [.duration, .isPlayable]))
    }

    private func observeFailure(of item: AVPlayerItem) {
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor in
                guard let self, item === self.player.currentItem else { return }
                self.onFailed?()
            }
        }
    }

    /// Starts the fade once the active song is within `crossfadeDuration` of its end and the next song is prepared.
    private func crossfadeIfDue(at seconds: Double) {
        guard crossfadeDuration > 0, fadeTimer == nil, wantsToPlay, let next = prepared,
              let total = player.currentItem?.duration.seconds, total.isFinite,
              total > crossfadeDuration * 2, total - seconds <= crossfadeDuration else { return }
        prepared = nil
        let old = player
        active = 1 - active
        observeFailure(of: next.item)
        player.volume = 0
        player.replaceCurrentItem(with: next.item)
        player.play()
        fadingOut = old
        fadeStep = 0
        fadeTimer = Timer.scheduledTimer(withTimeInterval: max(total - seconds, 0.5) / Double(Self.fadeSteps), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.stepFade() }
        }
        onCrossfade?(next.url)
    }

    private func stepFade() {
        fadeStep += 1
        let level = Float(fadeStep) / Float(Self.fadeSteps)
        player.volume = level * masterVolume
        fadingOut?.volume = (1 - level) * masterVolume
        if fadeStep >= Self.fadeSteps { finishFade() }
    }

    /// Any control during a fade ends it at once: the new song at full volume, the old one gone.
    private func finishFade() {
        fadeTimer?.invalidate()
        fadeTimer = nil
        if let old = fadingOut {
            old.pause()
            old.replaceCurrentItem(with: nil)
            old.volume = 1
            fadingOut = nil
        }
        player.volume = masterVolume
    }

    private func handleInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            finishFade()
            resumeAfterInterruption = wantsToPlay
            wantsToPlay = false
            sessionActive = false
            onExternalPause?()
        case .ended:
            let options = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            if options.contains(.shouldResume) && resumeAfterInterruption {
                play()
                onExternalResume?()
            }
            resumeAfterInterruption = false
        @unknown default:
            break
        }
    }

    private func handleRouteChange(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
        pause()
        onExternalPause?()
    }
}
