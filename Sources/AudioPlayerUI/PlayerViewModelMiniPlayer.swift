import Foundation
import SwiftUI
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    private func persistMiniPlayerSettings() {
        miniPlayerStore?.saveMiniPlayerSettings(miniPlayerSettings)
    }

    private func updateMiniPlayerSettings(_ transform: (inout MiniPlayerSettings) -> Void) {
        var updated = miniPlayerSettings
        transform(&updated)
        guard updated != miniPlayerSettings else { return }
        miniPlayerSettings = updated
        persistMiniPlayerSettings()
        miniPlayerStatusText = miniPlayerSettings.summary
    }

    public var isMiniPlayerOpen: Bool {
        miniPlayerSettings.isOpen
    }

    public var miniPlayerButtonTitle: String {
        isMiniPlayerOpen ? "Mini Player Open" : "Mini Player"
    }

    public var miniPlayerToggleTitle: String {
        isMiniPlayerOpen ? "Close Mini Player" : "Open Mini Player"
    }

    public var miniPlayerSummaryText: String {
        miniPlayerSettings.summary
    }

    public var miniPlayerTitleText: String {
        currentTrack?.title ?? "Nothing Playing"
    }

    public var miniPlayerSubtitleText: String {
        guard let currentTrack else { return "Pick a track in the main window" }
        if let album = currentTrack.album, !album.isEmpty { return album }
        return currentTrack.displayArtist
    }

    public var miniPlayerElapsedText: String {
        MiniPlayerTimeText.clock(currentTrack == nil ? 0 : currentTime)
    }

    public var miniPlayerRemainingText: String {
        guard currentTrack != nil else { return "-0:00" }
        return "-" + MiniPlayerTimeText.clock(MiniPlayerTimeText.remaining(currentTime: currentTime, duration: duration))
    }

    public var miniPlayerProgressFraction: Double {
        guard currentTrack != nil else { return 0 }
        return MiniPlayerTimeText.fraction(currentTime: currentTime, duration: duration)
    }

    public var miniPlayerCanSeek: Bool {
        currentTrack != nil && duration > 0
    }

    public var miniPlayerHasTrack: Bool {
        currentTrack != nil
    }

    public var miniPlayerPlayPauseSymbolName: String {
        isPlaying ? "pause.fill" : "play.fill"
    }

    public var miniPlayerPlayPauseTitle: String {
        isPlaying ? "Pause" : "Play"
    }

    public var miniPlayerBackwardSymbolName: String {
        MiniPlayerSkipTrim.symbolName(backward: true, seconds: miniPlayerBackwardSkipSeconds)
    }

    public var miniPlayerForwardSymbolName: String {
        MiniPlayerSkipTrim.symbolName(backward: false, seconds: miniPlayerForwardSkipSeconds)
    }

    public var miniPlayerWidth: Double {
        miniPlayerSettings.size.width
    }

    public var miniPlayerArtworkSide: Double {
        miniPlayerSettings.size.artworkSide
    }

    public var miniPlayerTitleFontSize: Double {
        miniPlayerSettings.size.titleFontSize
    }

    public var miniPlayerControlSymbolSize: Double {
        miniPlayerSettings.size.controlSymbolSize
    }

    public var miniPlayerStaysOnTop: Bool {
        miniPlayerSettings.staysOnTop
    }

    public var miniPlayerOpacity: Double {
        miniPlayerSettings.opacity
    }

    public var miniPlayerOpacityPercentText: String {
        "\(miniPlayerSettings.opacityPercent)%"
    }

    public var miniPlayerShowsArtwork: Bool {
        miniPlayerSettings.showsArtwork
    }

    public var miniPlayerShowsProgress: Bool {
        miniPlayerSettings.showsProgress
    }

    public var miniPlayerShowsVolume: Bool {
        miniPlayerSettings.showsVolume
    }

    public var miniPlayerShowsUpNext: Bool {
        miniPlayerSettings.showsUpNext
    }

    public var miniPlayerUpNextTracks: [AudioTrack] {
        guard miniPlayerSettings.showsUpNext else { return [] }
        return Array(upNextTracks.prefix(miniPlayerSettings.upNextLimit))
    }

    public var miniPlayerUpNextSummaryText: String {
        let count = upNextCount
        if count == 0 { return "Nothing Up Next" }
        return count == 1 ? "1 track Up Next" : "\(count) tracks Up Next"
    }

    public var miniPlayerVolumeSymbolName: String {
        if volume <= 0 { return "speaker.slash.fill" }
        if volume < 0.5 { return "speaker.wave.1.fill" }
        return "speaker.wave.2.fill"
    }

    public var miniPlayerRateText: String {
        TimeFormatting.rateLabel(rate)
    }

    @discardableResult
    public func setMiniPlayerOpen(_ open: Bool) -> Bool {
        guard open != miniPlayerSettings.isOpen else { return false }
        miniPlayerSettings.isOpen = open
        persistMiniPlayerSettings()
        miniPlayerStatusText = open ? "Mini Player opened" : "Mini Player closed"
        if !open {
            isMiniPlayerOptionsPresented = false
        }
        return true
    }

    @discardableResult
    public func openMiniPlayer() -> Bool {
        setMiniPlayerOpen(true)
    }

    @discardableResult
    public func closeMiniPlayer() -> Bool {
        setMiniPlayerOpen(false)
    }

    @discardableResult
    public func toggleMiniPlayer() -> Bool {
        setMiniPlayerOpen(!miniPlayerSettings.isOpen)
    }

    public func presentMiniPlayerOptions() {
        isMiniPlayerOptionsPresented = true
    }

    public func closeMiniPlayerOptions() {
        isMiniPlayerOptionsPresented = false
    }

    public func dismissMiniPlayerRecoveryWarning() {
        miniPlayerRecoveryWarningText = nil
    }

    public func setMiniPlayerSize(_ size: MiniPlayerSize) {
        updateMiniPlayerSettings { $0.size = size }
    }

    public func setMiniPlayerStaysOnTop(_ enabled: Bool) {
        updateMiniPlayerSettings { $0.staysOnTop = enabled }
    }

    @discardableResult
    public func toggleMiniPlayerStaysOnTop() -> Bool {
        let next = !miniPlayerSettings.staysOnTop
        setMiniPlayerStaysOnTop(next)
        return next
    }

    public func setMiniPlayerOpacity(_ value: Double) {
        updateMiniPlayerSettings { $0.opacity = MiniPlayerSettings.clampedOpacity(value) }
    }

    public func setMiniPlayerSkipInterval(_ interval: MiniPlayerSkipInterval) {
        updateMiniPlayerSettings {
            $0.skipInterval = interval
            $0.backwardSkipSeconds = nil
            $0.forwardSkipSeconds = nil
        }
    }

    public func setMiniPlayerShowsArtwork(_ shows: Bool) {
        updateMiniPlayerSettings { $0.showsArtwork = shows }
    }

    public func setMiniPlayerShowsProgress(_ shows: Bool) {
        updateMiniPlayerSettings { $0.showsProgress = shows }
    }

    public func setMiniPlayerShowsVolume(_ shows: Bool) {
        updateMiniPlayerSettings { $0.showsVolume = shows }
    }

    public func setMiniPlayerShowsUpNext(_ shows: Bool) {
        updateMiniPlayerSettings { $0.showsUpNext = shows }
    }

    public func setMiniPlayerUpNextLimit(_ limit: Int) {
        updateMiniPlayerSettings { $0.upNextLimit = MiniPlayerSettings.clampedUpNextLimit(limit) }
    }

    @discardableResult
    public func resetMiniPlayerPreferences() -> Bool {
        guard miniPlayerSettings.hasCustomPreferences else { return false }
        var reset = MiniPlayerSettings.standard
        reset.isOpen = miniPlayerSettings.isOpen
        miniPlayerSettings = reset
        persistMiniPlayerSettings()
        miniPlayerStatusText = "Mini Player options reset to defaults"
        return true
    }

    @discardableResult
    public func miniPlayerTogglePlayPause() -> Bool {
        guard currentTrack != nil else { return false }
        return togglePlayPause()
    }

    @discardableResult
    public func miniPlayerSkipBackward() -> Bool {
        guard currentTrack != nil else { return false }
        return skip(by: -TimeInterval(miniPlayerBackwardSkipSeconds))
    }

    @discardableResult
    public func miniPlayerSkipForward() -> Bool {
        guard currentTrack != nil else { return false }
        return skip(by: TimeInterval(miniPlayerForwardSkipSeconds))
    }

    @discardableResult
    public func miniPlayerNextTrack() -> Bool {
        if case .moved = next() { return true }
        return false
    }

    @discardableResult
    public func miniPlayerPreviousTrack() -> Bool {
        if case .moved = previous() { return true }
        return false
    }

    @discardableResult
    public func miniPlayerSeek(toProgress fraction: Double) -> Bool {
        guard miniPlayerCanSeek else { return false }
        return seek(toProgress: fraction)
    }

    @discardableResult
    public func miniPlayerSetVolume(_ value: Double) -> Bool {
        guard value.isFinite else { return false }
        setVolume(Float(min(max(value, 0), 1)))
        return true
    }

    @discardableResult
    public func miniPlayerPlayUpNextTrack(_ trackID: UUID) -> Bool {
        guard upNextTracks.contains(where: { $0.id == trackID }) else { return false }
        return playFromLibrary(trackID: trackID)
    }
}
