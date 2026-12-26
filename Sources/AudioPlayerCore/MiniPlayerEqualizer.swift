import Foundation

public struct MiniPlayerEQChoice: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let summary: String
    public let voiceBoostEnabled: Bool
    public let isBuiltIn: Bool
    public let isSelected: Bool

    public init(id: UUID, name: String, summary: String, voiceBoostEnabled: Bool, isBuiltIn: Bool, isSelected: Bool) {
        self.id = id
        self.name = name
        self.summary = summary
        self.voiceBoostEnabled = voiceBoostEnabled
        self.isBuiltIn = isBuiltIn
        self.isSelected = isSelected
    }
}

public enum MiniPlayerEQScope: Equatable, Sendable {
    case global
    case show(key: String, name: String)
}

public enum MiniPlayerEqualizerText {
    public static let title = "Equalizer"
    public static let enabledTitle = "Equalizer On"
    public static let voiceBoostTitle = "Voice Boost"
    public static let presetsTitle = "Presets"
    public static let offBadge = "EQ Off"
    public static let flatBadge = "EQ"
    public static let enabledStatus = "Equalizer turned on from the Mini Player"
    public static let disabledStatus = "Equalizer turned off from the Mini Player"
    public static let rememberNeedsShow = "Play an episode that belongs to a show to remember its EQ"
    public static let voiceBoostSuffix = "Voice Boost"
    public static let noVoiceBoostSuffix = "No Voice Boost"

    public static func badgeText(enabled: Bool, preset: AudioEQPreset) -> String {
        guard enabled else { return offBadge }
        return preset.id == AudioEQPreset.flat.id ? flatBadge : preset.name
    }

    public static func buttonHelp(enabled: Bool, preset: AudioEQPreset, voiceBoost: Bool) -> String {
        guard enabled else { return "Equalizer, off" }
        let voice = voiceBoost ? "Voice Boost on" : "Voice Boost off"
        return "Equalizer, \(preset.name), \(voice)"
    }

    public static func currentPresetText(enabled: Bool, preset: AudioEQPreset) -> String {
        enabled ? preset.name : "Off"
    }

    public static func sourceNote(enabled: Bool, source: AudioEQResolutionSource) -> String {
        guard enabled else { return "The equalizer is bypassed" }
        switch source {
        case .bypassed:
            return "The equalizer is bypassed"
        case .globalDefault:
            return "Using the default EQ"
        case .showOverride(let showName):
            return "Using the EQ remembered for \(showName)"
        }
    }

    public static func presetChangedStatus(presetName: String, scope: MiniPlayerEQScope) -> String {
        switch scope {
        case .global:
            return "EQ set to \(presetName) from the Mini Player"
        case .show(_, let name):
            return "\(name) now uses \(presetName)"
        }
    }

    public static func presetAlreadyStatus(presetName: String) -> String {
        "EQ is already \(presetName)"
    }

    public static func voiceBoostStatus(enabled: Bool, presetName: String) -> String {
        enabled
            ? "Voice Boost turned on with \(presetName)"
            : "Voice Boost turned off with \(presetName)"
    }

    public static func rememberShowTitle(showName: String?, presetName: String) -> String {
        guard let showName else { return "Remember \(presetName) for this show" }
        return "Remember \(presetName) for \(showName)"
    }

    public static func rememberedShowStatus(showName: String, presetName: String) -> String {
        "\(showName) will use \(presetName) from now on"
    }

    public static func forgetShowTitle(showName: String?) -> String {
        guard let showName else { return "Use default EQ for this show" }
        return "Use default EQ for \(showName)"
    }

    public static func forgotShowStatus(showName: String, presetName: String) -> String {
        "\(showName) uses the default EQ again, \(presetName)"
    }

    public static func voiceBoostVariantName(baseName: String, voiceBoost: Bool) -> String {
        "\(baseName) \(voiceBoost ? voiceBoostSuffix : noVoiceBoostSuffix)"
    }
}

public enum MiniPlayerEqualizerMath {
    public static func choices(preferences: AudioEQPreferences, effectivePresetID: UUID) -> [MiniPlayerEQChoice] {
        AudioEQEngine.allPresets(in: preferences).map { preset in
            MiniPlayerEQChoice(
                id: preset.id,
                name: preset.name,
                summary: preset.acousticSummary,
                voiceBoostEnabled: preset.voiceBoostEnabled,
                isBuiltIn: preset.isBuiltIn,
                isSelected: preferences.isEnabled && preset.id == effectivePresetID
            )
        }
    }

    public static func isHighlighted(enabled: Bool, preset: AudioEQPreset) -> Bool {
        enabled && (preset.id != AudioEQPreset.flat.id || preset.voiceBoostEnabled)
    }

    public static func scope(showKey: String?, showName: String?, preferences: AudioEQPreferences) -> MiniPlayerEQScope {
        guard let key = showKey?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty,
              preferences.showAssignments.contains(where: { $0.showKey == key }) else {
            return .global
        }
        return .show(key: key, name: showName ?? key)
    }

    public static func showHasRememberedEQ(showKey: String?, preferences: AudioEQPreferences) -> Bool {
        guard let key = showKey else { return false }
        return preferences.showAssignments.contains { $0.showKey == key }
    }

    public static func matchesExceptVoiceBoost(_ lhs: AudioEQPreset, _ rhs: AudioEQPreset) -> Bool {
        lhs.bands == rhs.bands
            && abs(lhs.preampDB - rhs.preampDB) < 0.05
            && lhs.monoDownmixEnabled == rhs.monoDownmixEnabled
            && lhs.loudnessNormalizationEnabled == rhs.loudnessNormalizationEnabled
    }

    public static func voiceBoostCounterpart(of preset: AudioEQPreset, voiceBoost: Bool, in preferences: AudioEQPreferences) -> AudioEQPreset? {
        AudioEQEngine.allPresets(in: preferences).first { candidate in
            candidate.voiceBoostEnabled == voiceBoost && matchesExceptVoiceBoost(candidate, preset)
        }
    }

    public static func availableVoiceBoostVariantName(baseName: String, voiceBoost: Bool, in preferences: AudioEQPreferences) -> String {
        let base = MiniPlayerEqualizerText.voiceBoostVariantName(baseName: baseName, voiceBoost: voiceBoost)
        let taken = Set(AudioEQEngine.allPresets(in: preferences).map { $0.name.lowercased() })
        guard taken.contains(base.lowercased()) else { return base }
        var index = 2
        while taken.contains("\(base) \(index)".lowercased()) {
            index += 1
        }
        return "\(base) \(index)"
    }
}
