import MediaPlayer
import UIKit

/// Lock screen / Control Center: info and remote commands.
@MainActor
final class NowPlayingBridge {
    struct Handlers {
        let play: @MainActor () -> Void
        let pause: @MainActor () -> Void
        let toggle: @MainActor () -> Void
        let next: @MainActor () -> Void
        let previous: @MainActor () -> Void
        let seek: @MainActor (Double) -> Void
    }

    init(handlers: Handlers) {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { _ in MainActor.assumeIsolated { handlers.play() }; return .success }
        center.pauseCommand.addTarget { _ in MainActor.assumeIsolated { handlers.pause() }; return .success }
        center.togglePlayPauseCommand.addTarget { _ in MainActor.assumeIsolated { handlers.toggle() }; return .success }
        center.nextTrackCommand.addTarget { _ in MainActor.assumeIsolated { handlers.next() }; return .success }
        center.previousTrackCommand.addTarget { _ in MainActor.assumeIsolated { handlers.previous() }; return .success }
        center.changePlaybackPositionCommand.addTarget { event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            MainActor.assumeIsolated { handlers.seek(event.positionTime) }
            return .success
        }
    }

    func update(track: Track, elapsed: Double, duration: Double, isPlaying: Bool) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if let image = ArtworkCache.image(for: track.albumKey) {
            info[MPMediaItemPropertyArtwork] = Self.artwork(image)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func clear() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    /// nonisolated: MediaPlayer calls the request handler off the main thread.
    nonisolated private static func artwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}
