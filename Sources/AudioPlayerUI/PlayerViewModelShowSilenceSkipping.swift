import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    var rememberedShowSilenceForCurrentTrack: ShowSilenceSkipping? {
        guard let key = currentShowKey else { return nil }
        return ShowSilenceSkippingLog.entry(forShowKey: key, in: showSilenceSettings)
    }

    public var currentShowHasRememberedSilenceSkipping: Bool {
        rememberedShowSilenceForCurrentTrack != nil
    }

    public var canRememberSilenceSkippingForCurrentShow: Bool {
        guard currentShowKey != nil else { return false }
        guard let remembered = rememberedShowSilenceForCurrentTrack else { return true }
        return remembered.isEnabled != isSilenceSkippingEnabled || remembered.thresholdDBFS != silenceThresholdDBFS
    }

    public var rememberSilenceSkippingForCurrentShowTitle: String {
        let state = isSilenceSkippingEnabled ? "on" : "off"
        guard let name = currentShowName else { return "Remember skip silence \(state) for this show" }
        return "Remember skip silence \(state) for \(name)"
    }

    public var clearSilenceSkippingForCurrentShowTitle: String {
        guard let name = currentShowName else { return "Use default skip silence for this show" }
        return "Use default skip silence for \(name)"
    }

    public var showSilenceSkippingBadgeText: String? {
        guard let remembered = rememberedShowSilenceForCurrentTrack else { return nil }
        return remembered.isEnabled ? "Show skip on" : "Show skip off"
    }

    public var defaultSilenceSkippingLabel: String {
        let state = defaultSilenceSkippingEnabled ? "on" : "off"
        return "Default skip silence \(state), \(SilenceThresholdOption.label(for: defaultSilenceThresholdDBFS))"
    }

    public var showSilenceSkippingStatusText: String? {
        guard let name = currentShowName, let remembered = rememberedShowSilenceForCurrentTrack else { return nil }
        let rememberedState = remembered.isEnabled ? "on" : "off"
        let threshold = SilenceThresholdOption.label(for: remembered.thresholdDBFS)
        if remembered.isEnabled == isSilenceSkippingEnabled, remembered.thresholdDBFS == silenceThresholdDBFS {
            return "\(name) remembers skip silence \(rememberedState) at \(threshold)"
        }
        return "\(name) remembered skip silence \(rememberedState) at \(threshold)"
    }

    public func showSilenceSkippingSummary(for entry: ShowSilenceSkipping) -> String {
        let state = entry.isEnabled ? "on" : "off"
        return "Forget \(entry.showName) (skip silence \(state), \(SilenceThresholdOption.label(for: entry.thresholdDBFS)))"
    }

    @discardableResult
    public func rememberCurrentSilenceSkippingForCurrentShow() -> Bool {
        guard let track = currentTrack,
              let key = ShowIdentity.key(for: track),
              let name = ShowIdentity.name(for: track) else { return false }
        let hadRememberedSetting = currentShowHasRememberedSilenceSkipping
        let updated = ShowSilenceSkippingLog.setting(
            isSilenceSkippingEnabled,
            thresholdDBFS: silenceThresholdDBFS,
            showKey: key,
            showName: name,
            in: showSilenceSettings
        )
        guard updated != showSilenceSettings else { return false }
        showSilenceSettings = updated
        persistShowSilenceSettings()
        if !hadRememberedSetting,
           defaultSilenceSkippingEnabled != defaultSilenceSkippingBeforeCurrentTrackChanges
            || defaultSilenceThresholdDBFS != defaultSilenceThresholdBeforeCurrentTrackChanges {
            defaultSilenceSkippingEnabled = defaultSilenceSkippingBeforeCurrentTrackChanges
            defaultSilenceThresholdDBFS = defaultSilenceThresholdBeforeCurrentTrackChanges
            persistPlaybackPreferences()
        }
        touch()
        return true
    }

    @discardableResult
    public func clearSilenceSkippingForCurrentShow() -> Bool {
        guard let key = currentShowKey, currentShowHasRememberedSilenceSkipping else { return false }
        return clearSilenceSkipping(forShowKey: key)
    }

    @discardableResult
    public func clearSilenceSkipping(forShowKey key: String) -> Bool {
        let updated = ShowSilenceSkippingLog.removing(showKey: key, in: showSilenceSettings)
        guard updated != showSilenceSettings else { return false }
        showSilenceSettings = updated
        persistShowSilenceSettings()
        applySilenceSkippingForCurrentTrack()
        touch()
        return true
    }

    @discardableResult
    public func clearAllShowSilenceSettings() -> Bool {
        guard !showSilenceSettings.isEmpty else { return false }
        showSilenceSettings = []
        persistShowSilenceSettings()
        applySilenceSkippingForCurrentTrack()
        touch()
        return true
    }

    func updateRememberedShowSilenceFromCurrentSettings() -> Bool {
        guard let track = currentTrack,
              let key = ShowIdentity.key(for: track),
              let name = ShowIdentity.name(for: track),
              rememberedShowSilenceForCurrentTrack != nil else { return false }
        let updated = ShowSilenceSkippingLog.setting(
            controller.isSilenceSkippingEnabled,
            thresholdDBFS: controller.silenceSettings.thresholdDBFS,
            showKey: key,
            showName: name,
            in: showSilenceSettings
        )
        if updated != showSilenceSettings {
            showSilenceSettings = updated
            persistShowSilenceSettings()
        }
        return true
    }

    func applyRememberedShowSilenceIfTrackChanged() {
        let id = controller.currentTrack?.id
        guard !hasAppliedSilenceForCurrentTrack || id != silenceAppliedForTrackID else { return }
        hasAppliedSilenceForCurrentTrack = true
        silenceAppliedForTrackID = id
        defaultSilenceSkippingBeforeCurrentTrackChanges = defaultSilenceSkippingEnabled
        defaultSilenceThresholdBeforeCurrentTrackChanges = defaultSilenceThresholdDBFS
        applySilenceSkippingForCurrentTrack()
    }

    func applySilenceSkippingForCurrentTrack() {
        let remembered = rememberedShowSilenceForCurrentTrack
        let enabled = remembered?.isEnabled ?? defaultSilenceSkippingEnabled
        let threshold = remembered?.thresholdDBFS ?? defaultSilenceThresholdDBFS
        if controller.silenceSettings.thresholdDBFS != threshold {
            controller.setSilenceThreshold(dBFS: threshold)
        }
        if controller.isSilenceSkippingEnabled != enabled {
            controller.setSilenceSkipping(enabled: enabled)
        }
    }

    private func persistShowSilenceSettings() {
        libraryStore?.saveShowSilenceSettings(showSilenceSettings)
    }
}
