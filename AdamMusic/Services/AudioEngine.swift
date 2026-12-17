import AVFoundation

/// One AVPlayer plus the audio session: background playback, interruptions, headphones.
@MainActor
final class AudioEngine {
    var onEnded: (@MainActor () -> Void)?
    var onFailed: (@MainActor () -> Void)?
    var onTick: (@MainActor (Double) -> Void)?
    var onExternalPause: (@MainActor () -> Void)?
    var onExternalResume: (@MainActor () -> Void)?

    private let player = AVPlayer()
    private var observers: [NSObjectProtocol] = []
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var prepared: (url: URL, item: AVPlayerItem)?
    private var wantsToPlay = false
    private var resumeAfterInterruption = false
    private var sessionActive = false

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        player.automaticallyWaitsToMinimizeStalling = false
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
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.onTick?(time.seconds.isFinite ? time.seconds : 0) }
        }
    }

    func load(url: URL, autoplay: Bool) {
        let item: AVPlayerItem
        if let prepared, prepared.url == url { item = prepared.item } else { item = AVPlayerItem(url: url) }
        prepared = nil
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor in
                guard let self, item === self.player.currentItem else { return }
                self.onFailed?()
            }
        }
        player.replaceCurrentItem(with: item)
        if autoplay { play() } else { pause() }
    }

    func play() {
        if !sessionActive {
            sessionActive = (try? AVAudioSession.sharedInstance().setActive(true)) != nil
        }
        wantsToPlay = true
        player.play()
    }

    func pause() {
        wantsToPlay = false
        player.pause()
    }

    func stop() {
        pause()
        statusObservation = nil
        player.replaceCurrentItem(with: nil)
    }

    func seek(to seconds: Double) {
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
    }

    /// Prepares the next song ~10 s before the end to keep the gap between songs small.
    func prepareNext(url: URL?) {
        guard let url else { prepared = nil; return }
        guard prepared?.url != url else { return }
        prepared = (url, AVPlayerItem(asset: AVURLAsset(url: url), automaticallyLoadedAssetKeys: [.duration, .isPlayable]))
    }

    private func handleInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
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
