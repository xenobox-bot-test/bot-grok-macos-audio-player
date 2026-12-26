import Foundation

public struct OutputDisconnectPausePreferences: Codable, Equatable, Sendable {
    public var pausesWhenOutputDisconnects: Bool
    public var resumesWhenOutputReconnects: Bool

    public init(pausesWhenOutputDisconnects: Bool = false, resumesWhenOutputReconnects: Bool = false) {
        self.pausesWhenOutputDisconnects = pausesWhenOutputDisconnects
        self.resumesWhenOutputReconnects = resumesWhenOutputReconnects
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pausesWhenOutputDisconnects = try container.decodeIfPresent(Bool.self, forKey: .pausesWhenOutputDisconnects) ?? false
        resumesWhenOutputReconnects = try container.decodeIfPresent(Bool.self, forKey: .resumesWhenOutputReconnects) ?? false
    }
}

public protocol OutputDisconnectPausePreferencesStore: AnyObject {
    func loadOutputDisconnectPausePreferences() -> OutputDisconnectPausePreferences
    func saveOutputDisconnectPausePreferences(_ preferences: OutputDisconnectPausePreferences)
}

public final class InMemoryOutputDisconnectPausePreferencesStore: OutputDisconnectPausePreferencesStore {
    private var preferences: OutputDisconnectPausePreferences
    public private(set) var saveCount = 0

    public init(preferences: OutputDisconnectPausePreferences = OutputDisconnectPausePreferences()) {
        self.preferences = preferences
    }

    public func loadOutputDisconnectPausePreferences() -> OutputDisconnectPausePreferences {
        preferences
    }

    public func saveOutputDisconnectPausePreferences(_ preferences: OutputDisconnectPausePreferences) {
        self.preferences = preferences
        saveCount += 1
    }
}

public final class FileOutputDisconnectPausePreferencesStore: OutputDisconnectPausePreferencesStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadOutputDisconnectPausePreferences() -> OutputDisconnectPausePreferences {
        guard let data = try? Data(contentsOf: fileURL) else { return OutputDisconnectPausePreferences() }
        return (try? JSONDecoder().decode(OutputDisconnectPausePreferences.self, from: data)) ?? OutputDisconnectPausePreferences()
    }

    public func saveOutputDisconnectPausePreferences(_ preferences: OutputDisconnectPausePreferences) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(preferences) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}

public struct OutputDisconnectPauseArm: Equatable, Sendable {
    public var device: AudioOutputDevice
    public var trackID: UUID?
    public var position: TimeInterval
    public var playbackStopCount: Int

    public init(device: AudioOutputDevice, trackID: UUID?, position: TimeInterval, playbackStopCount: Int) {
        self.device = device
        self.trackID = trackID
        self.position = position
        self.playbackStopCount = playbackStopCount
    }
}

public enum OutputDisconnectPauseAction: Equatable, Sendable {
    case none
    case pause(device: AudioOutputDevice)
    case resume(device: AudioOutputDevice)
    case dropArm
}

public enum OutputDisconnectPausePolicy {
    public static func isConnected(_ device: AudioOutputDevice, in devices: [AudioOutputDevice]) -> Bool {
        let outputs = AudioOutputRouter.outputDevices(from: devices)
        return AudioOutputRouter.connectedDevice(forUID: device.uid, in: outputs) != nil
    }

    public static func action(
        previousActiveDevice: AudioOutputDevice?,
        devices: [AudioOutputDevice],
        isPlaying: Bool,
        isPaused: Bool,
        currentTrackID: UUID?,
        currentPosition: TimeInterval,
        playbackStopCount: Int,
        arm: OutputDisconnectPauseArm?,
        preferences: OutputDisconnectPausePreferences
    ) -> OutputDisconnectPauseAction {
        if let arm {
            if isConnected(arm.device, in: devices) {
                let untouched = isPaused
                    && currentTrackID == arm.trackID
                    && abs(currentPosition - arm.position) < 0.5
                    && playbackStopCount == arm.playbackStopCount
                if untouched && preferences.resumesWhenOutputReconnects && preferences.pausesWhenOutputDisconnects {
                    return .resume(device: arm.device)
                }
                return .dropArm
            }
            if !isPaused || currentTrackID != arm.trackID || playbackStopCount != arm.playbackStopCount {
                return .dropArm
            }
            return .none
        }
        guard preferences.pausesWhenOutputDisconnects, isPlaying, let previousActiveDevice else { return .none }
        guard !isConnected(previousActiveDevice, in: devices) else { return .none }
        return .pause(device: previousActiveDevice)
    }

    public static func pausedStatus(deviceName: String, fellBackTo fallbackName: String?) -> String {
        if let fallbackName, !fallbackName.isEmpty {
            return "Paused because \(deviceName) disconnected. Audio would continue on \(fallbackName)."
        }
        return "Paused because \(deviceName) disconnected."
    }

    public static func resumedStatus(deviceName: String) -> String {
        return "Resumed because \(deviceName) reconnected."
    }

    public static func waitingStatus(deviceName: String) -> String {
        return "Paused because \(deviceName) disconnected. Playback resumes when it reconnects."
    }
}
