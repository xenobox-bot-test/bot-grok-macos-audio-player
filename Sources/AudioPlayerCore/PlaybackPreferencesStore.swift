import Foundation

public struct PlaybackPreferences: Codable, Equatable, Sendable {
    public static let defaults = PlaybackPreferences()

    public var rate: Float
    public var silenceSkippingEnabled: Bool
    public var silenceThresholdDBFS: Double
    public var lastCustomSleepMinutes: Double?
    public var automaticallySkipsFailedTracks: Bool
    public var consecutiveFailureLimit: Int
    public var backwardSkipSeconds: Int
    public var forwardSkipSeconds: Int
    public var volume: Float
    public var isMuted: Bool
    public var repeatMode: RepeatMode
    public var shuffleEnabled: Bool
    public var resumeRewindSeconds: Int
    public var shortcutAssignments: [String: PlaybackShortcutAssignment]
    public var librarySortOrder: String
    public var groupsLibraryByShow: Bool
    public var libraryDurationFilter: String
    public var sleepFadeOutEnabled: Bool
    public var crossfadeEnabled: Bool
    public var crossfadeSeconds: Int
    public var trackTimeDisplayMode: String
    public var stereoBalance: Float
    public var dailyListeningGoalMinutes: Int
    public var libraryRatingFilter: String

    public init(
        rate: Float = 1.0,
        silenceSkippingEnabled: Bool = false,
        silenceThresholdDBFS: Double = -40,
        lastCustomSleepMinutes: Double? = nil,
        automaticallySkipsFailedTracks: Bool = true,
        consecutiveFailureLimit: Int = 5,
        backwardSkipSeconds: Int = SkipInterval.defaultSeconds,
        forwardSkipSeconds: Int = SkipInterval.defaultSeconds,
        volume: Float = PlaybackVolume.default,
        isMuted: Bool = false,
        repeatMode: RepeatMode = .off,
        shuffleEnabled: Bool = false,
        resumeRewindSeconds: Int = ResumeRewind.off,
        shortcutAssignments: [String: PlaybackShortcutAssignment] = [:],
        librarySortOrder: String = LibrarySortOrder.libraryOrder.rawValue,
        groupsLibraryByShow: Bool = false,
        libraryDurationFilter: String = LibraryDurationFilter.anyLength.rawValue,
        sleepFadeOutEnabled: Bool = false,
        crossfadeEnabled: Bool = false,
        crossfadeSeconds: Int = TrackCrossfadeLength.default.rawValue,
        trackTimeDisplayMode: String = TrackTimeDisplayMode.default.rawValue,
        stereoBalance: Float = StereoBalance.center,
        dailyListeningGoalMinutes: Int = DailyListeningGoal.off,
        libraryRatingFilter: String = LibraryRatingFilter.anyRating.rawValue
    ) {
        self.rate = PlaybackRate(rate).value
        self.silenceSkippingEnabled = silenceSkippingEnabled
        self.silenceThresholdDBFS = silenceThresholdDBFS.isFinite ? min(silenceThresholdDBFS, 0) : -40
        self.lastCustomSleepMinutes = Self.normalizedCustomSleepMinutes(lastCustomSleepMinutes)
        self.automaticallySkipsFailedTracks = automaticallySkipsFailedTracks
        self.consecutiveFailureLimit = Self.normalizedConsecutiveFailureLimit(consecutiveFailureLimit)
        self.backwardSkipSeconds = SkipInterval.normalized(backwardSkipSeconds)
        self.forwardSkipSeconds = SkipInterval.normalized(forwardSkipSeconds)
        self.volume = PlaybackVolume.clamped(volume)
        self.isMuted = isMuted
        self.repeatMode = repeatMode
        self.shuffleEnabled = shuffleEnabled
        self.resumeRewindSeconds = ResumeRewind.normalized(resumeRewindSeconds)
        self.shortcutAssignments = PlaybackShortcutMap.storage(PlaybackShortcutMap.normalized(shortcutAssignments))
        self.librarySortOrder = LibrarySortOrder.stored(librarySortOrder).rawValue
        self.groupsLibraryByShow = groupsLibraryByShow
        self.libraryDurationFilter = LibraryDurationFilter.stored(libraryDurationFilter).rawValue
        self.sleepFadeOutEnabled = sleepFadeOutEnabled
        self.crossfadeEnabled = crossfadeEnabled
        self.crossfadeSeconds = TrackCrossfadeLength.stored(crossfadeSeconds).rawValue
        self.trackTimeDisplayMode = TrackTimeDisplayMode.stored(trackTimeDisplayMode).rawValue
        self.stereoBalance = StereoBalance.clamped(stereoBalance)
        self.dailyListeningGoalMinutes = DailyListeningGoal.normalized(dailyListeningGoalMinutes)
        self.libraryRatingFilter = LibraryRatingFilter.stored(libraryRatingFilter).rawValue
    }

    public static func normalizedConsecutiveFailureLimit(_ limit: Int) -> Int {
        min(max(limit, 1), 20)
    }

    public static func normalizedCustomSleepMinutes(_ minutes: Double?) -> Double? {
        guard let minutes, minutes.isFinite, minutes >= 1, minutes <= 720 else { return nil }
        return minutes
    }

    private enum CodingKeys: String, CodingKey {
        case rate
        case silenceSkippingEnabled
        case silenceThresholdDBFS
        case lastCustomSleepMinutes
        case automaticallySkipsFailedTracks
        case consecutiveFailureLimit
        case backwardSkipSeconds
        case forwardSkipSeconds
        case volume
        case isMuted
        case repeatMode
        case shuffleEnabled
        case resumeRewindSeconds
        case shortcutAssignments
        case librarySortOrder
        case groupsLibraryByShow
        case libraryDurationFilter
        case sleepFadeOutEnabled
        case crossfadeEnabled
        case crossfadeSeconds
        case trackTimeDisplayMode
        case stereoBalance
        case dailyListeningGoalMinutes
        case libraryRatingFilter
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rate = try container.decodeIfPresent(Float.self, forKey: .rate) ?? 1.0
        let silenceSkippingEnabled = try container.decodeIfPresent(Bool.self, forKey: .silenceSkippingEnabled) ?? false
        let silenceThresholdDBFS = try container.decodeIfPresent(Double.self, forKey: .silenceThresholdDBFS) ?? -40
        let lastCustomSleepMinutes = try container.decodeIfPresent(Double.self, forKey: .lastCustomSleepMinutes)
        let automaticallySkipsFailedTracks = try container.decodeIfPresent(Bool.self, forKey: .automaticallySkipsFailedTracks) ?? true
        let consecutiveFailureLimit = try container.decodeIfPresent(Int.self, forKey: .consecutiveFailureLimit) ?? 5
        let backwardSkipSeconds = try? container.decodeIfPresent(Int.self, forKey: .backwardSkipSeconds)
        let forwardSkipSeconds = try? container.decodeIfPresent(Int.self, forKey: .forwardSkipSeconds)
        let volume = (try? container.decodeIfPresent(Float.self, forKey: .volume)) ?? PlaybackVolume.default
        let isMuted = (try? container.decodeIfPresent(Bool.self, forKey: .isMuted)) ?? false
        let repeatMode = (try? container.decodeIfPresent(RepeatMode.self, forKey: .repeatMode)) ?? .off
        let shuffleEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .shuffleEnabled)) ?? false
        let resumeRewindSeconds = (try? container.decodeIfPresent(Int.self, forKey: .resumeRewindSeconds)) ?? ResumeRewind.off
        let shortcutAssignments = (try? container.decodeIfPresent(LenientShortcutAssignments.self, forKey: .shortcutAssignments))?.assignments ?? [:]
        let librarySortOrder = (try? container.decodeIfPresent(String.self, forKey: .librarySortOrder)) ?? LibrarySortOrder.libraryOrder.rawValue
        let groupsLibraryByShow = (try? container.decodeIfPresent(Bool.self, forKey: .groupsLibraryByShow)) ?? false
        let libraryDurationFilter = (try? container.decodeIfPresent(String.self, forKey: .libraryDurationFilter)) ?? LibraryDurationFilter.anyLength.rawValue
        let sleepFadeOutEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .sleepFadeOutEnabled)) ?? false
        let crossfadeEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .crossfadeEnabled)) ?? false
        let crossfadeSeconds = (try? container.decodeIfPresent(Int.self, forKey: .crossfadeSeconds)) ?? TrackCrossfadeLength.default.rawValue
        let trackTimeDisplayMode = (try? container.decodeIfPresent(String.self, forKey: .trackTimeDisplayMode)) ?? TrackTimeDisplayMode.default.rawValue
        let stereoBalance = (try? container.decodeIfPresent(Float.self, forKey: .stereoBalance)) ?? StereoBalance.center
        let dailyListeningGoalMinutes = (try? container.decodeIfPresent(Int.self, forKey: .dailyListeningGoalMinutes)) ?? DailyListeningGoal.off
        let libraryRatingFilter = (try? container.decodeIfPresent(String.self, forKey: .libraryRatingFilter)) ?? LibraryRatingFilter.anyRating.rawValue
        self.init(
            rate: rate,
            silenceSkippingEnabled: silenceSkippingEnabled,
            silenceThresholdDBFS: silenceThresholdDBFS,
            lastCustomSleepMinutes: lastCustomSleepMinutes,
            automaticallySkipsFailedTracks: automaticallySkipsFailedTracks,
            consecutiveFailureLimit: consecutiveFailureLimit,
            backwardSkipSeconds: backwardSkipSeconds ?? SkipInterval.defaultSeconds,
            forwardSkipSeconds: forwardSkipSeconds ?? SkipInterval.defaultSeconds,
            volume: volume,
            isMuted: isMuted,
            repeatMode: repeatMode,
            shuffleEnabled: shuffleEnabled,
            resumeRewindSeconds: resumeRewindSeconds,
            shortcutAssignments: shortcutAssignments,
            librarySortOrder: librarySortOrder,
            groupsLibraryByShow: groupsLibraryByShow,
            libraryDurationFilter: libraryDurationFilter,
            sleepFadeOutEnabled: sleepFadeOutEnabled,
            crossfadeEnabled: crossfadeEnabled,
            crossfadeSeconds: crossfadeSeconds,
            trackTimeDisplayMode: trackTimeDisplayMode,
            stereoBalance: stereoBalance,
            dailyListeningGoalMinutes: dailyListeningGoalMinutes,
            libraryRatingFilter: libraryRatingFilter
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(rate, forKey: .rate)
        try container.encode(silenceSkippingEnabled, forKey: .silenceSkippingEnabled)
        try container.encode(silenceThresholdDBFS, forKey: .silenceThresholdDBFS)
        try container.encodeIfPresent(lastCustomSleepMinutes, forKey: .lastCustomSleepMinutes)
        try container.encode(automaticallySkipsFailedTracks, forKey: .automaticallySkipsFailedTracks)
        try container.encode(consecutiveFailureLimit, forKey: .consecutiveFailureLimit)
        try container.encode(backwardSkipSeconds, forKey: .backwardSkipSeconds)
        try container.encode(forwardSkipSeconds, forKey: .forwardSkipSeconds)
        try container.encode(volume, forKey: .volume)
        try container.encode(isMuted, forKey: .isMuted)
        try container.encode(repeatMode, forKey: .repeatMode)
        try container.encode(shuffleEnabled, forKey: .shuffleEnabled)
        try container.encode(resumeRewindSeconds, forKey: .resumeRewindSeconds)
        if !shortcutAssignments.isEmpty {
            try container.encode(shortcutAssignments, forKey: .shortcutAssignments)
        }
        if librarySortOrder != LibrarySortOrder.libraryOrder.rawValue {
            try container.encode(librarySortOrder, forKey: .librarySortOrder)
        }
        if groupsLibraryByShow {
            try container.encode(groupsLibraryByShow, forKey: .groupsLibraryByShow)
        }
        if libraryDurationFilter != LibraryDurationFilter.anyLength.rawValue {
            try container.encode(libraryDurationFilter, forKey: .libraryDurationFilter)
        }
        if sleepFadeOutEnabled {
            try container.encode(sleepFadeOutEnabled, forKey: .sleepFadeOutEnabled)
        }
        if crossfadeEnabled {
            try container.encode(crossfadeEnabled, forKey: .crossfadeEnabled)
        }
        if crossfadeSeconds != TrackCrossfadeLength.default.rawValue {
            try container.encode(crossfadeSeconds, forKey: .crossfadeSeconds)
        }
        if trackTimeDisplayMode != TrackTimeDisplayMode.default.rawValue {
            try container.encode(trackTimeDisplayMode, forKey: .trackTimeDisplayMode)
        }
        if stereoBalance != StereoBalance.center {
            try container.encode(stereoBalance, forKey: .stereoBalance)
        }
        if dailyListeningGoalMinutes != DailyListeningGoal.off {
            try container.encode(dailyListeningGoalMinutes, forKey: .dailyListeningGoalMinutes)
        }
        if libraryRatingFilter != LibraryRatingFilter.anyRating.rawValue {
            try container.encode(libraryRatingFilter, forKey: .libraryRatingFilter)
        }
    }
}

@MainActor
public protocol PlaybackPreferencesStore: AnyObject {
    func loadPreferences() -> PlaybackPreferences
    func savePreferences(_ preferences: PlaybackPreferences)
    var corruptionBackupURL: URL? { get }
}

public extension PlaybackPreferencesStore {
    var corruptionBackupURL: URL? { nil }
}

@MainActor
public final class InMemoryPlaybackPreferencesStore: PlaybackPreferencesStore {
    private var preferences: PlaybackPreferences
    public private(set) var saveCount = 0

    public init(preferences: PlaybackPreferences = .defaults) {
        self.preferences = preferences
    }

    public func loadPreferences() -> PlaybackPreferences {
        preferences
    }

    public func savePreferences(_ preferences: PlaybackPreferences) {
        self.preferences = preferences
        saveCount += 1
    }
}

@MainActor
public final class FilePlaybackPreferencesStore: PlaybackPreferencesStore {
    public let fileURL: URL
    public private(set) var lastError: String?
    public private(set) var recoveredFromCorruption = false
    public private(set) var corruptionBackupURL: URL?

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadPreferences() -> PlaybackPreferences {
        recoveredFromCorruption = false
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return .defaults }
        guard let data = try? Data(contentsOf: fileURL) else {
            lastError = "unreadable"
            return .defaults
        }
        do {
            let decoded = try JSONDecoder().decode(PlaybackPreferences.self, from: data)
            lastError = nil
            return decoded
        } catch {
            lastError = String(describing: error)
            recoveredFromCorruption = true
            corruptionBackupURL = CorruptStoreBackup.preserveCorruptedFile(at: fileURL) ?? corruptionBackupURL
            return .defaults
        }
    }

    public func savePreferences(_ preferences: PlaybackPreferences) {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(preferences)
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: fileURL, options: .atomic)
            lastError = nil
        } catch {
            lastError = String(describing: error)
        }
    }
}

struct LenientShortcutAssignments: Decodable {
    struct EntryKey: CodingKey {
        let stringValue: String
        let intValue: Int? = nil

        init?(stringValue: String) {
            self.stringValue = stringValue
        }

        init?(intValue: Int) {
            return nil
        }
    }

    let assignments: [String: PlaybackShortcutAssignment]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: EntryKey.self)
        var decoded: [String: PlaybackShortcutAssignment] = [:]
        for key in container.allKeys {
            if let assignment = try? container.decode(PlaybackShortcutAssignment.self, forKey: key) {
                decoded[key.stringValue] = assignment
            }
        }
        assignments = decoded
    }
}
