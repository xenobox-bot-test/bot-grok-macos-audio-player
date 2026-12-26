import Foundation

public enum MiniPlayerVolumePreset: Int, CaseIterable, Identifiable, Sendable {
    case quarter = 25
    case half = 50
    case threeQuarters = 75
    case full = 100

    public var id: Int { rawValue }

    public var volume: Float { Float(rawValue) / 100 }

    public var title: String { "\(rawValue)%" }

    public func matches(volume: Float, isMuted: Bool) -> Bool {
        guard !isMuted else { return false }
        return Int((PlaybackVolume.clamped(volume) * 100).rounded()) == rawValue
    }
}

public enum MiniPlayerAudioOutputBalance {
    public static let balancePresets: [StereoBalancePreset] = [.left, .center, .right]

    public static func volumePercent(volume: Float, isMuted: Bool) -> Int {
        isMuted ? 0 : Int((PlaybackVolume.clamped(volume) * 100).rounded())
    }

    public static func outputName(
        followsSystemDefault: Bool,
        isFallingBack: Bool,
        selectionName: String?,
        activeName: String?
    ) -> String {
        if isFallingBack {
            let missing = selectionName ?? ""
            return missing.isEmpty ? "Output missing" : "\(missing) missing"
        }
        if followsSystemDefault { return "System Default" }
        if let activeName, !activeName.isEmpty { return activeName }
        if let selectionName, !selectionName.isEmpty { return selectionName }
        return "Output"
    }

    public static func isHighlighted(
        followsSystemDefault: Bool,
        isFallingBack: Bool,
        balance: Float,
        volume: Float,
        isMuted: Bool
    ) -> Bool {
        !followsSystemDefault
            || isFallingBack
            || !StereoBalance.isCentered(balance)
            || isMuted
            || PlaybackVolume.clamped(volume) < 1
    }

    public static func badgeText(
        followsSystemDefault: Bool,
        isFallingBack: Bool,
        selectionName: String?,
        activeName: String?,
        balance: Float,
        volume: Float,
        isMuted: Bool
    ) -> String {
        guard isHighlighted(
            followsSystemDefault: followsSystemDefault,
            isFallingBack: isFallingBack,
            balance: balance,
            volume: volume,
            isMuted: isMuted
        ) else { return MiniPlayerAudioOutputBalanceText.idleBadge }
        var parts: [String] = []
        if !followsSystemDefault || isFallingBack {
            parts.append(outputName(
                followsSystemDefault: followsSystemDefault,
                isFallingBack: isFallingBack,
                selectionName: selectionName,
                activeName: activeName
            ))
        }
        if isMuted {
            parts.append("Muted")
        } else if PlaybackVolume.clamped(volume) < 1 {
            parts.append(PlaybackVolume.percentLabel(volume))
        }
        if !StereoBalance.isCentered(balance) {
            parts.append(StereoBalance.label(balance))
        }
        return parts.isEmpty ? MiniPlayerAudioOutputBalanceText.idleBadge : parts.joined(separator: ", ")
    }

    public static func summaryText(volume: Float, isMuted: Bool, balance: Float) -> String {
        let volumeText = isMuted
            ? "Muted at \(PlaybackVolume.percentLabel(volume))"
            : "Volume \(PlaybackVolume.percentLabel(volume))"
        return "\(volumeText), balance \(StereoBalance.label(balance))"
    }

    public static func signature(
        trackID: UUID?,
        selectionUID: String?,
        activeUID: String?,
        isFallingBack: Bool,
        balance: Float,
        volume: Float,
        isMuted: Bool
    ) -> String {
        [
            trackID?.uuidString ?? "-",
            selectionUID ?? "default",
            activeUID ?? "-",
            isFallingBack ? "fallback" : "ok",
            String(format: "%.3f", StereoBalance.clamped(balance)),
            String(volumePercent(volume: volume, isMuted: false)),
            isMuted ? "muted" : "audible"
        ].joined(separator: "|")
    }
}

public enum MiniPlayerAudioOutputBalanceText {
    public static let title = "Audio Output and Balance"
    public static let idleBadge = "Audio"
    public static let outputUnavailable = "Output device selection is unavailable"
    public static let noDevices = "No audio output device was found"
    public static let systemDefaultChosen = "Output follows the system default"
    public static let refreshed = "Output device list refreshed"
    public static let deviceMissing = "That output device is no longer available"
    public static let muted = "Playback is muted"
    public static let unmuted = "Playback is unmuted"
    public static let balanceCentered = "Stereo balance is centered"
    public static let nudgeLeftTitle = "Nudge Left"
    public static let nudgeRightTitle = "Nudge Right"
    public static let muteTitle = "Mute"
    public static let unmuteTitle = "Unmute"
    public static let refreshTitle = "Refresh Output Devices"

    public static func deviceChosen(_ name: String) -> String {
        "Output switched to \(name)"
    }

    public static func volumePresetChosen(_ preset: MiniPlayerVolumePreset) -> String {
        "Volume set to \(preset.title)"
    }

    public static func balanceChanged(_ balance: Float) -> String {
        StereoBalance.isCentered(balance) ? balanceCentered : "Stereo balance moved to \(StereoBalance.label(balance))"
    }
}
