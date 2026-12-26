import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public var miniPlayerBackwardSkipSeconds: Int {
        MiniPlayerSkipTrim.effectiveSkipSeconds(
            stored: miniPlayerSettings.backwardSkipSeconds,
            shared: miniPlayerSettings.skipInterval
        )
    }

    public var miniPlayerForwardSkipSeconds: Int {
        MiniPlayerSkipTrim.effectiveSkipSeconds(
            stored: miniPlayerSettings.forwardSkipSeconds,
            shared: miniPlayerSettings.skipInterval
        )
    }

    public var miniPlayerSkipTrimPresets: [Int] { MiniPlayerSkipTrim.skipPresets }

    public var miniPlayerTrimPresets: [TimeInterval] { MiniPlayerSkipTrim.trimPresets }

    public var miniPlayerUsesSharedSkipInterval: Bool {
        miniPlayerSettings.backwardSkipSeconds == nil && miniPlayerSettings.forwardSkipSeconds == nil
    }

    public var miniPlayerSkipTrimSummaryText: String {
        MiniPlayerSkipTrimText.skipSummary(
            backwardSeconds: miniPlayerBackwardSkipSeconds,
            forwardSeconds: miniPlayerForwardSkipSeconds
        )
    }

    public var miniPlayerCanEditTrim: Bool {
        canEditTrimForCurrentShow
    }

    public var miniPlayerTrimUnavailableText: String? {
        guard currentTrack != nil else { return MiniPlayerSkipTrimText.noTrack }
        guard canEditTrimForCurrentShow else { return MiniPlayerSkipTrimText.noShow }
        return nil
    }

    public var miniPlayerPlayableRangeText: String {
        guard currentTrack != nil, controller.duration > 0 else { return MiniPlayerSkipTrimText.rangeUnknown }
        return MiniPlayerSkipTrim.playableRangeText(
            introSeconds: currentShowIntroSeconds,
            outroSeconds: currentShowOutroSeconds,
            duration: controller.duration
        )
    }

    public var miniPlayerSkipTrimBadgeText: String {
        let highlighted = miniPlayerSkipTrimIsHighlighted
        guard highlighted else { return MiniPlayerSkipTrimText.idleBadge }
        return MiniPlayerSkipTrim.badgeText(
            backwardSeconds: miniPlayerBackwardSkipSeconds,
            forwardSeconds: miniPlayerForwardSkipSeconds,
            introSeconds: currentShowIntroSeconds,
            outroSeconds: currentShowOutroSeconds
        )
    }

    public var miniPlayerSkipTrimIsHighlighted: Bool {
        MiniPlayerSkipTrim.isHighlighted(
            backwardSeconds: miniPlayerBackwardSkipSeconds,
            forwardSeconds: miniPlayerForwardSkipSeconds,
            shared: miniPlayerSettings.skipInterval,
            introSeconds: currentShowIntroSeconds,
            outroSeconds: currentShowOutroSeconds
        )
    }

    public var miniPlayerSkipTrimButtonHelp: String {
        "\(MiniPlayerSkipTrimText.title), \(miniPlayerSkipTrimSummaryText)"
    }

    public var miniPlayerSkipTrimTitle: String {
        guard let name = currentShowName else { return MiniPlayerSkipTrimText.title }
        return "\(MiniPlayerSkipTrimText.title) for \(name)"
    }

    public func miniPlayerSkipSeconds(for direction: MiniPlayerSkipDirection) -> Int {
        direction == .backward ? miniPlayerBackwardSkipSeconds : miniPlayerForwardSkipSeconds
    }

    public func isMiniPlayerSkipSelected(_ seconds: Int, direction: MiniPlayerSkipDirection) -> Bool {
        miniPlayerSkipSeconds(for: direction) == seconds
    }

    var miniPlayerSkipTrimSignature: String {
        "\(miniPlayerBackwardSkipSeconds)|\(miniPlayerForwardSkipSeconds)|\(currentShowIntroSeconds)|\(currentShowOutroSeconds)"
    }

    public var miniPlayerSkipTrimStatusText: String? {
        guard let status = storedMiniPlayerSkipTrimStatus else { return nil }
        guard status.trackID == currentTrack?.id else { return nil }
        guard status.signature == miniPlayerSkipTrimSignature else { return nil }
        return status.text
    }

    func recordMiniPlayerSkipTrimStatus(_ text: String) {
        storedMiniPlayerSkipTrimStatus = (currentTrack?.id, miniPlayerSkipTrimSignature, text)
    }

    public func dismissMiniPlayerSkipTrimStatus() {
        guard storedMiniPlayerSkipTrimStatus != nil else { return }
        storedMiniPlayerSkipTrimStatus = nil
        touch()
    }

    private func storeMiniPlayerSkipSeconds(backward: Int?, forward: Int?) {
        miniPlayerSettings.backwardSkipSeconds = MiniPlayerSkipTrim.storedSkipSeconds(backward)
        miniPlayerSettings.forwardSkipSeconds = MiniPlayerSkipTrim.storedSkipSeconds(forward)
        miniPlayerStore?.saveMiniPlayerSettings(miniPlayerSettings)
    }

    @discardableResult
    public func setMiniPlayerSkipSeconds(_ seconds: Int, direction: MiniPlayerSkipDirection) -> Bool {
        defer { touch() }
        guard SkipInterval.presets.contains(seconds) else { return false }
        guard miniPlayerSkipSeconds(for: direction) != seconds else { return false }
        switch direction {
        case .backward:
            storeMiniPlayerSkipSeconds(backward: seconds, forward: miniPlayerSettings.forwardSkipSeconds)
        case .forward:
            storeMiniPlayerSkipSeconds(backward: miniPlayerSettings.backwardSkipSeconds, forward: seconds)
        }
        recordMiniPlayerSkipTrimStatus(MiniPlayerSkipTrimText.skipChangedStatus(direction: direction, seconds: seconds))
        return true
    }

    public var canResetMiniPlayerSkipToSharedInterval: Bool {
        !miniPlayerUsesSharedSkipInterval
    }

    @discardableResult
    public func resetMiniPlayerSkipToSharedInterval() -> Bool {
        defer { touch() }
        guard canResetMiniPlayerSkipToSharedInterval else { return false }
        storeMiniPlayerSkipSeconds(backward: nil, forward: nil)
        recordMiniPlayerSkipTrimStatus(MiniPlayerSkipTrimText.skipResetStatus)
        return true
    }

    public func isMiniPlayerIntroPresetSelected(_ seconds: TimeInterval) -> Bool {
        currentShowIntroSeconds == seconds
    }

    public func isMiniPlayerOutroPresetSelected(_ seconds: TimeInterval) -> Bool {
        currentShowOutroSeconds == seconds
    }

    @discardableResult
    public func setMiniPlayerIntroSkip(_ seconds: TimeInterval) -> Bool {
        defer { touch() }
        guard canEditTrimForCurrentShow else {
            recordMiniPlayerSkipTrimStatus(miniPlayerTrimUnavailableText ?? MiniPlayerSkipTrimText.noShow)
            return false
        }
        guard seconds.isFinite, seconds >= 0 else { return false }
        if let rejected = MiniPlayerSkipTrim.rejectedIntroText(introSeconds: seconds, outroSeconds: currentShowOutroSeconds, duration: controller.duration) {
            recordMiniPlayerSkipTrimStatus(rejected)
            return false
        }
        guard setIntroSkipForCurrentShow(seconds) else { return false }
        if seconds > 0 {
            recordMiniPlayerSkipTrimStatus(MiniPlayerSkipTrimText.introSetStatus(seconds))
        } else {
            recordMiniPlayerSkipTrimStatus(MiniPlayerSkipTrimText.introClearedStatus)
        }
        return true
    }

    @discardableResult
    public func setMiniPlayerOutroSkip(_ seconds: TimeInterval) -> Bool {
        defer { touch() }
        guard canEditTrimForCurrentShow else {
            recordMiniPlayerSkipTrimStatus(miniPlayerTrimUnavailableText ?? MiniPlayerSkipTrimText.noShow)
            return false
        }
        guard seconds.isFinite, seconds >= 0 else { return false }
        if let rejected = MiniPlayerSkipTrim.rejectedOutroText(outroSeconds: seconds, introSeconds: currentShowIntroSeconds, duration: controller.duration) {
            recordMiniPlayerSkipTrimStatus(rejected)
            return false
        }
        guard setOutroSkipForCurrentShow(seconds) else { return false }
        if seconds > 0 {
            recordMiniPlayerSkipTrimStatus(MiniPlayerSkipTrimText.outroSetStatus(seconds))
        } else {
            recordMiniPlayerSkipTrimStatus(MiniPlayerSkipTrimText.outroClearedStatus)
        }
        return true
    }

    public var canSetMiniPlayerIntroToNow: Bool {
        canUseCurrentTimeForIntro
    }

    public var canSetMiniPlayerOutroFromNow: Bool {
        canUseCurrentTimeForOutro
    }

    @discardableResult
    public func setMiniPlayerIntroSkipToNow() -> Bool {
        defer { touch() }
        guard canSetMiniPlayerIntroToNow else { return false }
        let seconds = controller.currentTime.rounded()
        if let rejected = MiniPlayerSkipTrim.rejectedIntroText(introSeconds: seconds, outroSeconds: currentShowOutroSeconds, duration: controller.duration) {
            recordMiniPlayerSkipTrimStatus(rejected)
            return false
        }
        guard setIntroSkipForCurrentShow(seconds) else { return false }
        recordMiniPlayerSkipTrimStatus(MiniPlayerSkipTrimText.introSetStatus(currentShowIntroSeconds))
        return true
    }

    @discardableResult
    public func setMiniPlayerOutroSkipFromNow() -> Bool {
        defer { touch() }
        guard canSetMiniPlayerOutroFromNow else { return false }
        let seconds = (controller.duration - controller.currentTime).rounded()
        if let rejected = MiniPlayerSkipTrim.rejectedOutroText(outroSeconds: seconds, introSeconds: currentShowIntroSeconds, duration: controller.duration) {
            recordMiniPlayerSkipTrimStatus(rejected)
            return false
        }
        guard setOutroSkipForCurrentShow(seconds) else { return false }
        recordMiniPlayerSkipTrimStatus(MiniPlayerSkipTrimText.outroSetStatus(currentShowOutroSeconds))
        return true
    }

    public var canClearMiniPlayerIntroSkip: Bool {
        currentShowIntroSeconds > 0
    }

    public var canClearMiniPlayerOutroSkip: Bool {
        currentShowOutroSeconds > 0
    }

    public var canClearMiniPlayerTrim: Bool {
        currentShowHasTrim
    }

    @discardableResult
    public func clearMiniPlayerIntroSkip() -> Bool {
        setMiniPlayerIntroSkip(0)
    }

    @discardableResult
    public func clearMiniPlayerOutroSkip() -> Bool {
        setMiniPlayerOutroSkip(0)
    }

    @discardableResult
    public func clearMiniPlayerTrim() -> Bool {
        defer { touch() }
        guard clearTrimForCurrentShow() else { return false }
        recordMiniPlayerSkipTrimStatus(MiniPlayerSkipTrimText.trimClearedStatus)
        return true
    }
}
