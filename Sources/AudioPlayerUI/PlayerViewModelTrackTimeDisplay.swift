import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var trackTimeDisplayModes: [TrackTimeDisplayMode] { TrackTimeDisplayMode.allCases }

    public func setTrackTimeDisplayMode(_ mode: TrackTimeDisplayMode) {
        guard mode != trackTimeDisplayMode else { return }
        trackTimeDisplayMode = mode
        persistPlaybackPreferences()
        touch()
    }

    public func cycleTrackTimeDisplayMode() {
        setTrackTimeDisplayMode(trackTimeDisplayMode.next)
    }

    public func isTrackTimeDisplayModeSelected(_ mode: TrackTimeDisplayMode) -> Bool {
        mode == trackTimeDisplayMode
    }

    public func trailingTimeText(scrubProgress: Double? = nil) -> String {
        let position = TrackTimeDisplay.position(forScrubProgress: scrubProgress, currentTime: currentTime, duration: duration)
        let seconds = TrackTimeDisplay.displayedTime(
            mode: trackTimeDisplayMode,
            currentTime: position,
            duration: duration,
            rate: rate.value
        )
        let clock = TimeFormatting.clock(seconds)
        return TrackTimeDisplay.showsMinusSign(mode: trackTimeDisplayMode, duration: duration) ? "-\(clock)" : clock
    }

    public var trackTimeDisplayHelp: String {
        "Showing \(trackTimeDisplayMode.title.lowercased()). Click to show \(trackTimeDisplayMode.next.title.lowercased())"
    }

    public var trackTimeDisplayAccessibilityLabel: String {
        "\(trackTimeDisplayMode.title) \(trailingTimeText())"
    }
}
