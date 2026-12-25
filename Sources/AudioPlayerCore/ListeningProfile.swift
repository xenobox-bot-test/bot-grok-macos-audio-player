import Foundation

public enum ListeningProfileIcon: String, Codable, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case headphones
    case car
    case moon
    case bolt
    case book
    case figureWalk
    case sparkles

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .headphones: return "Headphones"
        case .car: return "Commute"
        case .moon: return "Bedtime"
        case .bolt: return "Fast"
        case .book: return "Focus"
        case .figureWalk: return "Walk"
        case .sparkles: return "Custom"
        }
    }

    public var systemImage: String {
        switch self {
        case .headphones: return "headphones"
        case .car: return "car.fill"
        case .moon: return "moon.stars.fill"
        case .bolt: return "bolt.fill"
        case .book: return "book.fill"
        case .figureWalk: return "figure.walk"
        case .sparkles: return "sparkles"
        }
    }
}

public enum ListeningProfileError: Error, Equatable, Sendable {
    case emptyName
    case nameTooLong(maxLength: Int)
    case duplicateName
    case invalidPlaybackRate
    case invalidVolume
    case invalidStereoBalance
    case invalidSkipInterval
    case invalidSleepMinutes
    case profileNotFound
    case limitReached(maxCount: Int)
    case noPreviousSettings

    public var message: String {
        switch self {
        case .emptyName:
            return "Enter a name for this listening profile."
        case .nameTooLong(let maxLength):
            return "Profile name must be \(maxLength) characters or fewer."
        case .duplicateName:
            return "A listening profile with that name already exists."
        case .invalidPlaybackRate:
            return "Playback speed must be between 0.5x and 2.0x."
        case .invalidVolume:
            return "Volume must be between 0% and 100%."
        case .invalidStereoBalance:
            return "Stereo balance must be between -1.0 and 1.0."
        case .invalidSkipInterval:
            return "Skip intervals must use a supported preset duration."
        case .invalidSleepMinutes:
            return "Sleep timer minutes must be between 1 and 480."
        case .profileNotFound:
            return "That listening profile could not be found."
        case .limitReached(let maxCount):
            return "You can save up to \(maxCount) listening profiles."
        case .noPreviousSettings:
            return "There are no previous playback settings to restore."
        }
    }
}

public struct ListeningProfileSettings: Codable, Equatable, Hashable, Sendable {
    public var playbackRate: Float
    public var volume: Float
    public var stereoBalance: Float
    public var backwardSkipSeconds: Int
    public var forwardSkipSeconds: Int
    public var silenceSkippingEnabled: Bool
    public var crossfadeEnabled: Bool
    public var crossfadeLength: TrackCrossfadeLength
    public var sleepTimerMinutes: Int?

    public init(
        playbackRate: Float = 1.0,
        volume: Float = 1.0,
        stereoBalance: Float = 0.0,
        backwardSkipSeconds: Int = SkipInterval.defaultSeconds,
        forwardSkipSeconds: Int = SkipInterval.defaultSeconds,
        silenceSkippingEnabled: Bool = false,
        crossfadeEnabled: Bool = false,
        crossfadeLength: TrackCrossfadeLength = .default,
        sleepTimerMinutes: Int? = nil
    ) {
        self.playbackRate = playbackRate
        self.volume = volume
        self.stereoBalance = stereoBalance
        self.backwardSkipSeconds = backwardSkipSeconds
        self.forwardSkipSeconds = forwardSkipSeconds
        self.silenceSkippingEnabled = silenceSkippingEnabled
        self.crossfadeEnabled = crossfadeEnabled
        self.crossfadeLength = crossfadeLength
        self.sleepTimerMinutes = sleepTimerMinutes
    }

    public var summaryText: String {
        var parts: [String] = []
        let roundedRate = (Double(playbackRate) * 100).rounded() / 100
        parts.append(String(format: "%gx", roundedRate))
        parts.append("Vol \(Int((volume * 100).rounded()))%")
        parts.append("Skip \(backwardSkipSeconds)s/\(forwardSkipSeconds)s")
        if silenceSkippingEnabled {
            parts.append("Silence Skip")
        }
        if crossfadeEnabled {
            parts.append("Crossfade \(crossfadeLength.rawValue)s")
        }
        if let minutes = sleepTimerMinutes {
            parts.append("Sleep \(minutes)m")
        }
        return parts.joined(separator: " | ")
    }
}

public struct ListeningProfile: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var icon: ListeningProfileIcon
    public var settings: ListeningProfileSettings
    public var isPinned: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        icon: ListeningProfileIcon = .headphones,
        settings: ListeningProfileSettings = ListeningProfileSettings(),
        isPinned: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.settings = settings
        self.isPinned = isPinned
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public enum ListeningProfileLog {
    public static let maxCount = 50
    public static let maxNameLength = 60
    public static let maxSleepMinutes = 480

    public static func builtInTemplates(now: Date = Date()) -> [ListeningProfile] {
        [
            ListeningProfile(
                name: "Commute",
                icon: .car,
                settings: ListeningProfileSettings(
                    playbackRate: 1.35,
                    volume: 0.9,
                    stereoBalance: 0.0,
                    backwardSkipSeconds: 15,
                    forwardSkipSeconds: 30,
                    silenceSkippingEnabled: true,
                    crossfadeEnabled: false,
                    crossfadeLength: .fourSeconds,
                    sleepTimerMinutes: nil
                ),
                isPinned: true,
                createdAt: now,
                updatedAt: now
            ),
            ListeningProfile(
                name: "Deep Focus",
                icon: .book,
                settings: ListeningProfileSettings(
                    playbackRate: 1.0,
                    volume: 0.75,
                    stereoBalance: 0.0,
                    backwardSkipSeconds: 10,
                    forwardSkipSeconds: 10,
                    silenceSkippingEnabled: false,
                    crossfadeEnabled: false,
                    crossfadeLength: .fourSeconds,
                    sleepTimerMinutes: nil
                ),
                isPinned: false,
                createdAt: now,
                updatedAt: now
            ),
            ListeningProfile(
                name: "Bedtime",
                icon: .moon,
                settings: ListeningProfileSettings(
                    playbackRate: 0.9,
                    volume: 0.55,
                    stereoBalance: 0.0,
                    backwardSkipSeconds: 15,
                    forwardSkipSeconds: 15,
                    silenceSkippingEnabled: false,
                    crossfadeEnabled: true,
                    crossfadeLength: .fourSeconds,
                    sleepTimerMinutes: 30
                ),
                isPinned: true,
                createdAt: now,
                updatedAt: now
            ),
            ListeningProfile(
                name: "Quick Catch-Up",
                icon: .bolt,
                settings: ListeningProfileSettings(
                    playbackRate: 1.75,
                    volume: 0.85,
                    stereoBalance: 0.0,
                    backwardSkipSeconds: 30,
                    forwardSkipSeconds: 30,
                    silenceSkippingEnabled: true,
                    crossfadeEnabled: false,
                    crossfadeLength: .twoSeconds,
                    sleepTimerMinutes: nil
                ),
                isPinned: false,
                createdAt: now,
                updatedAt: now
            )
        ]
    }

    public static func validate(_ settings: ListeningProfileSettings) -> ListeningProfileError? {
        guard settings.playbackRate.isFinite,
              settings.playbackRate >= PlaybackRate.minimum,
              settings.playbackRate <= PlaybackRate.maximum else {
            return .invalidPlaybackRate
        }
        guard settings.volume.isFinite, settings.volume >= 0.0, settings.volume <= 1.0 else {
            return .invalidVolume
        }
        guard settings.stereoBalance.isFinite, settings.stereoBalance >= -1.0, settings.stereoBalance <= 1.0 else {
            return .invalidStereoBalance
        }
        guard SkipInterval.presets.contains(settings.backwardSkipSeconds),
              SkipInterval.presets.contains(settings.forwardSkipSeconds) else {
            return .invalidSkipInterval
        }
        if let minutes = settings.sleepTimerMinutes, (minutes < 1 || minutes > maxSleepMinutes) {
            return .invalidSleepMinutes
        }
        return nil
    }

    public static func sanitized(_ settings: ListeningProfileSettings) -> ListeningProfileSettings {
        let rate = PlaybackRate(settings.playbackRate).value
        let vol = settings.volume.isFinite ? min(max(settings.volume, 0.0), 1.0) : 1.0
        let bal = settings.stereoBalance.isFinite ? min(max(settings.stereoBalance, -1.0), 1.0) : 0.0
        let back = SkipInterval.normalized(settings.backwardSkipSeconds)
        let fwd = SkipInterval.normalized(settings.forwardSkipSeconds)
        let sleep: Int?
        if let m = settings.sleepTimerMinutes, m >= 1, m <= maxSleepMinutes {
            sleep = m
        } else {
            sleep = nil
        }
        return ListeningProfileSettings(
            playbackRate: rate,
            volume: vol,
            stereoBalance: bal,
            backwardSkipSeconds: back,
            forwardSkipSeconds: fwd,
            silenceSkippingEnabled: settings.silenceSkippingEnabled,
            crossfadeEnabled: settings.crossfadeEnabled,
            crossfadeLength: settings.crossfadeLength,
            sleepTimerMinutes: sleep
        )
    }

    public static func normalized(_ profiles: [ListeningProfile]) -> [ListeningProfile] {
        var result: [ListeningProfile] = []
        var seenIDs = Set<UUID>()
        var seenNames = Set<String>()
        for profile in profiles {
            guard !seenIDs.contains(profile.id) else { continue }
            let trimmed = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let cappedName = String(trimmed.prefix(maxNameLength))
            let key = cappedName.lowercased()
            guard !seenNames.contains(key) else { continue }
            seenIDs.insert(profile.id)
            seenNames.insert(key)
            result.append(
                ListeningProfile(
                    id: profile.id,
                    name: cappedName,
                    icon: profile.icon,
                    settings: sanitized(profile.settings),
                    isPinned: profile.isPinned,
                    createdAt: profile.createdAt,
                    updatedAt: profile.updatedAt
                )
            )
            if result.count >= maxCount {
                break
            }
        }
        return result
    }

    public static func create(
        in profiles: [ListeningProfile],
        name: String,
        icon: ListeningProfileIcon,
        settings: ListeningProfileSettings,
        isPinned: Bool = false,
        now: Date = Date(),
        id: UUID = UUID()
    ) -> Result<(profiles: [ListeningProfile], profile: ListeningProfile), ListeningProfileError> {
        let current = normalized(profiles)
        if current.count >= maxCount {
            return .failure(.limitReached(maxCount: maxCount))
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return .failure(.emptyName)
        }
        if trimmed.count > maxNameLength {
            return .failure(.nameTooLong(maxLength: maxNameLength))
        }
        if let error = validate(settings) {
            return .failure(error)
        }
        let key = trimmed.lowercased()
        if current.contains(where: { $0.name.lowercased() == key }) {
            return .failure(.duplicateName)
        }
        let profile = ListeningProfile(
            id: id,
            name: trimmed,
            icon: icon,
            settings: settings,
            isPinned: isPinned,
            createdAt: now,
            updatedAt: now
        )
        var updated = current
        updated.append(profile)
        return .success((updated, profile))
    }

    public static func update(
        in profiles: [ListeningProfile],
        id: UUID,
        name: String,
        icon: ListeningProfileIcon,
        settings: ListeningProfileSettings,
        isPinned: Bool,
        now: Date = Date()
    ) -> Result<(profiles: [ListeningProfile], profile: ListeningProfile), ListeningProfileError> {
        var current = normalized(profiles)
        guard let index = current.firstIndex(where: { $0.id == id }) else {
            return .failure(.profileNotFound)
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return .failure(.emptyName)
        }
        if trimmed.count > maxNameLength {
            return .failure(.nameTooLong(maxLength: maxNameLength))
        }
        if let error = validate(settings) {
            return .failure(error)
        }
        let key = trimmed.lowercased()
        if current.contains(where: { $0.id != id && $0.name.lowercased() == key }) {
            return .failure(.duplicateName)
        }
        var updatedProfile = current[index]
        updatedProfile.name = trimmed
        updatedProfile.icon = icon
        updatedProfile.settings = settings
        updatedProfile.isPinned = isPinned
        updatedProfile.updatedAt = now
        current[index] = updatedProfile
        return .success((current, updatedProfile))
    }

    public static func duplicate(
        in profiles: [ListeningProfile],
        id: UUID,
        now: Date = Date(),
        newID: UUID = UUID()
    ) -> Result<(profiles: [ListeningProfile], profile: ListeningProfile), ListeningProfileError> {
        let current = normalized(profiles)
        if current.count >= maxCount {
            return .failure(.limitReached(maxCount: maxCount))
        }
        guard let source = current.first(where: { $0.id == id }) else {
            return .failure(.profileNotFound)
        }
        let existingKeys = Set(current.map { $0.name.lowercased() })
        let baseName = String(source.name.prefix(maxNameLength - 6))
        var candidate = "\(baseName) Copy"
        var suffix = 2
        while existingKeys.contains(candidate.lowercased()) {
            let suffixText = " Copy \(suffix)"
            candidate = "\(String(source.name.prefix(maxNameLength - suffixText.count)))\(suffixText)"
            suffix += 1
        }
        let copy = ListeningProfile(
            id: newID,
            name: candidate,
            icon: source.icon,
            settings: source.settings,
            isPinned: false,
            createdAt: now,
            updatedAt: now
        )
        var updated = current
        updated.append(copy)
        return .success((updated, copy))
    }

    public static func remove(from profiles: [ListeningProfile], id: UUID) -> Result<[ListeningProfile], ListeningProfileError> {
        var current = normalized(profiles)
        guard let index = current.firstIndex(where: { $0.id == id }) else {
            return .failure(.profileNotFound)
        }
        current.remove(at: index)
        return .success(current)
    }

    public static func togglePinned(
        in profiles: [ListeningProfile],
        id: UUID,
        now: Date = Date()
    ) -> Result<(profiles: [ListeningProfile], profile: ListeningProfile), ListeningProfileError> {
        var current = normalized(profiles)
        guard let index = current.firstIndex(where: { $0.id == id }) else {
            return .failure(.profileNotFound)
        }
        var item = current[index]
        item.isPinned.toggle()
        item.updatedAt = now
        current[index] = item
        return .success((current, item))
    }

    public static func ordered(_ profiles: [ListeningProfile], search: String = "") -> [ListeningProfile] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = profiles.filter { profile in
            guard !query.isEmpty else { return true }
            return profile.name.lowercased().contains(query)
                || profile.icon.title.lowercased().contains(query)
                || profile.settings.summaryText.lowercased().contains(query)
        }
        return filtered.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned {
                return lhs.isPinned && !rhs.isPinned
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }
}

struct SkippedListeningProfileEntry: Decodable {
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(SkippedListeningProfileEntry.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(SkippedListeningProfileEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}

enum LibrarySnapshotListeningProfileKeys: String, CodingKey {
    case listeningProfiles
}

extension LibrarySnapshot {
    static func decodeListeningProfiles(from decoder: Decoder) -> [ListeningProfile] {
        guard let container = try? decoder.container(keyedBy: LibrarySnapshotListeningProfileKeys.self),
              var array = try? container.nestedUnkeyedContainer(forKey: .listeningProfiles) else { return [] }
        var profiles: [ListeningProfile] = []
        while !array.isAtEnd {
            if let item = try? array.decode(ListeningProfile.self) {
                profiles.append(item)
            } else if (try? array.decode(SkippedListeningProfileEntry.self)) == nil {
                break
            }
        }
        return ListeningProfileLog.normalized(profiles)
    }
}
