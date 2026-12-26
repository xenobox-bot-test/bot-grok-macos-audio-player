import Foundation

public struct MiniPlayerSpeedChoice: Identifiable, Equatable, Sendable {
    public let rate: Float
    public let label: String
    public let isSelected: Bool

    public var id: Float { rate }

    public init(rate: Float, label: String, isSelected: Bool) {
        self.rate = rate
        self.label = label
        self.isSelected = isSelected
    }
}

public enum MiniPlayerPlaybackSettingsText {
    public static let title = "Playback Settings"
    public static let speedTitle = "Speed"
    public static let slowerTitle = "Slower"
    public static let fasterTitle = "Faster"
    public static let resetTitle = "Reset to 1.0x"
    public static let silenceSkipTitle = "Skip Silence"
    public static let presetRates: [Float] = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
    public static let stepRates: [Float] = SpeedPresetLibrary.builtInRates
    public static let rateTolerance: Float = 0.001

    public static func rateLabel(_ rate: Float) -> String {
        SpeedPresetLibrary.rateLabel(rate)
    }

    public static func speedChangedStatus(rate: Float) -> String {
        "Speed set to \(rateLabel(rate)) from the Mini Player"
    }

    public static func speedAlreadyStatus(rate: Float) -> String {
        "Speed is already \(rateLabel(rate))"
    }

    public static let slowestStatus = "Already at the slowest speed, \(rateLabel(PlaybackRate.minimum))"
    public static let fastestStatus = "Already at the fastest speed, \(rateLabel(PlaybackRate.maximum))"
    public static let normalAlreadyStatus = "Speed is already 1.0x"

    public static func silenceSkipStatus(enabled: Bool) -> String {
        enabled ? "Skip Silence turned on from the Mini Player" : "Skip Silence turned off from the Mini Player"
    }

    public static func rememberShowTitle(showName: String?, rate: Float) -> String {
        guard let showName else { return "Remember \(rateLabel(rate)) for this show" }
        return "Remember \(rateLabel(rate)) for \(showName)"
    }

    public static func rememberedShowStatus(showName: String, rate: Float) -> String {
        "\(showName) will play at \(rateLabel(rate)) from now on"
    }

    public static let rememberNeedsShow = "Play an episode that belongs to a show to remember its speed"

    public static func rememberedShowNote(showName: String, rate: Float) -> String {
        "\(showName) remembers \(rateLabel(rate))"
    }

    public static func buttonHelp(rate: Float, silenceSkipping: Bool) -> String {
        let silence = silenceSkipping ? "Skip Silence on" : "Skip Silence off"
        return "Playback Settings, \(rateLabel(rate)), \(silence)"
    }

    public static func badgeText(rate: Float, silenceSkipping: Bool) -> String {
        var parts = [rateLabel(rate)]
        if silenceSkipping { parts.append("Skip") }
        return parts.joined(separator: " ")
    }
}

public enum MiniPlayerPlaybackSettingsMath {
    public static func sameRate(_ lhs: Float, _ rhs: Float) -> Bool {
        abs(lhs - rhs) <= MiniPlayerPlaybackSettingsText.rateTolerance
    }

    public static func choices(current: Float) -> [MiniPlayerSpeedChoice] {
        MiniPlayerPlaybackSettingsText.presetRates.map { rate in
            MiniPlayerSpeedChoice(
                rate: rate,
                label: MiniPlayerPlaybackSettingsText.rateLabel(rate),
                isSelected: sameRate(rate, current)
            )
        }
    }

    public static func slowerRate(from current: Float) -> Float? {
        MiniPlayerPlaybackSettingsText.stepRates
            .filter { $0 < current - MiniPlayerPlaybackSettingsText.rateTolerance }
            .max()
    }

    public static func fasterRate(from current: Float) -> Float? {
        MiniPlayerPlaybackSettingsText.stepRates
            .filter { $0 > current + MiniPlayerPlaybackSettingsText.rateTolerance }
            .min()
    }

    public static func isHighlighted(rate: Float, silenceSkipping: Bool) -> Bool {
        !sameRate(rate, 1.0) || silenceSkipping
    }
}
