import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public var isNowPlayingAvailable: Bool {
        nowPlayingCenter != nil
    }

    public var nowPlayingPreferences: NowPlayingPreferences {
        NowPlayingPreferences(
            showsInNowPlaying: showsInNowPlaying,
            acceptsRemoteCommands: acceptsRemoteCommands
        )
    }

    public var nowPlayingStatusText: String {
        NowPlayingText.status(
            isAvailable: isNowPlayingAvailable,
            preferences: nowPlayingPreferences,
            info: currentNowPlayingInfo()
        )
    }

    public var nowPlayingButtonTitle: String {
        NowPlayingText.buttonTitle(preferences: nowPlayingPreferences)
    }

    public var nowPlayingSymbolName: String {
        NowPlayingText.symbolName(preferences: nowPlayingPreferences)
    }

    public func currentNowPlayingInfo() -> NowPlayingInfo? {
        guard let track = currentTrack else { return nil }
        let artwork = currentTrackArtworkTrackID == track.id ? currentTrackArtwork?.data : nil
        return NowPlayingInfo(
            trackID: track.id,
            title: displayTitle(for: track),
            artist: displayArtist(for: track),
            album: nowPlayingAlbum(for: track),
            duration: duration,
            elapsed: currentTime,
            playbackRate: Double(rate.value),
            isPlaying: isPlaying,
            artworkData: artwork
        )
    }

    public func setShowsInNowPlaying(_ enabled: Bool) {
        guard enabled != showsInNowPlaying else { return }
        showsInNowPlaying = enabled
        persistNowPlayingPreferences()
        syncNowPlaying(force: true)
    }

    public func setAcceptsRemoteCommands(_ enabled: Bool) {
        guard enabled != acceptsRemoteCommands else { return }
        acceptsRemoteCommands = enabled
        persistNowPlayingPreferences()
        syncNowPlaying(force: true)
    }

    @discardableResult
    public func handleRemotePlaybackCommand(_ command: RemotePlaybackCommand) -> Bool {
        guard acceptsRemoteCommands else { return false }
        let handled: Bool
        switch command {
        case .play:
            if controller.isPauseFadingOut {
                handled = controller.play()
            } else {
                handled = isPlaying || (currentTrack != nil && togglePlayPause())
            }
        case .pause:
            if controller.isPauseFadingOut {
                handled = controller.pauseNowEndingFadeOut()
            } else {
                handled = !isPlaying || togglePlayPause()
            }
        case .togglePlayPause:
            handled = currentTrack != nil && togglePlayPause()
        case .nextTrack:
            if case .moved = next() { handled = true } else { handled = false }
        case .previousTrack:
            if case .moved = previous() { handled = true } else { handled = false }
        case .skipForward:
            handled = currentTrack != nil && skipForward()
        case .skipBackward:
            handled = currentTrack != nil && skipBackward()
        case let .seek(time):
            handled = currentTrack != nil && time.isFinite && seek(to: time)
        }
        syncNowPlaying(force: true)
        return handled
    }

    func startNowPlaying() {
        guard let nowPlayingCenter else { return }
        nowPlayingCenter.setRemoteCommandHandler { [weak self] command in
            self?.handleRemotePlaybackCommand(command) ?? false
        }
        syncNowPlaying(force: true)
    }

    func syncNowPlaying(force: Bool = false) {
        guard let nowPlayingCenter else { return }
        let info = showsInNowPlaying ? currentNowPlayingInfo() : nil
        if force || NowPlayingChange.shouldPublish(previous: lastPublishedNowPlaying, next: info) || !hasPublishedNowPlaying {
            nowPlayingCenter.publish(info)
            lastPublishedNowPlaying = info
            hasPublishedNowPlaying = true
        }
        if lastRemoteCommandsEnabled != acceptsRemoteCommands
            || lastRemoteSkipForwardSeconds != forwardSkipSeconds
            || lastRemoteSkipBackwardSeconds != backwardSkipSeconds {
            nowPlayingCenter.setRemoteCommandsEnabled(
                acceptsRemoteCommands,
                skipForwardSeconds: forwardSkipSeconds,
                skipBackwardSeconds: backwardSkipSeconds
            )
            lastRemoteCommandsEnabled = acceptsRemoteCommands
            lastRemoteSkipForwardSeconds = forwardSkipSeconds
            lastRemoteSkipBackwardSeconds = backwardSkipSeconds
        }
    }

    private func nowPlayingAlbum(for track: AudioTrack) -> String {
        let album = track.album ?? ""
        guard let chapter = activeChapter, !chapter.title.isEmpty else { return album }
        return album.isEmpty ? chapter.title : "\(album), \(chapter.title)"
    }

    private func persistNowPlayingPreferences() {
        nowPlayingPreferencesStore?.saveNowPlayingPreferences(nowPlayingPreferences)
    }
}
