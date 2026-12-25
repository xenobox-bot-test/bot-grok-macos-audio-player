import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    var rememberedShowSkipIntervalForCurrentTrack: ShowSkipInterval? {
        guard let key = currentShowKey else { return nil }
        return ShowSkipIntervalLog.entry(forShowKey: key, in: showSkipIntervals)
    }

    public var currentShowHasRememberedSkipIntervals: Bool {
        rememberedShowSkipIntervalForCurrentTrack != nil
    }

    public var canRememberSkipIntervalsForCurrentShow: Bool {
        guard currentShowKey != nil else { return false }
        guard let remembered = rememberedShowSkipIntervalForCurrentTrack else { return true }
        return remembered.backwardSeconds != backwardSkipSeconds || remembered.forwardSeconds != forwardSkipSeconds
    }

    public var rememberSkipIntervalsForCurrentShowTitle: String {
        let intervals = "back \(backwardSkipSeconds)s, forward \(forwardSkipSeconds)s"
        guard let name = currentShowName else { return "Remember skip intervals \(intervals) for this show" }
        return "Remember skip intervals \(intervals) for \(name)"
    }

    public var clearSkipIntervalsForCurrentShowTitle: String {
        guard let name = currentShowName else { return "Use default skip intervals for this show" }
        return "Use default skip intervals for \(name)"
    }

    public var showSkipIntervalBadgeText: String? {
        guard let remembered = rememberedShowSkipIntervalForCurrentTrack else { return nil }
        return "Show -\(remembered.backwardSeconds)s/+\(remembered.forwardSeconds)s"
    }

    public var defaultSkipIntervalsLabel: String {
        "Default skip back \(defaultBackwardSkipSeconds)s, forward \(defaultForwardSkipSeconds)s"
    }

    public var showSkipIntervalStatusText: String? {
        guard let name = currentShowName, let remembered = rememberedShowSkipIntervalForCurrentTrack else { return nil }
        return "\(name) uses skip back \(remembered.backwardSeconds)s and forward \(remembered.forwardSeconds)s"
    }

    public func showSkipIntervalSummary(for entry: ShowSkipInterval) -> String {
        "Forget \(entry.showName) (back \(entry.backwardSeconds)s, forward \(entry.forwardSeconds)s)"
    }

    @discardableResult
    public func rememberCurrentSkipIntervalsForCurrentShow() -> Bool {
        guard let track = currentTrack,
              let key = ShowIdentity.key(for: track),
              let name = ShowIdentity.name(for: track) else { return false }
        let hadRememberedSetting = currentShowHasRememberedSkipIntervals
        let updated = ShowSkipIntervalLog.setting(
            backwardSeconds: backwardSkipSeconds,
            forwardSeconds: forwardSkipSeconds,
            showKey: key,
            showName: name,
            in: showSkipIntervals
        )
        guard updated != showSkipIntervals else { return false }
        showSkipIntervals = updated
        persistShowSkipIntervals()
        if !hadRememberedSetting,
           defaultBackwardSkipSeconds != defaultBackwardSkipBeforeCurrentTrackChanges
            || defaultForwardSkipSeconds != defaultForwardSkipBeforeCurrentTrackChanges {
            defaultBackwardSkipSeconds = defaultBackwardSkipBeforeCurrentTrackChanges
            defaultForwardSkipSeconds = defaultForwardSkipBeforeCurrentTrackChanges
            persistPlaybackPreferences()
        }
        touch()
        return true
    }

    @discardableResult
    public func clearSkipIntervalsForCurrentShow() -> Bool {
        guard let key = currentShowKey, currentShowHasRememberedSkipIntervals else { return false }
        return clearSkipIntervals(forShowKey: key)
    }

    @discardableResult
    public func clearSkipIntervals(forShowKey key: String) -> Bool {
        let updated = ShowSkipIntervalLog.removing(showKey: key, in: showSkipIntervals)
        guard updated != showSkipIntervals else { return false }
        showSkipIntervals = updated
        persistShowSkipIntervals()
        applySkipIntervalsForCurrentTrack()
        touch()
        return true
    }

    @discardableResult
    public func clearAllShowSkipIntervals() -> Bool {
        guard !showSkipIntervals.isEmpty else { return false }
        showSkipIntervals = []
        persistShowSkipIntervals()
        applySkipIntervalsForCurrentTrack()
        touch()
        return true
    }

    func updateRememberedShowSkipIntervalsFromCurrentSettings() -> Bool {
        guard let track = currentTrack,
              let key = ShowIdentity.key(for: track),
              let name = ShowIdentity.name(for: track),
              rememberedShowSkipIntervalForCurrentTrack != nil else { return false }
        let updated = ShowSkipIntervalLog.setting(
            backwardSeconds: backwardSkipSeconds,
            forwardSeconds: forwardSkipSeconds,
            showKey: key,
            showName: name,
            in: showSkipIntervals
        )
        if updated != showSkipIntervals {
            showSkipIntervals = updated
            persistShowSkipIntervals()
        }
        return true
    }

    func recordSkipIntervalChangeForDefaults() {
        if !updateRememberedShowSkipIntervalsFromCurrentSettings() {
            defaultBackwardSkipSeconds = backwardSkipSeconds
            defaultForwardSkipSeconds = forwardSkipSeconds
        }
    }

    func applyRememberedShowSkipIntervalsIfTrackChanged() {
        let id = controller.currentTrack?.id
        guard !hasAppliedSkipIntervalsForCurrentTrack || id != skipIntervalsAppliedForTrackID else { return }
        let reloadsSameTrack = hasAppliedSkipIntervalsOnce && id == skipIntervalsAppliedForTrackID
        hasAppliedSkipIntervalsForCurrentTrack = true
        skipIntervalsAppliedForTrackID = id
        hasAppliedSkipIntervalsOnce = true
        if !reloadsSameTrack {
            defaultBackwardSkipBeforeCurrentTrackChanges = defaultBackwardSkipSeconds
            defaultForwardSkipBeforeCurrentTrackChanges = defaultForwardSkipSeconds
        }
        applySkipIntervalsForCurrentTrack()
    }

    func applySkipIntervalsForCurrentTrack() {
        let remembered = rememberedShowSkipIntervalForCurrentTrack
        backwardSkipSeconds = remembered?.backwardSeconds ?? defaultBackwardSkipSeconds
        forwardSkipSeconds = remembered?.forwardSeconds ?? defaultForwardSkipSeconds
    }

    private func persistShowSkipIntervals() {
        libraryStore?.saveShowSkipIntervals(showSkipIntervals)
    }
}
