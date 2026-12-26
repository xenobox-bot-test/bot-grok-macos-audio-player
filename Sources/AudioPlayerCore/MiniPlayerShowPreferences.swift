import Foundation

public struct MiniPlayerShowPreferencesState: Equatable, Sendable {
    public var hasTrack: Bool
    public var showName: String?
    public var currentSpeed: Float
    public var rememberedSpeed: Float?
    public var defaultSpeed: Float
    public var introSeconds: TimeInterval
    public var outroSeconds: TimeInterval
    public var silenceEnabled: Bool
    public var silenceRemembered: Bool
    public var defaultSilenceEnabled: Bool
    public var backwardSkipSeconds: Int
    public var forwardSkipSeconds: Int
    public var skipIntervalsRemembered: Bool
    public var defaultBackwardSkipSeconds: Int
    public var defaultForwardSkipSeconds: Int
    public var volume: Float
    public var rememberedVolume: Float?
    public var defaultVolume: Float

    public init(
        hasTrack: Bool,
        showName: String?,
        currentSpeed: Float,
        rememberedSpeed: Float?,
        defaultSpeed: Float,
        introSeconds: TimeInterval,
        outroSeconds: TimeInterval,
        silenceEnabled: Bool,
        silenceRemembered: Bool,
        defaultSilenceEnabled: Bool,
        backwardSkipSeconds: Int,
        forwardSkipSeconds: Int,
        skipIntervalsRemembered: Bool,
        defaultBackwardSkipSeconds: Int,
        defaultForwardSkipSeconds: Int,
        volume: Float,
        rememberedVolume: Float?,
        defaultVolume: Float
    ) {
        self.hasTrack = hasTrack
        self.showName = showName
        self.currentSpeed = currentSpeed
        self.rememberedSpeed = rememberedSpeed
        self.defaultSpeed = defaultSpeed
        self.introSeconds = introSeconds
        self.outroSeconds = outroSeconds
        self.silenceEnabled = silenceEnabled
        self.silenceRemembered = silenceRemembered
        self.defaultSilenceEnabled = defaultSilenceEnabled
        self.backwardSkipSeconds = backwardSkipSeconds
        self.forwardSkipSeconds = forwardSkipSeconds
        self.skipIntervalsRemembered = skipIntervalsRemembered
        self.defaultBackwardSkipSeconds = defaultBackwardSkipSeconds
        self.defaultForwardSkipSeconds = defaultForwardSkipSeconds
        self.volume = volume
        self.rememberedVolume = rememberedVolume
        self.defaultVolume = defaultVolume
    }

    public var hasShow: Bool { showName != nil }

    public var hasTrim: Bool { introSeconds > 0 || outroSeconds > 0 }
}

public enum MiniPlayerShowPreferences {
    public static let speedPresets: [Float] = MiniPlayerPlaybackSettingsText.presetRates
    public static let trimPresets: [TimeInterval] = [0, 15, 30, 60, 90]
    public static let skipPresets: [Int] = SkipInterval.presets
    public static let volumePresets: [MiniPlayerVolumePreset] = MiniPlayerVolumePreset.allCases
    public static let settingCount = 5

    public static func rememberedCount(_ state: MiniPlayerShowPreferencesState) -> Int {
        guard state.hasShow else { return 0 }
        var count = 0
        if state.rememberedSpeed != nil { count += 1 }
        if state.hasTrim { count += 1 }
        if state.silenceRemembered { count += 1 }
        if state.skipIntervalsRemembered { count += 1 }
        if state.rememberedVolume != nil { count += 1 }
        return count
    }

    public static func badgeText(_ state: MiniPlayerShowPreferencesState) -> String {
        let count = rememberedCount(state)
        return count == 0 ? MiniPlayerShowPreferencesText.badgeTitle : "\(MiniPlayerShowPreferencesText.badgeTitle) \(count)"
    }

    public static func isHighlighted(_ state: MiniPlayerShowPreferencesState) -> Bool {
        rememberedCount(state) > 0
    }

    public static func buttonHelp(_ state: MiniPlayerShowPreferencesState) -> String {
        guard state.hasTrack else { return MiniPlayerShowPreferencesText.noTrack }
        guard let name = state.showName else { return MiniPlayerShowPreferencesText.noShow }
        return "Show preferences for \(name), \(rememberedCount(state)) of \(settingCount) remembered"
    }

    public static func title(_ state: MiniPlayerShowPreferencesState) -> String {
        guard let name = state.showName else { return MiniPlayerShowPreferencesText.title }
        return "\(name) Preferences"
    }

    public static func summaryText(_ state: MiniPlayerShowPreferencesState) -> String {
        guard state.hasTrack else { return MiniPlayerShowPreferencesText.noTrack }
        guard let name = state.showName else { return MiniPlayerShowPreferencesText.noShow }
        let count = rememberedCount(state)
        if count == 0 {
            return "\(name) uses the default settings for every preference"
        }
        return "\(name) remembers \(count) of \(settingCount) preferences"
    }

    public static func speedText(_ state: MiniPlayerShowPreferencesState) -> String {
        if let remembered = state.rememberedSpeed {
            let label = rateLabel(remembered)
            if sameRate(remembered, state.currentSpeed) {
                return "\(label), remembered for this show"
            }
            return "Playing at \(rateLabel(state.currentSpeed)), this show remembers \(label)"
        }
        return "\(rateLabel(state.currentSpeed)), default \(rateLabel(state.defaultSpeed))"
    }

    public static func trimText(_ state: MiniPlayerShowPreferencesState) -> String {
        guard state.hasTrim else { return "No intro or outro skip" }
        var parts: [String] = []
        if state.introSeconds > 0 {
            parts.append("intro \(MiniPlayerTimeText.clock(state.introSeconds))")
        }
        if state.outroSeconds > 0 {
            parts.append("outro \(MiniPlayerTimeText.clock(state.outroSeconds))")
        }
        return "Skips " + parts.joined(separator: ", ")
    }

    public static func silenceText(_ state: MiniPlayerShowPreferencesState) -> String {
        let current = onOff(state.silenceEnabled)
        if state.silenceRemembered {
            return "\(current.capitalized), remembered for this show"
        }
        return "\(current.capitalized), default \(onOff(state.defaultSilenceEnabled))"
    }

    public static func skipIntervalsText(_ state: MiniPlayerShowPreferencesState) -> String {
        let current = "back \(state.backwardSkipSeconds)s, forward \(state.forwardSkipSeconds)s"
        if state.skipIntervalsRemembered {
            return "\(current.prefix(1).uppercased())\(current.dropFirst()), remembered for this show"
        }
        return "\(current.prefix(1).uppercased())\(current.dropFirst()), default back \(state.defaultBackwardSkipSeconds)s, forward \(state.defaultForwardSkipSeconds)s"
    }

    public static func volumeText(_ state: MiniPlayerShowPreferencesState) -> String {
        if let remembered = state.rememberedVolume {
            let label = percentText(remembered)
            if percentText(state.volume) == label {
                return "\(label), remembered for this show"
            }
            return "Playing at \(percentText(state.volume)), this show remembers \(label)"
        }
        return "\(percentText(state.volume)), default \(percentText(state.defaultVolume))"
    }

    public static func trimPresetTitle(_ seconds: TimeInterval) -> String {
        seconds <= 0 ? "Off" : MiniPlayerTimeText.clock(seconds)
    }

    public static func rateLabel(_ rate: Float) -> String {
        SpeedPresetLibrary.rateLabel(rate)
    }

    public static func percentText(_ volume: Float) -> String {
        PlaybackVolume.percentLabel(volume)
    }

    public static func sameRate(_ lhs: Float, _ rhs: Float) -> Bool {
        abs(lhs - rhs) < MiniPlayerPlaybackSettingsText.rateTolerance
    }

    public static func onOff(_ enabled: Bool) -> String {
        enabled ? "on" : "off"
    }

    public static func unavailableText(hasTrack: Bool) -> String {
        hasTrack ? MiniPlayerShowPreferencesText.noShow : MiniPlayerShowPreferencesText.noTrack
    }
}

public enum MiniPlayerShowPreferencesText {
    public static let title = "Show Preferences"
    public static let badgeTitle = "Show"
    public static let speedTitle = "Speed"
    public static let introTitle = "Intro Skip"
    public static let outroTitle = "Outro Skip"
    public static let silenceTitle = "Skip Silence"
    public static let backwardTitle = "Skip Back"
    public static let forwardTitle = "Skip Forward"
    public static let volumeTitle = "Volume"
    public static let silenceOnTitle = "On"
    public static let silenceOffTitle = "Off"
    public static let useDefaultTitle = "Use Default"
    public static let rememberCurrentTitle = "Remember Current Settings"
    public static let resetAllTitle = "Reset All for This Show"
    public static let noTrack = "Play an episode to see its show preferences"
    public static let noShow = "This track does not belong to a show"

    public static func speedSaved(_ show: String, rate: Float) -> String {
        "\(show) now plays at \(MiniPlayerShowPreferences.rateLabel(rate))"
    }

    public static func speedAlready(_ show: String, rate: Float) -> String {
        "\(show) already remembers \(MiniPlayerShowPreferences.rateLabel(rate))"
    }

    public static func speedDefault(_ show: String, rate: Float) -> String {
        "\(show) is back to the default speed \(MiniPlayerShowPreferences.rateLabel(rate))"
    }

    public static func speedAlreadyDefault(_ show: String) -> String {
        "\(show) already uses the default speed"
    }

    public static func introSaved(_ show: String, seconds: TimeInterval) -> String {
        seconds <= 0 ? "\(show) no longer skips its intro" : "\(show) now skips the first \(MiniPlayerTimeText.clock(seconds))"
    }

    public static func outroSaved(_ show: String, seconds: TimeInterval) -> String {
        seconds <= 0 ? "\(show) no longer skips its outro" : "\(show) now skips the last \(MiniPlayerTimeText.clock(seconds))"
    }

    public static func trimAlready(_ show: String) -> String {
        "\(show) already uses that intro and outro skip"
    }

    public static func silenceSaved(_ show: String, enabled: Bool) -> String {
        "\(show) now keeps skip silence \(MiniPlayerShowPreferences.onOff(enabled))"
    }

    public static func silenceAlready(_ show: String, enabled: Bool) -> String {
        "\(show) already remembers skip silence \(MiniPlayerShowPreferences.onOff(enabled))"
    }

    public static func silenceDefault(_ show: String) -> String {
        "\(show) is back to the default skip silence"
    }

    public static func silenceAlreadyDefault(_ show: String) -> String {
        "\(show) already uses the default skip silence"
    }

    public static func skipSaved(_ show: String, backward: Int, forward: Int) -> String {
        "\(show) now skips back \(backward)s and forward \(forward)s"
    }

    public static func skipAlready(_ show: String, backward: Int, forward: Int) -> String {
        "\(show) already uses skip back \(backward)s and forward \(forward)s"
    }

    public static func skipDefault(_ show: String) -> String {
        "\(show) is back to the default skip intervals"
    }

    public static func skipAlreadyDefault(_ show: String) -> String {
        "\(show) already uses the default skip intervals"
    }

    public static func volumeSaved(_ show: String, volume: Float) -> String {
        "\(show) now plays at \(MiniPlayerShowPreferences.percentText(volume)) volume"
    }

    public static func volumeAlready(_ show: String, volume: Float) -> String {
        "\(show) already remembers \(MiniPlayerShowPreferences.percentText(volume)) volume"
    }

    public static func volumeDefault(_ show: String) -> String {
        "\(show) is back to the default volume"
    }

    public static func volumeAlreadyDefault(_ show: String) -> String {
        "\(show) already uses the default volume"
    }

    public static func rememberedCurrent(_ show: String, count: Int) -> String {
        count == 1 ? "Remembered 1 current setting for \(show)" : "Remembered \(count) current settings for \(show)"
    }

    public static func alreadyRemembersCurrent(_ show: String) -> String {
        "\(show) already remembers the current settings"
    }

    public static func resetAll(_ show: String, count: Int) -> String {
        count == 1 ? "Reset 1 preference for \(show) to the default" : "Reset \(count) preferences for \(show) to the defaults"
    }

    public static func nothingToReset(_ show: String) -> String {
        "\(show) already uses the default settings"
    }
}
