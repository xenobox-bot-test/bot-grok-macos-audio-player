import Foundation

public enum VolumeStepSize: Int, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case onePercent = 1
    case twoPercent = 2
    case fivePercent = 5
    case tenPercent = 10
    case twentyPercent = 20

    public var id: Int { rawValue }

    public var fraction: Float { Float(rawValue) / 100 }

    public var title: String { "\(rawValue)%" }

    public static func stored(_ raw: Int) -> VolumeStepSize {
        VolumeStepSize(rawValue: raw) ?? .fivePercent
    }
}

public struct VolumeStepSettings: Codable, Equatable, Sendable {
    public static let standard = VolumeStepSettings()

    public var stepSize: VolumeStepSize
    public var snapsSliderToStep: Bool
    public var unmutesOnVolumeUp: Bool
    public var stopsAtStepGrid: Bool

    public init(
        stepSize: VolumeStepSize = .fivePercent,
        snapsSliderToStep: Bool = false,
        unmutesOnVolumeUp: Bool = true,
        stopsAtStepGrid: Bool = false
    ) {
        self.stepSize = stepSize
        self.snapsSliderToStep = snapsSliderToStep
        self.unmutesOnVolumeUp = unmutesOnVolumeUp
        self.stopsAtStepGrid = stopsAtStepGrid
    }

    public var isCustomized: Bool {
        self != .standard
    }

    public var summary: String {
        var parts = ["Step \(stepSize.title)"]
        if stopsAtStepGrid { parts.append("Lands on multiples of the step") }
        if snapsSliderToStep { parts.append("Slider snaps") }
        parts.append(unmutesOnVolumeUp ? "Volume up unmutes" : "Volume up keeps mute")
        return parts.joined(separator: ", ")
    }

    private enum CodingKeys: String, CodingKey {
        case stepSize
        case snapsSliderToStep
        case unmutesOnVolumeUp
        case stopsAtStepGrid
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = (try? container.decodeIfPresent(Int.self, forKey: .stepSize)) ?? VolumeStepSize.fivePercent.rawValue
        let snaps = (try? container.decodeIfPresent(Bool.self, forKey: .snapsSliderToStep)) ?? false
        let unmutes = (try? container.decodeIfPresent(Bool.self, forKey: .unmutesOnVolumeUp)) ?? true
        let grid = (try? container.decodeIfPresent(Bool.self, forKey: .stopsAtStepGrid)) ?? false
        self.init(
            stepSize: VolumeStepSize.stored(raw),
            snapsSliderToStep: snaps,
            unmutesOnVolumeUp: unmutes,
            stopsAtStepGrid: grid
        )
    }
}

public enum VolumeStepDirection: Sendable {
    case up
    case down
}

public enum VolumeStepCalculator {
    public static func snapped(_ volume: Float, to step: VolumeStepSize) -> Float {
        snappedPercent(volume, to: step)
    }

    public static func target(
        from volume: Float,
        direction: VolumeStepDirection,
        settings: VolumeStepSettings
    ) -> Float {
        let current = PlaybackVolume.clamped(volume)
        let percent = Int(settings.stepSize.rawValue)
        let currentPercent = Double(current) * 100
        if settings.stopsAtStepGrid {
            let units = currentPercent / Double(percent)
            let nextUnits: Double
            switch direction {
            case .up:
                nextUnits = (units - gridTolerance).rounded(.down) + 1
            case .down:
                nextUnits = (units + gridTolerance).rounded(.up) - 1
            }
            return PlaybackVolume.clamped(Float(nextUnits * Double(percent) / 100))
        }
        switch direction {
        case .up:
            return PlaybackVolume.clamped(Float((currentPercent + Double(percent)) / 100))
        case .down:
            return PlaybackVolume.clamped(Float((currentPercent - Double(percent)) / 100))
        }
    }

    private static let gridTolerance = 0.0001

    public static func snappedPercent(_ volume: Float, to step: VolumeStepSize) -> Float {
        let clamped = PlaybackVolume.clamped(volume)
        let percent = Double(step.rawValue)
        let steps = (Double(clamped) * 100 / percent).rounded()
        return PlaybackVolume.clamped(Float(steps * percent / 100))
    }

    public static func sliderValue(_ value: Float, settings: VolumeStepSettings) -> Float {
        let clamped = PlaybackVolume.clamped(value)
        guard settings.snapsSliderToStep else { return clamped }
        return snapped(clamped, to: settings.stepSize)
    }

    public static func percentText(_ volume: Float) -> String {
        "\(Int((PlaybackVolume.clamped(volume) * 100).rounded()))%"
    }
}

public struct VolumeStepStoreLoadResult: Equatable, Sendable {
    public var settings: VolumeStepSettings
    public var recoveryWarning: String?

    public init(settings: VolumeStepSettings, recoveryWarning: String? = nil) {
        self.settings = settings
        self.recoveryWarning = recoveryWarning
    }
}

public protocol VolumeStepStore: AnyObject {
    func loadVolumeStepSettingsWithRecovery() -> VolumeStepStoreLoadResult
    func saveVolumeStepSettings(_ settings: VolumeStepSettings)
}

public final class InMemoryVolumeStepStore: VolumeStepStore {
    private var settings: VolumeStepSettings
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(settings: VolumeStepSettings = .standard, simulatedRecoveryWarning: String? = nil) {
        self.settings = settings
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public func loadVolumeStepSettingsWithRecovery() -> VolumeStepStoreLoadResult {
        VolumeStepStoreLoadResult(settings: settings, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveVolumeStepSettings(_ settings: VolumeStepSettings) {
        self.settings = settings
        saveCount += 1
    }

    public var savedSettings: VolumeStepSettings { settings }
}

public final class FileVolumeStepStore: VolumeStepStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadVolumeStepSettingsWithRecovery() -> VolumeStepStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return VolumeStepStoreLoadResult(settings: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return VolumeStepStoreLoadResult(
                settings: .standard,
                recoveryWarning: "Could not read Volume Step settings. Using default settings."
            )
        }
        if let decoded = try? JSONDecoder().decode(VolumeStepSettings.self, from: data) {
            return VolumeStepStoreLoadResult(settings: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Volume Step settings were corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Volume Step settings were corrupted and reset."
        }
        return VolumeStepStoreLoadResult(settings: .standard, recoveryWarning: warning)
    }

    public func saveVolumeStepSettings(_ settings: VolumeStepSettings) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(settings) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
