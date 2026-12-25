import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var isCrossfadeEnabled: Bool { controller.crossfade.isEnabled }

    public var crossfadeLength: TrackCrossfadeLength { controller.crossfade.length }

    public var crossfadeLengthOptions: [TrackCrossfadeLength] { TrackCrossfadeLength.allCases }

    public var crossfadeMenuTitle: String {
        isCrossfadeEnabled ? "Crossfade \(crossfadeLength.title)" : "Crossfade Off"
    }

    public var crossfadeMenuHelp: String {
        guard isCrossfadeEnabled else { return "Crossfade is off" }
        return "Fades out the last \(crossfadeLength.title) of a track and fades in the next track"
    }

    public var crossfadeStatusText: String? {
        guard isCrossfadeEnabled else { return nil }
        if controller.isCrossfadingIn { return "Fading in \(crossfadePercentText)" }
        if controller.isCrossfadingOut { return "Crossfading out \(crossfadePercentText)" }
        return nil
    }

    public var crossfadePercentText: String {
        "\(Int((controller.crossfadeGain * 100).rounded()))%"
    }

    public func setCrossfade(enabled: Bool) {
        guard enabled != isCrossfadeEnabled else { return }
        controller.setCrossfade(enabled: enabled)
        persistPlaybackPreferences()
        touch()
    }

    public func toggleCrossfade() {
        setCrossfade(enabled: !isCrossfadeEnabled)
    }

    @discardableResult
    public func setCrossfadeLength(_ length: TrackCrossfadeLength) -> Bool {
        let changed = length != crossfadeLength
        controller.setCrossfadeLength(length)
        if !isCrossfadeEnabled {
            controller.setCrossfade(enabled: true)
        }
        persistPlaybackPreferences()
        touch()
        return changed || isCrossfadeEnabled
    }

    public func isCrossfadeLengthSelected(_ length: TrackCrossfadeLength) -> Bool {
        isCrossfadeEnabled && crossfadeLength == length
    }
}
