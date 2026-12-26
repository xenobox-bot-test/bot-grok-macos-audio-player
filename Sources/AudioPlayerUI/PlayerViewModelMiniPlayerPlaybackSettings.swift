import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public var miniPlayerPlaybackSettingsStatusText: String? {
        guard let status = storedMiniPlayerPlaybackSettingsStatus else { return nil }
        guard MiniPlayerPlaybackSettingsMath.sameRate(status.rate, rate.value) else { return nil }
        guard status.silenceSkipping == isSilenceSkippingEnabled else { return nil }
        guard status.trackID == currentTrack?.id else { return nil }
        return status.text
    }

    func recordMiniPlayerPlaybackSettingsStatus(_ text: String) {
        storedMiniPlayerPlaybackSettingsStatus = (rate.value, isSilenceSkippingEnabled, currentTrack?.id, text)
    }

    public var miniPlayerSpeedChoices: [MiniPlayerSpeedChoice] {
        MiniPlayerPlaybackSettingsMath.choices(current: rate.value)
    }

    public var miniPlayerPlaybackSettingsBadgeText: String {
        MiniPlayerPlaybackSettingsText.badgeText(rate: rate.value, silenceSkipping: isSilenceSkippingEnabled)
    }

    public var miniPlayerPlaybackSettingsIsHighlighted: Bool {
        MiniPlayerPlaybackSettingsMath.isHighlighted(rate: rate.value, silenceSkipping: isSilenceSkippingEnabled)
    }

    public var miniPlayerPlaybackSettingsButtonHelp: String {
        MiniPlayerPlaybackSettingsText.buttonHelp(rate: rate.value, silenceSkipping: isSilenceSkippingEnabled)
    }

    public var miniPlayerCurrentSpeedText: String {
        MiniPlayerPlaybackSettingsText.rateLabel(rate.value)
    }

    public var canMakeMiniPlayerSlower: Bool {
        MiniPlayerPlaybackSettingsMath.slowerRate(from: rate.value) != nil
    }

    public var canMakeMiniPlayerFaster: Bool {
        MiniPlayerPlaybackSettingsMath.fasterRate(from: rate.value) != nil
    }

    public var canResetMiniPlayerSpeed: Bool {
        !MiniPlayerPlaybackSettingsMath.sameRate(rate.value, 1.0)
    }

    public var miniPlayerSlowerHelp: String {
        guard let next = MiniPlayerPlaybackSettingsMath.slowerRate(from: rate.value) else {
            return MiniPlayerPlaybackSettingsText.slowestStatus
        }
        return "Slow down to \(MiniPlayerPlaybackSettingsText.rateLabel(next))"
    }

    public var miniPlayerFasterHelp: String {
        guard let next = MiniPlayerPlaybackSettingsMath.fasterRate(from: rate.value) else {
            return MiniPlayerPlaybackSettingsText.fastestStatus
        }
        return "Speed up to \(MiniPlayerPlaybackSettingsText.rateLabel(next))"
    }

    public var canRememberMiniPlayerSpeedForShow: Bool {
        currentShowKey != nil && canRememberSpeedForCurrentShow
    }

    public var miniPlayerRememberSpeedTitle: String {
        MiniPlayerPlaybackSettingsText.rememberShowTitle(showName: currentShowName, rate: rate.value)
    }

    public var miniPlayerRememberedShowSpeedNote: String? {
        guard let name = currentShowName, let remembered = rememberedShowSpeedForCurrentTrack else { return nil }
        return MiniPlayerPlaybackSettingsText.rememberedShowNote(showName: name, rate: remembered.value)
    }

    @discardableResult
    public func chooseMiniPlayerSpeed(_ value: Float) -> Bool {
        let target = PlaybackRate(value).value
        guard !MiniPlayerPlaybackSettingsMath.sameRate(target, rate.value) else {
            recordMiniPlayerPlaybackSettingsStatus(MiniPlayerPlaybackSettingsText.speedAlreadyStatus(rate: rate.value))
            touch()
            return false
        }
        setRate(target)
        recordMiniPlayerPlaybackSettingsStatus(MiniPlayerPlaybackSettingsText.speedChangedStatus(rate: rate.value))
        touch()
        return true
    }

    @discardableResult
    public func makeMiniPlayerSlower() -> Bool {
        guard let next = MiniPlayerPlaybackSettingsMath.slowerRate(from: rate.value) else {
            recordMiniPlayerPlaybackSettingsStatus(MiniPlayerPlaybackSettingsText.slowestStatus)
            touch()
            return false
        }
        return chooseMiniPlayerSpeed(next)
    }

    @discardableResult
    public func makeMiniPlayerFaster() -> Bool {
        guard let next = MiniPlayerPlaybackSettingsMath.fasterRate(from: rate.value) else {
            recordMiniPlayerPlaybackSettingsStatus(MiniPlayerPlaybackSettingsText.fastestStatus)
            touch()
            return false
        }
        return chooseMiniPlayerSpeed(next)
    }

    @discardableResult
    public func resetMiniPlayerSpeed() -> Bool {
        guard canResetMiniPlayerSpeed else {
            recordMiniPlayerPlaybackSettingsStatus(MiniPlayerPlaybackSettingsText.normalAlreadyStatus)
            touch()
            return false
        }
        return chooseMiniPlayerSpeed(1.0)
    }

    @discardableResult
    public func setMiniPlayerSilenceSkipping(_ enabled: Bool) -> Bool {
        guard enabled != isSilenceSkippingEnabled else { return false }
        setSilenceSkipping(enabled: enabled)
        recordMiniPlayerPlaybackSettingsStatus(MiniPlayerPlaybackSettingsText.silenceSkipStatus(enabled: isSilenceSkippingEnabled))
        touch()
        return true
    }

    @discardableResult
    public func rememberMiniPlayerSpeedForShow() -> Bool {
        guard let name = currentShowName, currentShowKey != nil else {
            recordMiniPlayerPlaybackSettingsStatus(MiniPlayerPlaybackSettingsText.rememberNeedsShow)
            touch()
            return false
        }
        let current = rate.value
        guard rememberCurrentSpeedForCurrentShow() else { return false }
        recordMiniPlayerPlaybackSettingsStatus(MiniPlayerPlaybackSettingsText.rememberedShowStatus(showName: name, rate: current))
        touch()
        return true
    }

    public func dismissMiniPlayerPlaybackSettingsStatus() {
        guard storedMiniPlayerPlaybackSettingsStatus != nil else { return }
        storedMiniPlayerPlaybackSettingsStatus = nil
        touch()
    }
}
