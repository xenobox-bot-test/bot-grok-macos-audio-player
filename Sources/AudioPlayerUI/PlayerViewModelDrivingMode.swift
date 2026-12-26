import AppKit
import Foundation
import SwiftUI
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    private func persistDrivingModeSettings() {
        drivingModeStore?.saveDrivingModeSettings(drivingModeSettings)
    }

    private func updateDrivingModeSettings(_ transform: (inout DrivingModeSettings) -> Void) {
        var updated = drivingModeSettings
        transform(&updated)
        guard updated != drivingModeSettings else { return }
        let wasKeepingAwake = drivingModeKeepsScreenAwake
        drivingModeSettings = updated
        persistDrivingModeSettings()
        drivingModeStatusText = drivingModeSettings.summary
        if wasKeepingAwake != drivingModeKeepsScreenAwake {
            refreshDrivingModeScreenAwake()
        }
    }

    public var isDrivingModeActive: Bool {
        drivingModeSettings.isActive
    }

    public var drivingModeKeepsScreenAwake: Bool {
        drivingModeSettings.isActive && drivingModeSettings.keepsScreenAwake
    }

    public var drivingModeButtonTitle: String {
        isDrivingModeActive ? "Driving Mode On" : "Driving Mode"
    }

    public var drivingModeSummaryText: String {
        drivingModeSettings.summary
    }

    public var drivingModeTitleText: String {
        currentTrack?.title ?? "Nothing Playing"
    }

    public var drivingModeSubtitleText: String {
        guard let currentTrack else { return "Choose a track from the library to start listening" }
        let show = currentTrack.album ?? currentTrack.displayArtist
        return show
    }

    public var drivingModeElapsedText: String {
        DrivingModeProgress.clock(currentTrack == nil ? 0 : currentTime)
    }

    public var drivingModeRemainingText: String {
        guard currentTrack != nil else { return "-0:00" }
        return "-" + DrivingModeProgress.clock(DrivingModeProgress.remaining(currentTime: currentTime, duration: duration))
    }

    public var drivingModeProgressFraction: Double {
        guard currentTrack != nil else { return 0 }
        return DrivingModeProgress.fraction(currentTime: currentTime, duration: duration)
    }

    public var drivingModeCanSeek: Bool {
        currentTrack != nil && duration > 0
    }

    public var drivingModePlayPauseSymbolName: String {
        isPlaying ? "pause.fill" : "play.fill"
    }

    public var drivingModePlayPauseTitle: String {
        isPlaying ? "Pause" : "Play"
    }

    public var drivingModeBackwardSymbolName: String {
        drivingModeSettings.skipInterval.backwardSymbolName
    }

    public var drivingModeForwardSymbolName: String {
        drivingModeSettings.skipInterval.forwardSymbolName
    }

    public var drivingModeUpcomingTracks: [AudioTrack] {
        guard drivingModeSettings.showsUpcomingTracks else { return [] }
        return Array(upNextTracks.prefix(drivingModeSettings.upcomingTrackLimit))
    }

    public var drivingModeUpcomingSummaryText: String {
        let count = upNextCount
        if count == 0 { return "Nothing Up Next" }
        return count == 1 ? "1 track Up Next" : "\(count) tracks Up Next"
    }

    public var drivingModeTextMultiplier: Double {
        drivingModeSettings.textScale.multiplier
    }

    public var drivingModeBackgroundColor: Color {
        drivingModeSettings.usesHighContrast ? .black : Color(nsColor: .windowBackgroundColor)
    }

    public var drivingModeForegroundColor: Color {
        drivingModeSettings.usesHighContrast ? .white : .primary
    }

    public var drivingModeSecondaryColor: Color {
        drivingModeSettings.usesHighContrast ? Color.white.opacity(0.75) : .secondary
    }

    public var drivingModeControlTint: Color {
        drivingModeSettings.usesHighContrast ? .yellow : .accentColor
    }

    public func presentDrivingModeSettings() {
        isDrivingModeSettingsPresented = true
    }

    public func closeDrivingModeSettings() {
        isDrivingModeSettingsPresented = false
    }

    public func dismissDrivingModeRecoveryWarning() {
        drivingModeRecoveryWarningText = nil
    }

    @discardableResult
    public func setDrivingModeActive(_ active: Bool) -> Bool {
        guard active != drivingModeSettings.isActive else { return false }
        drivingModeSettings.isActive = active
        persistDrivingModeSettings()
        drivingModeStatusText = active ? "Driving Mode on" : "Driving Mode off"
        refreshDrivingModeScreenAwake()
        return true
    }

    @discardableResult
    public func enterDrivingMode() -> Bool {
        isDrivingModeSettingsPresented = false
        return setDrivingModeActive(true)
    }

    @discardableResult
    public func exitDrivingMode() -> Bool {
        setDrivingModeActive(false)
    }

    @discardableResult
    public func toggleDrivingMode() -> Bool {
        setDrivingModeActive(!drivingModeSettings.isActive)
    }

    public func setDrivingModeSkipInterval(_ interval: DrivingModeSkipInterval) {
        updateDrivingModeSettings { $0.skipInterval = interval }
    }

    public func setDrivingModeTextScale(_ scale: DrivingModeTextScale) {
        updateDrivingModeSettings { $0.textScale = scale }
    }

    public func setDrivingModeHighContrast(_ enabled: Bool) {
        updateDrivingModeSettings { $0.usesHighContrast = enabled }
    }

    public func setDrivingModeShowsUpcomingTracks(_ enabled: Bool) {
        updateDrivingModeSettings { $0.showsUpcomingTracks = enabled }
    }

    public func setDrivingModeUpcomingTrackLimit(_ limit: Int) {
        updateDrivingModeSettings { $0.upcomingTrackLimit = DrivingModeSettings.clampedUpcomingTrackLimit(limit) }
    }

    public func setDrivingModeKeepsScreenAwake(_ enabled: Bool) {
        updateDrivingModeSettings { $0.keepsScreenAwake = enabled }
    }

    @discardableResult
    public func resetDrivingModePreferences() -> Bool {
        guard drivingModeSettings.hasCustomPreferences else { return false }
        var reset = DrivingModeSettings.standard
        reset.isActive = drivingModeSettings.isActive
        drivingModeSettings = reset
        persistDrivingModeSettings()
        drivingModeStatusText = "Driving Mode settings reset to defaults"
        refreshDrivingModeScreenAwake()
        return true
    }

    @discardableResult
    public func drivingModeTogglePlayPause() -> Bool {
        togglePlayPause()
    }

    @discardableResult
    public func drivingModeSkipBackward() -> Bool {
        guard currentTrack != nil else { return false }
        return skip(by: -drivingModeSettings.skipInterval.seconds)
    }

    @discardableResult
    public func drivingModeSkipForward() -> Bool {
        guard currentTrack != nil else { return false }
        return skip(by: drivingModeSettings.skipInterval.seconds)
    }

    @discardableResult
    public func drivingModeNextTrack() -> Bool {
        if case .moved = next() { return true }
        return false
    }

    @discardableResult
    public func drivingModePreviousTrack() -> Bool {
        if case .moved = previous() { return true }
        return false
    }

    @discardableResult
    public func drivingModeSeek(toProgress fraction: Double) -> Bool {
        guard drivingModeCanSeek else { return false }
        return seek(toProgress: fraction)
    }

    public func refreshDrivingModeScreenAwake() {
        if drivingModeKeepsScreenAwake {
            guard drivingModeScreenAwakeActivity == nil else { return }
            drivingModeScreenAwakeActivity = ProcessInfo.processInfo.beginActivity(
                options: [.idleDisplaySleepDisabled, .userInitiated],
                reason: "Driving Mode keeps the screen awake"
            )
        } else if let activity = drivingModeScreenAwakeActivity {
            ProcessInfo.processInfo.endActivity(activity)
            drivingModeScreenAwakeActivity = nil
        }
    }

    public var isDrivingModeHoldingScreenAwake: Bool {
        drivingModeScreenAwakeActivity != nil
    }
}
