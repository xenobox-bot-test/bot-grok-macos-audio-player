import Foundation

public enum TimeBudgetSource: String, Codable, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case unplayedAndInProgress
    case unplayedOnly
    case inProgressOnly
    case listenLater
    case allLibrary

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .unplayedAndInProgress: return "Unplayed & In Progress"
        case .unplayedOnly: return "Unplayed Only"
        case .inProgressOnly: return "In Progress Only"
        case .listenLater: return "Listen Later"
        case .allLibrary: return "All Library"
        }
    }
}

public enum TimeBudgetStrategy: String, Codable, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case bestFit
    case shortestFirst
    case longestFirst
    case libraryOrder

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .bestFit: return "Best Fit"
        case .shortestFirst: return "Shortest First"
        case .longestFirst: return "Longest First"
        case .libraryOrder: return "Keep Order"
        }
    }
}

public enum TimeBudgetError: Error, Equatable, Sendable {
    case emptyName
    case nameTooLong(maxLength: Int)
    case duplicateName
    case invalidBudgetMinutes
    case invalidOverflowMinutes
    case invalidMaxTracks
    case presetNotFound
    case limitReached(maxCount: Int)
    case noTracksFit

    public var message: String {
        switch self {
        case .emptyName:
            return "Enter a name for this time budget preset."
        case .nameTooLong(let maxLength):
            return "Preset name must be \(maxLength) characters or fewer."
        case .duplicateName:
            return "A time budget preset with that name already exists."
        case .invalidBudgetMinutes:
            return "Time budget must be between 5 and 600 minutes."
        case .invalidOverflowMinutes:
            return "Allowed overflow must be between 0 and 15 minutes."
        case .invalidMaxTracks:
            return "Maximum track count must be between 1 and 50."
        case .presetNotFound:
            return "That time budget preset could not be found."
        case .limitReached(let maxCount):
            return "You can save up to \(maxCount) time budget presets."
        case .noTracksFit:
            return "No tracks fit within the current time budget."
        }
    }
}

public struct TimeBudgetPreset: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var budgetMinutes: Int
    public var overflowMinutes: Int
    public var source: TimeBudgetSource
    public var strategy: TimeBudgetStrategy
    public var useEffectivePlaybackSpeed: Bool
    public var maxTracks: Int?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        budgetMinutes: Int,
        overflowMinutes: Int = 0,
        source: TimeBudgetSource = .unplayedAndInProgress,
        strategy: TimeBudgetStrategy = .bestFit,
        useEffectivePlaybackSpeed: Bool = true,
        maxTracks: Int? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.budgetMinutes = budgetMinutes
        self.overflowMinutes = overflowMinutes
        self.source = source
        self.strategy = strategy
        self.useEffectivePlaybackSpeed = useEffectivePlaybackSpeed
        self.maxTracks = maxTracks
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var budgetSeconds: TimeInterval {
        TimeInterval(budgetMinutes * 60)
    }

    public var maxAllowedSeconds: TimeInterval {
        TimeInterval((budgetMinutes + overflowMinutes) * 60)
    }

    public var summaryText: String {
        var parts = ["\(budgetMinutes)m", source.title, strategy.title]
        if overflowMinutes > 0 {
            parts.append("+\(overflowMinutes)m flex")
        }
        if let maxTracks {
            parts.append("Max \(maxTracks)")
        }
        return parts.joined(separator: " | ")
    }
}

public struct TimeBudgetCandidate: Equatable, Hashable, Sendable {
    public var trackID: UUID
    public var rawDuration: TimeInterval
    public var playbackRate: Float
    public var inProgress: Bool

    public init(trackID: UUID, rawDuration: TimeInterval, playbackRate: Float = 1.0, inProgress: Bool = false) {
        self.trackID = trackID
        self.rawDuration = rawDuration
        self.playbackRate = playbackRate
        self.inProgress = inProgress
    }

    public var effectiveDuration: TimeInterval {
        guard rawDuration.isFinite, rawDuration > 0 else { return 0 }
        let safeRate = PlaybackRate(playbackRate).value
        return rawDuration / Double(safeRate)
    }
}

public struct TimeBudgetPlanItem: Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID { trackID }
    public var trackID: UUID
    public var rawDuration: TimeInterval
    public var effectiveDuration: TimeInterval
    public var playbackRate: Float

    public init(trackID: UUID, rawDuration: TimeInterval, effectiveDuration: TimeInterval, playbackRate: Float) {
        self.trackID = trackID
        self.rawDuration = rawDuration
        self.effectiveDuration = effectiveDuration
        self.playbackRate = playbackRate
    }
}

public struct TimeBudgetPlan: Equatable, Hashable, Sendable {
    public var budgetSeconds: TimeInterval
    public var maxAllowedSeconds: TimeInterval
    public var items: [TimeBudgetPlanItem]
    public var totalRawDuration: TimeInterval
    public var totalEffectiveDuration: TimeInterval
    public var skippedTooLongCount: Int

    public init(
        budgetSeconds: TimeInterval,
        maxAllowedSeconds: TimeInterval,
        items: [TimeBudgetPlanItem],
        totalRawDuration: TimeInterval,
        totalEffectiveDuration: TimeInterval,
        skippedTooLongCount: Int
    ) {
        self.budgetSeconds = budgetSeconds
        self.maxAllowedSeconds = maxAllowedSeconds
        self.items = items
        self.totalRawDuration = totalRawDuration
        self.totalEffectiveDuration = totalEffectiveDuration
        self.skippedTooLongCount = skippedTooLongCount
    }

    public var remainingBudgetSeconds: TimeInterval {
        max(0, budgetSeconds - totalEffectiveDuration)
    }

    public var utilizationFraction: Double {
        guard budgetSeconds > 0 else { return 0 }
        return min(1.0, max(0.0, totalEffectiveDuration / budgetSeconds))
    }
}

public enum TimeBudgetPlanner {
    public static func buildPlan(
        candidates: [TimeBudgetCandidate],
        budgetMinutes: Int,
        overflowMinutes: Int = 0,
        strategy: TimeBudgetStrategy = .bestFit,
        useEffectivePlaybackSpeed: Bool = true,
        maxTracks: Int? = nil
    ) -> TimeBudgetPlan {
        let clampedBudget = min(max(budgetMinutes, TimeBudgetPresetLog.minBudgetMinutes), TimeBudgetPresetLog.maxBudgetMinutes)
        let clampedOverflow = min(max(overflowMinutes, 0), TimeBudgetPresetLog.maxOverflowMinutes)
        let budgetSeconds = TimeInterval(clampedBudget * 60)
        let maxAllowedSeconds = TimeInterval((clampedBudget + clampedOverflow) * 60)
        let trackCap = maxTracks.map { min(max($0, 1), TimeBudgetPresetLog.maxTracksLimit) }

        var valid: [(candidate: TimeBudgetCandidate, duration: TimeInterval, index: Int)] = []
        var seen = Set<UUID>()
        var skippedTooLong = 0

        for (idx, candidate) in candidates.enumerated() {
            guard seen.insert(candidate.trackID).inserted else { continue }
            guard candidate.rawDuration.isFinite, candidate.rawDuration > 0 else { continue }
            let dur = useEffectivePlaybackSpeed ? candidate.effectiveDuration : candidate.rawDuration
            guard dur.isFinite, dur > 0 else { continue }
            if dur > maxAllowedSeconds {
                skippedTooLong += 1
                continue
            }
            valid.append((candidate, dur, idx))
        }

        let selected: [(candidate: TimeBudgetCandidate, duration: TimeInterval, index: Int)]
        switch strategy {
        case .bestFit:
            selected = packBestFit(valid, capacity: maxAllowedSeconds, maxTracks: trackCap)
        case .shortestFirst:
            let sorted = valid.sorted { lhs, rhs in
                if lhs.duration != rhs.duration { return lhs.duration < rhs.duration }
                return lhs.index < rhs.index
            }
            selected = packGreedy(sorted, capacity: maxAllowedSeconds, maxTracks: trackCap)
        case .longestFirst:
            let sorted = valid.sorted { lhs, rhs in
                if lhs.duration != rhs.duration { return lhs.duration > rhs.duration }
                return lhs.index < rhs.index
            }
            selected = packGreedy(sorted, capacity: maxAllowedSeconds, maxTracks: trackCap)
        case .libraryOrder:
            selected = packGreedy(valid, capacity: maxAllowedSeconds, maxTracks: trackCap)
        }

        let items = selected.map { entry in
            TimeBudgetPlanItem(
                trackID: entry.candidate.trackID,
                rawDuration: entry.candidate.rawDuration,
                effectiveDuration: entry.duration,
                playbackRate: useEffectivePlaybackSpeed ? PlaybackRate(entry.candidate.playbackRate).value : 1.0
            )
        }
        let totalRaw = items.reduce(0.0) { $0 + $1.rawDuration }
        let totalEffective = items.reduce(0.0) { $0 + $1.effectiveDuration }

        return TimeBudgetPlan(
            budgetSeconds: budgetSeconds,
            maxAllowedSeconds: maxAllowedSeconds,
            items: items,
            totalRawDuration: totalRaw,
            totalEffectiveDuration: totalEffective,
            skippedTooLongCount: skippedTooLong
        )
    }

    private static func packGreedy(
        _ entries: [(candidate: TimeBudgetCandidate, duration: TimeInterval, index: Int)],
        capacity: TimeInterval,
        maxTracks: Int?
    ) -> [(candidate: TimeBudgetCandidate, duration: TimeInterval, index: Int)] {
        var result: [(candidate: TimeBudgetCandidate, duration: TimeInterval, index: Int)] = []
        var used: TimeInterval = 0
        for entry in entries {
            if let maxTracks, result.count >= maxTracks {
                break
            }
            if used + entry.duration <= capacity + 0.0001 {
                result.append(entry)
                used += entry.duration
            }
        }
        return result
    }

    private static func packBestFit(
        _ entries: [(candidate: TimeBudgetCandidate, duration: TimeInterval, index: Int)],
        capacity: TimeInterval,
        maxTracks: Int?
    ) -> [(candidate: TimeBudgetCandidate, duration: TimeInterval, index: Int)] {
        guard !entries.isEmpty else { return [] }
        let pool = Array(entries.prefix(120))
        let bucketSeconds: Double = 15.0
        let maxBuckets = Int((capacity / bucketSeconds).rounded(.down))
        guard maxBuckets > 0, maxBuckets <= 2_500 else {
            let sorted = pool.sorted { lhs, rhs in
                if lhs.duration != rhs.duration { return lhs.duration > rhs.duration }
                return lhs.index < rhs.index
            }
            return packGreedy(sorted, capacity: capacity, maxTracks: maxTracks)
        }

        struct State {
            var exactSeconds: TimeInterval
            var indices: [Int]
            var inProgressCount: Int
        }

        var dp: [State?] = Array(repeating: nil, count: maxBuckets + 1)
        dp[0] = State(exactSeconds: 0, indices: [], inProgressCount: 0)

        for (itemIdx, entry) in pool.enumerated() {
            let weight = max(1, Int((entry.duration / bucketSeconds).rounded(.up)))
            guard weight <= maxBuckets else { continue }
            for b in stride(from: maxBuckets, through: weight, by: -1) {
                guard let prev = dp[b - weight] else { continue }
                if let maxTracks, prev.indices.count >= maxTracks { continue }
                let nextExact = prev.exactSeconds + entry.duration
                guard nextExact <= capacity + 0.0001 else { continue }
                let nextInProgress = prev.inProgressCount + (entry.candidate.inProgress ? 1 : 0)
                let candidateState = State(
                    exactSeconds: nextExact,
                    indices: prev.indices + [itemIdx],
                    inProgressCount: nextInProgress
                )
                if let existing = dp[b] {
                    if candidateState.exactSeconds > existing.exactSeconds + 0.0001
                        || (abs(candidateState.exactSeconds - existing.exactSeconds) <= 0.0001
                            && candidateState.inProgressCount > existing.inProgressCount) {
                        dp[b] = candidateState
                    }
                } else {
                    dp[b] = candidateState
                }
            }
        }

        var bestState = dp[0]!
        for state in dp.compactMap({ $0 }) {
            if state.exactSeconds > bestState.exactSeconds + 0.0001 {
                bestState = state
            } else if abs(state.exactSeconds - bestState.exactSeconds) <= 0.0001 {
                if state.inProgressCount > bestState.inProgressCount
                    || (state.inProgressCount == bestState.inProgressCount && state.indices.count < bestState.indices.count) {
                    bestState = state
                }
            }
        }
        return bestState.indices.map { pool[$0] }
    }
}

public enum TimeBudgetPresetLog {
    public static let maxCount = 40
    public static let maxNameLength = 60
    public static let minBudgetMinutes = 5
    public static let maxBudgetMinutes = 600
    public static let maxOverflowMinutes = 15
    public static let maxTracksLimit = 50

    public static func builtInPresets(now: Date = Date()) -> [TimeBudgetPreset] {
        [
            TimeBudgetPreset(
                name: "Quick Walk (20m)",
                budgetMinutes: 20,
                overflowMinutes: 2,
                source: .unplayedAndInProgress,
                strategy: .bestFit,
                useEffectivePlaybackSpeed: true,
                maxTracks: nil,
                createdAt: now,
                updatedAt: now
            ),
            TimeBudgetPreset(
                name: "Commute (45m)",
                budgetMinutes: 45,
                overflowMinutes: 5,
                source: .unplayedAndInProgress,
                strategy: .bestFit,
                useEffectivePlaybackSpeed: true,
                maxTracks: nil,
                createdAt: now,
                updatedAt: now
            ),
            TimeBudgetPreset(
                name: "Deep Session (90m)",
                budgetMinutes: 90,
                overflowMinutes: 5,
                source: .listenLater,
                strategy: .libraryOrder,
                useEffectivePlaybackSpeed: true,
                maxTracks: nil,
                createdAt: now,
                updatedAt: now
            )
        ]
    }

    public static func validate(
        name: String,
        budgetMinutes: Int,
        overflowMinutes: Int,
        maxTracks: Int?
    ) -> TimeBudgetError? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .emptyName }
        if trimmed.count > maxNameLength { return .nameTooLong(maxLength: maxNameLength) }
        if budgetMinutes < minBudgetMinutes || budgetMinutes > maxBudgetMinutes { return .invalidBudgetMinutes }
        if overflowMinutes < 0 || overflowMinutes > maxOverflowMinutes { return .invalidOverflowMinutes }
        if let maxTracks, (maxTracks < 1 || maxTracks > maxTracksLimit) { return .invalidMaxTracks }
        return nil
    }

    public static func normalized(_ presets: [TimeBudgetPreset]) -> [TimeBudgetPreset] {
        var result: [TimeBudgetPreset] = []
        var seenIDs = Set<UUID>()
        var seenNames = Set<String>()
        for preset in presets {
            guard !seenIDs.contains(preset.id) else { continue }
            let trimmed = preset.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let capped = String(trimmed.prefix(maxNameLength))
            let key = capped.lowercased()
            guard !seenNames.contains(key) else { continue }
            let budget = min(max(preset.budgetMinutes, minBudgetMinutes), maxBudgetMinutes)
            let overflow = min(max(preset.overflowMinutes, 0), maxOverflowMinutes)
            let maxTracks = preset.maxTracks.map { min(max($0, 1), maxTracksLimit) }
            seenIDs.insert(preset.id)
            seenNames.insert(key)
            result.append(
                TimeBudgetPreset(
                    id: preset.id,
                    name: capped,
                    budgetMinutes: budget,
                    overflowMinutes: overflow,
                    source: preset.source,
                    strategy: preset.strategy,
                    useEffectivePlaybackSpeed: preset.useEffectivePlaybackSpeed,
                    maxTracks: maxTracks,
                    createdAt: preset.createdAt,
                    updatedAt: preset.updatedAt
                )
            )
            if result.count >= maxCount {
                break
            }
        }
        return result
    }

    public static func create(
        in presets: [TimeBudgetPreset],
        name: String,
        budgetMinutes: Int,
        overflowMinutes: Int,
        source: TimeBudgetSource,
        strategy: TimeBudgetStrategy,
        useEffectivePlaybackSpeed: Bool,
        maxTracks: Int?,
        now: Date = Date(),
        id: UUID = UUID()
    ) -> Result<(presets: [TimeBudgetPreset], preset: TimeBudgetPreset), TimeBudgetError> {
        let current = normalized(presets)
        if current.count >= maxCount {
            return .failure(.limitReached(maxCount: maxCount))
        }
        if let error = validate(name: name, budgetMinutes: budgetMinutes, overflowMinutes: overflowMinutes, maxTracks: maxTracks) {
            return .failure(error)
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = trimmed.lowercased()
        if current.contains(where: { $0.name.lowercased() == key }) {
            return .failure(.duplicateName)
        }
        let preset = TimeBudgetPreset(
            id: id,
            name: trimmed,
            budgetMinutes: budgetMinutes,
            overflowMinutes: overflowMinutes,
            source: source,
            strategy: strategy,
            useEffectivePlaybackSpeed: useEffectivePlaybackSpeed,
            maxTracks: maxTracks,
            createdAt: now,
            updatedAt: now
        )
        var updated = current
        updated.append(preset)
        return .success((updated, preset))
    }

    public static func update(
        in presets: [TimeBudgetPreset],
        id: UUID,
        name: String,
        budgetMinutes: Int,
        overflowMinutes: Int,
        source: TimeBudgetSource,
        strategy: TimeBudgetStrategy,
        useEffectivePlaybackSpeed: Bool,
        maxTracks: Int?,
        now: Date = Date()
    ) -> Result<(presets: [TimeBudgetPreset], preset: TimeBudgetPreset), TimeBudgetError> {
        var current = normalized(presets)
        guard let index = current.firstIndex(where: { $0.id == id }) else {
            return .failure(.presetNotFound)
        }
        if let error = validate(name: name, budgetMinutes: budgetMinutes, overflowMinutes: overflowMinutes, maxTracks: maxTracks) {
            return .failure(error)
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = trimmed.lowercased()
        if current.contains(where: { $0.id != id && $0.name.lowercased() == key }) {
            return .failure(.duplicateName)
        }
        var item = current[index]
        item.name = trimmed
        item.budgetMinutes = budgetMinutes
        item.overflowMinutes = overflowMinutes
        item.source = source
        item.strategy = strategy
        item.useEffectivePlaybackSpeed = useEffectivePlaybackSpeed
        item.maxTracks = maxTracks
        item.updatedAt = now
        current[index] = item
        return .success((current, item))
    }

    public static func remove(from presets: [TimeBudgetPreset], id: UUID) -> Result<[TimeBudgetPreset], TimeBudgetError> {
        var current = normalized(presets)
        guard let index = current.firstIndex(where: { $0.id == id }) else {
            return .failure(.presetNotFound)
        }
        current.remove(at: index)
        return .success(current)
    }

    public static func ordered(_ presets: [TimeBudgetPreset]) -> [TimeBudgetPreset] {
        presets.sorted { lhs, rhs in
            if lhs.budgetMinutes != rhs.budgetMinutes {
                return lhs.budgetMinutes < rhs.budgetMinutes
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }
}

struct SkippedTimeBudgetPresetEntry: Decodable {
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(SkippedTimeBudgetPresetEntry.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(SkippedTimeBudgetPresetEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}

enum LibrarySnapshotTimeBudgetPresetKeys: String, CodingKey {
    case timeBudgetPresets
}

extension LibrarySnapshot {
    static func decodeTimeBudgetPresets(from decoder: Decoder) -> [TimeBudgetPreset] {
        guard let container = try? decoder.container(keyedBy: LibrarySnapshotTimeBudgetPresetKeys.self),
              var array = try? container.nestedUnkeyedContainer(forKey: .timeBudgetPresets) else { return [] }
        var presets: [TimeBudgetPreset] = []
        while !array.isAtEnd {
            if let item = try? array.decode(TimeBudgetPreset.self) {
                presets.append(item)
            } else if (try? array.decode(SkippedTimeBudgetPresetEntry.self)) == nil {
                break
            }
        }
        return TimeBudgetPresetLog.normalized(presets)
    }
}
