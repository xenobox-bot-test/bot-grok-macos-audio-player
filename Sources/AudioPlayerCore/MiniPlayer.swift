import Foundation

public enum MiniPlayerSize: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case small
    case medium
    case large

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        }
    }

    public var width: Double {
        switch self {
        case .small: return 300
        case .medium: return 380
        case .large: return 480
        }
    }

    public var artworkSide: Double {
        switch self {
        case .small: return 56
        case .medium: return 76
        case .large: return 104
        }
    }

    public var titleFontSize: Double {
        switch self {
        case .small: return 13
        case .medium: return 15
        case .large: return 19
        }
    }

    public var controlSymbolSize: Double {
        switch self {
        case .small: return 14
        case .medium: return 17
        case .large: return 22
        }
    }
}

public enum MiniPlayerSkipInterval: Int, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case ten = 10
    case fifteen = 15
    case thirty = 30
    case sixty = 60

    public var id: Int { rawValue }

    public var title: String { "\(rawValue) sec" }

    public var seconds: TimeInterval { TimeInterval(rawValue) }

    public var backwardSymbolName: String { "gobackward.\(rawValue)" }

    public var forwardSymbolName: String { "goforward.\(rawValue)" }
}

public struct MiniPlayerSettings: Codable, Equatable, Sendable {
    public static let standard = MiniPlayerSettings()
    public static let opacityRange = 0.4...1.0
    public static let upNextLimitRange = 1...6

    public var isOpen: Bool
    public var size: MiniPlayerSize
    public var staysOnTop: Bool
    public var opacity: Double
    public var skipInterval: MiniPlayerSkipInterval
    public var showsArtwork: Bool
    public var showsVolume: Bool
    public var showsUpNext: Bool
    public var upNextLimit: Int
    public var showsProgress: Bool
    public var backwardSkipSeconds: Int?
    public var forwardSkipSeconds: Int?

    public init(
        isOpen: Bool = false,
        size: MiniPlayerSize = .medium,
        staysOnTop: Bool = true,
        opacity: Double = 1,
        skipInterval: MiniPlayerSkipInterval = .fifteen,
        showsArtwork: Bool = true,
        showsVolume: Bool = true,
        showsUpNext: Bool = false,
        upNextLimit: Int = 3,
        showsProgress: Bool = true,
        backwardSkipSeconds: Int? = nil,
        forwardSkipSeconds: Int? = nil
    ) {
        self.isOpen = isOpen
        self.size = size
        self.staysOnTop = staysOnTop
        self.opacity = MiniPlayerSettings.clampedOpacity(opacity)
        self.skipInterval = skipInterval
        self.showsArtwork = showsArtwork
        self.showsVolume = showsVolume
        self.showsUpNext = showsUpNext
        self.upNextLimit = MiniPlayerSettings.clampedUpNextLimit(upNextLimit)
        self.showsProgress = showsProgress
        self.backwardSkipSeconds = MiniPlayerSkipTrim.storedSkipSeconds(backwardSkipSeconds)
        self.forwardSkipSeconds = MiniPlayerSkipTrim.storedSkipSeconds(forwardSkipSeconds)
    }

    public static func clampedOpacity(_ value: Double) -> Double {
        guard value.isFinite else { return 1 }
        return min(max(value, opacityRange.lowerBound), opacityRange.upperBound)
    }

    public static func clampedUpNextLimit(_ value: Int) -> Int {
        min(max(value, upNextLimitRange.lowerBound), upNextLimitRange.upperBound)
    }

    public var opacityPercent: Int {
        Int((opacity * 100).rounded())
    }

    public var summary: String {
        var parts = [isOpen ? "Open" : "Closed", "\(size.title) size"]
        parts.append(staysOnTop ? "Always on top" : "Normal level")
        if opacity < 1 { parts.append("Opacity \(opacityPercent)%") }
        parts.append("Skip \(skipInterval.rawValue) sec")
        if !showsArtwork { parts.append("Artwork hidden") }
        if !showsProgress { parts.append("Progress hidden") }
        if !showsVolume { parts.append("Volume hidden") }
        if showsUpNext { parts.append("Up Next \(upNextLimit)") }
        return parts.joined(separator: ", ")
    }

    public var preferencesOnly: MiniPlayerSettings {
        var copy = self
        copy.isOpen = false
        return copy
    }

    public var hasCustomPreferences: Bool {
        preferencesOnly != .standard
    }

    private enum CodingKeys: String, CodingKey {
        case isOpen
        case size
        case staysOnTop
        case opacity
        case skipInterval
        case showsArtwork
        case showsVolume
        case showsUpNext
        case upNextLimit
        case showsProgress
        case backwardSkipSeconds
        case forwardSkipSeconds
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let isOpen = (try? container.decodeIfPresent(Bool.self, forKey: .isOpen)) ?? false
        let size = (try? container.decodeIfPresent(MiniPlayerSize.self, forKey: .size)) ?? .medium
        let staysOnTop = (try? container.decodeIfPresent(Bool.self, forKey: .staysOnTop)) ?? true
        let opacity = (try? container.decodeIfPresent(Double.self, forKey: .opacity)) ?? 1
        let skipRaw = (try? container.decodeIfPresent(Int.self, forKey: .skipInterval)) ?? MiniPlayerSkipInterval.fifteen.rawValue
        let skipInterval = MiniPlayerSkipInterval(rawValue: skipRaw) ?? .fifteen
        let showsArtwork = (try? container.decodeIfPresent(Bool.self, forKey: .showsArtwork)) ?? true
        let showsVolume = (try? container.decodeIfPresent(Bool.self, forKey: .showsVolume)) ?? true
        let showsUpNext = (try? container.decodeIfPresent(Bool.self, forKey: .showsUpNext)) ?? false
        let upNextLimit = (try? container.decodeIfPresent(Int.self, forKey: .upNextLimit)) ?? 3
        let showsProgress = (try? container.decodeIfPresent(Bool.self, forKey: .showsProgress)) ?? true
        let backwardSkipSeconds = (try? container.decodeIfPresent(Int.self, forKey: .backwardSkipSeconds)) ?? nil
        let forwardSkipSeconds = (try? container.decodeIfPresent(Int.self, forKey: .forwardSkipSeconds)) ?? nil
        self.init(
            isOpen: isOpen,
            size: size,
            staysOnTop: staysOnTop,
            opacity: opacity,
            skipInterval: skipInterval,
            showsArtwork: showsArtwork,
            showsVolume: showsVolume,
            showsUpNext: showsUpNext,
            upNextLimit: upNextLimit,
            showsProgress: showsProgress,
            backwardSkipSeconds: backwardSkipSeconds,
            forwardSkipSeconds: forwardSkipSeconds
        )
    }
}

public enum MiniPlayerTimeText {
    public static func clock(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let rest = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, rest)
        }
        return String(format: "%d:%02d", minutes, rest)
    }

    public static func remaining(currentTime: TimeInterval, duration: TimeInterval) -> TimeInterval {
        guard duration.isFinite, duration > 0 else { return 0 }
        let elapsed = currentTime.isFinite ? max(currentTime, 0) : 0
        return max(duration - elapsed, 0)
    }

    public static func fraction(currentTime: TimeInterval, duration: TimeInterval) -> Double {
        guard currentTime.isFinite, duration.isFinite, duration > 0 else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }
}

public struct MiniPlayerStoreLoadResult: Equatable, Sendable {
    public var settings: MiniPlayerSettings
    public var recoveryWarning: String?

    public init(settings: MiniPlayerSettings, recoveryWarning: String? = nil) {
        self.settings = settings
        self.recoveryWarning = recoveryWarning
    }
}

public protocol MiniPlayerStore: AnyObject {
    func loadMiniPlayerSettingsWithRecovery() -> MiniPlayerStoreLoadResult
    func saveMiniPlayerSettings(_ settings: MiniPlayerSettings)
}

public final class InMemoryMiniPlayerStore: MiniPlayerStore {
    private var settings: MiniPlayerSettings
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(settings: MiniPlayerSettings = .standard, simulatedRecoveryWarning: String? = nil) {
        self.settings = settings
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public func loadMiniPlayerSettingsWithRecovery() -> MiniPlayerStoreLoadResult {
        MiniPlayerStoreLoadResult(settings: settings, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveMiniPlayerSettings(_ settings: MiniPlayerSettings) {
        self.settings = settings
        saveCount += 1
    }

    public var savedSettings: MiniPlayerSettings { settings }
}

public final class FileMiniPlayerStore: MiniPlayerStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadMiniPlayerSettingsWithRecovery() -> MiniPlayerStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return MiniPlayerStoreLoadResult(settings: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return MiniPlayerStoreLoadResult(
                settings: .standard,
                recoveryWarning: "Could not read Mini Player settings. Using default settings."
            )
        }
        if let decoded = try? JSONDecoder().decode(MiniPlayerSettings.self, from: data) {
            return MiniPlayerStoreLoadResult(settings: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Mini Player settings were corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Mini Player settings were corrupted and reset."
        }
        return MiniPlayerStoreLoadResult(settings: .standard, recoveryWarning: warning)
    }

    public func saveMiniPlayerSettings(_ settings: MiniPlayerSettings) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(settings) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
