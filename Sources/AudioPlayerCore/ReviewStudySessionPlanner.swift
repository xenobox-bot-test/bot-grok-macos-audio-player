import Foundation

public enum ReviewStudyStrategy: String, Codable, CaseIterable, Identifiable, Sendable {
    case dueFirst = "Due Recall First"
    case highestImpact = "Highest Impact First"
    case shortestFirst = "Shortest Clips First"
    case needsAnnotations = "Missing Notes or Cues First"
    case balancedEpisodes = "Balanced Across Episodes"

    public var id: String { rawValue }
}

public enum ReviewStudySourceScope: String, Codable, CaseIterable, Identifiable, Sendable {
    case allLibrary = "All Review Library Clips"
    case currentFilter = "Current Library Results"
    case dueOnly = "Due Clips Only"
    case unannotatedOnly = "Missing Notes or Cues Only"

    public var id: String { rawValue }
}

public struct ReviewStudySessionPreferences: Codable, Equatable, Sendable {
    public var budgetMinutes: Int
    public var strategy: ReviewStudyStrategy
    public var sourceScope: ReviewStudySourceScope
    public var playbackSpeed: Double?
    public var repetitions: Int
    public var maxClipsPerEpisode: Int
    public var skipCompleted: Bool

    public init(
        budgetMinutes: Int = 15,
        strategy: ReviewStudyStrategy = .dueFirst,
        sourceScope: ReviewStudySourceScope = .allLibrary,
        playbackSpeed: Double? = nil,
        repetitions: Int = 1,
        maxClipsPerEpisode: Int = 0,
        skipCompleted: Bool = false
    ) {
        self.budgetMinutes = budgetMinutes
        self.strategy = strategy
        self.sourceScope = sourceScope
        self.playbackSpeed = playbackSpeed
        self.repetitions = repetitions
        self.maxClipsPerEpisode = maxClipsPerEpisode
        self.skipCompleted = skipCompleted
    }

    public func validate() throws {
        guard (1...240).contains(budgetMinutes) else {
            throw ReviewReplayError.invalid("Choose a study session budget from 1 to 240 minutes")
        }
        if let playbackSpeed, !ReviewReplayOptions.validSpeed(playbackSpeed) {
            throw ReviewReplayError.invalid("Choose a playback speed from 0.5x to 2x")
        }
        guard (1...5).contains(repetitions) else {
            throw ReviewReplayError.invalid("Choose 1 to 5 repetitions per clip")
        }
        guard (0...50).contains(maxClipsPerEpisode) else {
            throw ReviewReplayError.invalid("Choose an episode cap from 0 to 50 clips")
        }
    }
}

public struct ReviewStudySessionPlan: Equatable, Sendable {
    public let selected: [ReviewNotesLibraryEntry]
    public let excludedByBudget: Int
    public let excludedByEpisodeCap: Int
    public let excludedCompleted: Int
    public let rawDuration: TimeInterval
    public let listeningDuration: TimeInterval
    public let effectiveSpeed: Double
    public let uniqueEpisodeCount: Int
    public let dueCount: Int
    public let missingAnnotationCount: Int
    public let budgetSeconds: TimeInterval

    public var utilizationRatio: Double {
        guard budgetSeconds > 0 else { return 0 }
        return min(1, max(0, listeningDuration / budgetSeconds))
    }
}

public extension ReviewReplayState {
    func planStudySession(
        preferences: ReviewStudySessionPreferences,
        filteredEntries: [ReviewNotesLibraryEntry]? = nil,
        defaultSpeed: Double = 1,
        at date: Date = Date()
    ) throws -> ReviewStudySessionPlan {
        try preferences.validate()
        let speed: Double
        if let chosen = preferences.playbackSpeed {
            speed = chosen
        } else if ReviewReplayOptions.validSpeed(defaultSpeed) {
            speed = defaultSpeed
        } else {
            speed = 1
        }

        let baseEntries: [ReviewNotesLibraryEntry]
        switch preferences.sourceScope {
        case .allLibrary:
            baseEntries = notesLibraryEntries()
        case .currentFilter:
            baseEntries = filteredEntries ?? notesLibraryEntries()
        case .dueOnly:
            baseEntries = notesLibraryEntries().filter { Self.isEntryDue($0, at: date) }
        case .unannotatedOnly:
            baseEntries = notesLibraryEntries().filter { Self.isEntryMissingAnnotations($0) }
        }

        var eligible: [ReviewNotesLibraryEntry] = []
        var seenKeys = Set<ReviewRecallKey>()
        for entry in baseEntries {
            if preferences.skipCompleted && entry.clip.status == .completed { continue }
            if seenKeys.insert(entry.key).inserted {
                eligible.append(entry)
            }
        }
        var excludedCompleted = 0
        if preferences.skipCompleted {
            let completedKeys = Set(baseEntries.filter { $0.clip.status == .completed }.map(\.key))
            excludedCompleted = completedKeys.subtracting(seenKeys).count
        }

        let ordered = Self.orderStudyCandidates(eligible, strategy: preferences.strategy, at: date)
        let budgetSeconds = TimeInterval(preferences.budgetMinutes * 60)

        var selected: [ReviewNotesLibraryEntry] = []
        var episodeCounts: [UUID: Int] = [:]
        var rawDuration: TimeInterval = 0
        var listeningDuration: TimeInterval = 0
        var excludedByBudget = 0
        var excludedByEpisodeCap = 0

        for entry in ordered {
            if selected.count >= 500 {
                excludedByBudget += 1
                continue
            }
            if preferences.maxClipsPerEpisode > 0,
               episodeCounts[entry.clip.source.trackID, default: 0] >= preferences.maxClipsPerEpisode {
                excludedByEpisodeCap += 1
                continue
            }
            let clipListening = (entry.clip.duration * Double(preferences.repetitions)) / speed
            if listeningDuration + clipListening <= budgetSeconds + 0.0001 {
                selected.append(entry)
                episodeCounts[entry.clip.source.trackID, default: 0] += 1
                rawDuration += entry.clip.duration
                listeningDuration += clipListening
            } else {
                excludedByBudget += 1
            }
        }

        let uniqueEpisodes = Set(selected.map { $0.clip.source.trackID }).count
        let dueCount = selected.filter { Self.isEntryDue($0, at: date) }.count
        let missingCount = selected.filter { Self.isEntryMissingAnnotations($0) }.count

        return ReviewStudySessionPlan(
            selected: selected,
            excludedByBudget: excludedByBudget,
            excludedByEpisodeCap: excludedByEpisodeCap,
            excludedCompleted: excludedCompleted,
            rawDuration: rawDuration,
            listeningDuration: listeningDuration,
            effectiveSpeed: speed,
            uniqueEpisodeCount: uniqueEpisodes,
            dueCount: dueCount,
            missingAnnotationCount: missingCount,
            budgetSeconds: budgetSeconds
        )
    }

    @discardableResult
    mutating func createStudySessionPlaylist(
        title: String?,
        plan: ReviewStudySessionPlan,
        preferences: ReviewStudySessionPreferences,
        at date: Date = Date()
    ) throws -> UUID {
        try preferences.validate()
        guard !plan.selected.isEmpty else {
            throw ReviewReplayError.invalid("No clips fit inside this study session budget")
        }
        guard playlists.count < 100 else {
            throw ReviewReplayError.invalid("You can save up to 100 different review playlists")
        }

        let cleaned = PodcastGlossaryText.clean(title ?? "")
        let resolvedTitle = cleaned.isEmpty
            ? "Study Session (\(preferences.budgetMinutes)m - \(preferences.strategy.rawValue))"
            : String(cleaned.prefix(200))

        let live = Dictionary(uniqueKeysWithValues: notesLibraryEntries().map { ($0.location, $0) })
        let speed = preferences.playbackSpeed ?? plan.effectiveSpeed
        var listeningDuration: TimeInterval = 0
        var clips: [ReviewReplayClip] = []
        for entry in plan.selected {
            guard let current = live[entry.location],
                  current.clip.source == entry.clip.source,
                  current.clip.start == entry.clip.start,
                  current.clip.end == entry.clip.end,
                  !(preferences.skipCompleted && current.clip.status == .completed) else {
                throw ReviewReplayError.invalid("The clips in this study session have changed. Create a new plan before saving the playlist.")
            }
            var copy = ReviewReplayClip(
                id: UUID(),
                title: current.clip.title,
                source: current.clip.source,
                notes: current.clip.notes,
                origin: current.clip.origin,
                impact: current.clip.impact,
                start: current.clip.start,
                end: current.clip.end
            )
            copy.tags = current.clip.tags
            copy.speed = nil
            clips.append(copy)
            listeningDuration += (copy.duration * Double(preferences.repetitions)) / speed
        }
        guard listeningDuration <= Double(preferences.budgetMinutes * 60) + 0.0001 else {
            throw ReviewReplayError.invalid("This study session no longer fits within the selected time budget")
        }

        var playlist = ReviewReplayPlaylist(title: resolvedTitle, clips: clips, createdAt: date)
        playlist.speed = preferences.playbackSpeed
        playlist.repetitions = preferences.repetitions

        var next = self
        next.playlists.insert(playlist, at: 0)
        next.selectedID = playlist.id
        next.studySessionPreferences = preferences
        try next.validate()
        self = next
        return playlist.id
    }

    private static func isEntryDue(_ entry: ReviewNotesLibraryEntry, at date: Date) -> Bool {
        guard let schedule = entry.schedule, !schedule.suspended, let dueAt = schedule.dueAt else {
            return false
        }
        return dueAt <= date
    }

    private static func isEntryMissingAnnotations(_ entry: ReviewNotesLibraryEntry) -> Bool {
        let missingNotes = entry.clip.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let missingCue = entry.cue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return missingNotes || missingCue
    }

    private static func orderStudyCandidates(
        _ entries: [ReviewNotesLibraryEntry],
        strategy: ReviewStudyStrategy,
        at date: Date
    ) -> [ReviewNotesLibraryEntry] {
        switch strategy {
        case .dueFirst:
            return entries.sorted { lhs, rhs in
                let leftDue = isEntryDue(lhs, at: date)
                let rightDue = isEntryDue(rhs, at: date)
                if leftDue != rightDue { return leftDue }
                let leftDueDate = lhs.schedule?.dueAt ?? .distantFuture
                let rightDueDate = rhs.schedule?.dueAt ?? .distantFuture
                if leftDueDate != rightDueDate { return leftDueDate < rightDueDate }
                if (lhs.clip.impact ?? 0) != (rhs.clip.impact ?? 0) {
                    return (lhs.clip.impact ?? 0) > (rhs.clip.impact ?? 0)
                }
                return lhs.clip.duration < rhs.clip.duration
            }
        case .highestImpact:
            return entries.sorted { lhs, rhs in
                if (lhs.clip.impact ?? 0) != (rhs.clip.impact ?? 0) {
                    return (lhs.clip.impact ?? 0) > (rhs.clip.impact ?? 0)
                }
                let leftDue = isEntryDue(lhs, at: date)
                let rightDue = isEntryDue(rhs, at: date)
                if leftDue != rightDue { return leftDue }
                return lhs.clip.duration < rhs.clip.duration
            }
        case .shortestFirst:
            return entries.sorted { lhs, rhs in
                if lhs.clip.duration != rhs.clip.duration {
                    return lhs.clip.duration < rhs.clip.duration
                }
                return (lhs.clip.impact ?? 0) > (rhs.clip.impact ?? 0)
            }
        case .needsAnnotations:
            return entries.sorted { lhs, rhs in
                let leftMissing = missingScore(lhs)
                let rightMissing = missingScore(rhs)
                if leftMissing != rightMissing { return leftMissing > rightMissing }
                return lhs.clip.duration < rhs.clip.duration
            }
        case .balancedEpisodes:
            let grouped = Dictionary(grouping: entries, by: { $0.clip.source.trackID })
            var buckets = grouped.values.map { group in
                group.sorted { lhs, rhs in
                    if (lhs.clip.impact ?? 0) != (rhs.clip.impact ?? 0) {
                        return (lhs.clip.impact ?? 0) > (rhs.clip.impact ?? 0)
                    }
                    if lhs.clip.start != rhs.clip.start { return lhs.clip.start < rhs.clip.start }
                    return lhs.location.clipID.uuidString < rhs.location.clipID.uuidString
                }
            }.sorted { lhs, rhs in
                let leftTitle = lhs[0].clip.source.episodeTitle
                let rightTitle = rhs[0].clip.source.episodeTitle
                let order = leftTitle.localizedCaseInsensitiveCompare(rightTitle)
                if order != .orderedSame { return order == .orderedAscending }
                return lhs[0].clip.source.trackID.uuidString < rhs[0].clip.source.trackID.uuidString
            }
            var roundRobin: [ReviewNotesLibraryEntry] = []
            var depth = 0
            while true {
                var addedAny = false
                for index in buckets.indices {
                    if depth < buckets[index].count {
                        roundRobin.append(buckets[index][depth])
                        addedAny = true
                    }
                }
                if !addedAny { break }
                depth += 1
            }
            return roundRobin
        }
    }

    private static func missingScore(_ entry: ReviewNotesLibraryEntry) -> Int {
        var score = 0
        if entry.clip.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { score += 2 }
        if entry.cue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { score += 1 }
        return score
    }
}
