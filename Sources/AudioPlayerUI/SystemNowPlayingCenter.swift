import AppKit
import Foundation
import MediaPlayer
import AudioPlayerCore

@MainActor
public final class SystemNowPlayingCenter: NowPlayingPublishing {
    private var handler: (@MainActor (RemotePlaybackCommand) -> Bool)?
    private var registeredTargets: [(MPRemoteCommand, Any)] = []
    private var remoteCommandsEnabled = false
    private var skipForwardSeconds = 0
    private var skipBackwardSeconds = 0
    private var artworkCache: (data: Data, artwork: MPMediaItemArtwork)?

    public init() {}

    public func setRemoteCommandHandler(_ handler: @escaping @MainActor (RemotePlaybackCommand) -> Bool) {
        self.handler = handler
        registerTargetsIfNeeded()
    }

    public func publish(_ info: NowPlayingInfo?) {
        let center = MPNowPlayingInfoCenter.default()
        guard let info else {
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            return
        }
        var dictionary: [String: Any] = [
            MPMediaItemPropertyTitle: info.title,
            MPMediaItemPropertyPlaybackDuration: info.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: info.elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: info.playbackRate,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]
        if !info.artist.isEmpty {
            dictionary[MPMediaItemPropertyArtist] = info.artist
        }
        if !info.album.isEmpty {
            dictionary[MPMediaItemPropertyAlbumTitle] = info.album
        }
        if let data = info.artworkData, let artwork = artwork(for: data) {
            dictionary[MPMediaItemPropertyArtwork] = artwork
        }
        center.nowPlayingInfo = dictionary
        center.playbackState = info.isPlaying ? .playing : .paused
    }

    public func setRemoteCommandsEnabled(_ enabled: Bool, skipForwardSeconds: Int, skipBackwardSeconds: Int) {
        registerTargetsIfNeeded()
        let center = MPRemoteCommandCenter.shared()
        remoteCommandsEnabled = enabled
        for command in [center.playCommand, center.pauseCommand, center.togglePlayPauseCommand, center.nextTrackCommand, center.previousTrackCommand, center.skipForwardCommand, center.skipBackwardCommand, center.changePlaybackPositionCommand] {
            command.isEnabled = enabled
        }
        if self.skipForwardSeconds != skipForwardSeconds {
            self.skipForwardSeconds = skipForwardSeconds
            center.skipForwardCommand.preferredIntervals = [NSNumber(value: skipForwardSeconds)]
        }
        if self.skipBackwardSeconds != skipBackwardSeconds {
            self.skipBackwardSeconds = skipBackwardSeconds
            center.skipBackwardCommand.preferredIntervals = [NSNumber(value: skipBackwardSeconds)]
        }
    }

    private func artwork(for data: Data) -> MPMediaItemArtwork? {
        if let artworkCache, artworkCache.data == data {
            return artworkCache.artwork
        }
        guard let image = NSImage(data: data) else { return nil }
        let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        artworkCache = (data, artwork)
        return artwork
    }

    private func registerTargetsIfNeeded() {
        guard registeredTargets.isEmpty else { return }
        let center = MPRemoteCommandCenter.shared()
        add(center.playCommand) { _ in .play }
        add(center.pauseCommand) { _ in .pause }
        add(center.togglePlayPauseCommand) { _ in .togglePlayPause }
        add(center.nextTrackCommand) { _ in .nextTrack }
        add(center.previousTrackCommand) { _ in .previousTrack }
        add(center.skipForwardCommand) { _ in .skipForward }
        add(center.skipBackwardCommand) { _ in .skipBackward }
        add(center.changePlaybackPositionCommand) { event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else { return nil }
            return .seek(positionEvent.positionTime)
        }
    }

    private func add(_ command: MPRemoteCommand, map: @escaping (MPRemoteCommandEvent) -> RemotePlaybackCommand?) {
        let target = command.addTarget { [weak self] event in
            guard let command = map(event) else { return .commandFailed }
            let box = RemoteCommandResultBox()
            let deliver = {
                MainActor.assumeIsolated {
                    guard let self, self.remoteCommandsEnabled, let handler = self.handler else {
                        box.status = .commandFailed
                        return
                    }
                    box.status = handler(command) ? .success : .noSuchContent
                }
            }
            if Thread.isMainThread {
                deliver()
            } else {
                DispatchQueue.main.sync(execute: deliver)
            }
            return box.status
        }
        registeredTargets.append((command, target))
    }
}

private final class RemoteCommandResultBox: @unchecked Sendable {
    var status: MPRemoteCommandHandlerStatus = .commandFailed
}
