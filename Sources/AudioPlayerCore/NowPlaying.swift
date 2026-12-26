import Foundation

public struct NowPlayingPreferences: Codable, Equatable, Sendable {
    public var showsInNowPlaying: Bool
    public var acceptsRemoteCommands: Bool

    public init(showsInNowPlaying: Bool = true, acceptsRemoteCommands: Bool = true) {
        self.showsInNowPlaying = showsInNowPlaying
        self.acceptsRemoteCommands = acceptsRemoteCommands
    }

    private enum CodingKeys: String, CodingKey {
        case showsInNowPlaying
        case acceptsRemoteCommands
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        showsInNowPlaying = try container.decodeIfPresent(Bool.self, forKey: .showsInNowPlaying) ?? true
        acceptsRemoteCommands = try container.decodeIfPresent(Bool.self, forKey: .acceptsRemoteCommands) ?? true
    }
}

public protocol NowPlayingPreferencesStore: AnyObject {
    func loadNowPlayingPreferences() -> NowPlayingPreferences
    func saveNowPlayingPreferences(_ preferences: NowPlayingPreferences)
}

public final class InMemoryNowPlayingPreferencesStore: NowPlayingPreferencesStore {
    private var preferences: NowPlayingPreferences
    public private(set) var saveCount = 0

    public init(preferences: NowPlayingPreferences = NowPlayingPreferences()) {
        self.preferences = preferences
    }

    public func loadNowPlayingPreferences() -> NowPlayingPreferences {
        preferences
    }

    public func saveNowPlayingPreferences(_ preferences: NowPlayingPreferences) {
        self.preferences = preferences
        saveCount += 1
    }
}

public final class FileNowPlayingPreferencesStore: NowPlayingPreferencesStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadNowPlayingPreferences() -> NowPlayingPreferences {
        guard let data = try? Data(contentsOf: fileURL) else { return NowPlayingPreferences() }
        return (try? JSONDecoder().decode(NowPlayingPreferences.self, from: data)) ?? NowPlayingPreferences()
    }

    public func saveNowPlayingPreferences(_ preferences: NowPlayingPreferences) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(preferences) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}

public struct NowPlayingInfo: Equatable, Sendable {
    public var trackID: UUID
    public var title: String
    public var artist: String
    public var album: String
    public var duration: TimeInterval
    public var elapsed: TimeInterval
    public var playbackRate: Double
    public var isPlaying: Bool
    public var artworkData: Data?

    public init(
        trackID: UUID,
        title: String,
        artist: String,
        album: String,
        duration: TimeInterval,
        elapsed: TimeInterval,
        playbackRate: Double,
        isPlaying: Bool,
        artworkData: Data? = nil
    ) {
        self.trackID = trackID
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.elapsed = PlaybackTime.clamped(elapsed.isFinite ? elapsed : 0, duration: self.duration)
        self.playbackRate = isPlaying && playbackRate.isFinite && playbackRate > 0 ? playbackRate : 0
        self.isPlaying = isPlaying
        self.artworkData = artworkData
    }
}

public enum RemotePlaybackCommand: Equatable, Sendable {
    case play
    case pause
    case togglePlayPause
    case nextTrack
    case previousTrack
    case skipForward
    case skipBackward
    case seek(TimeInterval)
}

@MainActor
public protocol NowPlayingPublishing: AnyObject {
    func publish(_ info: NowPlayingInfo?)
    func setRemoteCommandsEnabled(_ enabled: Bool, skipForwardSeconds: Int, skipBackwardSeconds: Int)
    func setRemoteCommandHandler(_ handler: @escaping @MainActor (RemotePlaybackCommand) -> Bool)
}

public enum NowPlayingChange {
    public static let elapsedDriftTolerance: TimeInterval = 2

    public static func shouldPublish(previous: NowPlayingInfo?, next: NowPlayingInfo?) -> Bool {
        switch (previous, next) {
        case (nil, nil):
            return false
        case (nil, _), (_, nil):
            return true
        case let (previous?, next?):
            if previous.trackID != next.trackID
                || previous.title != next.title
                || previous.artist != next.artist
                || previous.album != next.album
                || previous.duration != next.duration
                || previous.playbackRate != next.playbackRate
                || previous.isPlaying != next.isPlaying
                || previous.artworkData != next.artworkData {
                return true
            }
            let drift = next.elapsed - previous.elapsed
            if drift < 0 { return true }
            if !next.isPlaying { return drift > 0.01 }
            return drift >= elapsedDriftTolerance
        }
    }
}

public enum NowPlayingText {
    public static func status(
        isAvailable: Bool,
        preferences: NowPlayingPreferences,
        info: NowPlayingInfo?
    ) -> String {
        guard isAvailable else { return "Now Playing is unavailable in this player" }
        if !preferences.showsInNowPlaying && !preferences.acceptsRemoteCommands {
            return "Now Playing and media keys are both off"
        }
        var parts: [String] = []
        if preferences.showsInNowPlaying {
            if let info {
                parts.append(info.isPlaying ? "Now Playing shows \(info.title) as playing" : "Now Playing shows \(info.title) as paused")
            } else {
                parts.append("Now Playing is cleared until a track is loaded")
            }
        } else {
            parts.append("This player is hidden from Now Playing")
        }
        parts.append(preferences.acceptsRemoteCommands ? "media keys and headphone controls work" : "media keys are off")
        return parts.joined(separator: ", ")
    }

    public static func buttonTitle(preferences: NowPlayingPreferences) -> String {
        if preferences.showsInNowPlaying && preferences.acceptsRemoteCommands { return "Now Playing" }
        if !preferences.showsInNowPlaying && !preferences.acceptsRemoteCommands { return "Now Playing: Off" }
        if preferences.showsInNowPlaying { return "Now Playing: No Media Keys" }
        return "Now Playing: Keys Only"
    }

    public static func symbolName(preferences: NowPlayingPreferences) -> String {
        if !preferences.showsInNowPlaying && !preferences.acceptsRemoteCommands { return "play.slash" }
        return "play.rectangle.on.rectangle"
    }
}
