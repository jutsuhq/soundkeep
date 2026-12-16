import MediaPlayer

/// Lock screen and Control Center: shows the current track and forwards the remote commands to the player.
@MainActor
final class NowPlaying {
    private let center = MPNowPlayingInfoCenter.default()
    private var isPlaying = false

    init(play: @escaping () -> Void, pause: @escaping () -> Void, next: @escaping () -> Void,
         previous: @escaping () -> Void, seek: @escaping (TimeInterval) -> Void) {
        let remote = MPRemoteCommandCenter.shared()
        center.playbackState = .paused
        register(remote.playCommand) { play() }
        register(remote.pauseCommand) { pause() }
        register(remote.togglePlayPauseCommand) { [weak self] in
            if self?.isPlaying == true { pause() } else { play() }
        }
        register(remote.nextTrackCommand) { next() }
        register(remote.previousTrackCommand) { previous() }

        remote.changePlaybackPositionCommand.isEnabled = true
        remote.changePlaybackPositionCommand.addTarget { event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            seek(event.positionTime)
            return .success
        }
    }

    func update(title: String, artist: String, duration: TimeInterval, time: TimeInterval, rate: Float, artwork: UIImage?) {
        isPlaying = rate > 0
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: artist,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: time,
            MPNowPlayingInfoPropertyPlaybackRate: Double(rate),
        ]
        if let artwork {
            let size = artwork.size
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: size) { @Sendable _ in artwork }
        }
        center.nowPlayingInfo = info
        center.playbackState = rate > 0 ? .playing : .paused
    }

    func clear() {
        isPlaying = false
        center.nowPlayingInfo = nil
        center.playbackState = .stopped
    }

    private func register(_ command: MPRemoteCommand, _ action: @escaping () -> Void) {
        command.isEnabled = true
        command.addTarget { _ in
            action()
            return .success
        }
    }
}
