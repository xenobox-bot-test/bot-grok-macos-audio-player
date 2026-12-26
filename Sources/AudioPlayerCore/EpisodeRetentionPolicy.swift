import Foundation

public enum RetentionArchiveAction: String, Codable, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case hideFromLibrary
    case removeFromLibrary

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .hideFromLibrary: return "Hide from Library"
        case .removeFromLibrary: return "Remove from Library"
        }
    }

    public var verbPastTense: String {
        switch self {
        case .hideFromLibrary: return "Hid"
        case .removeFromLibrary: return "Removed"
        }
    }
}

public enum RetentionPlayedAgeLimit: String, Codable, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case never
    case days7
    case days14
    case days30
    case days90

    public var id: String { rawValue }

    public var days: Int? {
        switch self {
        case .never: return nil
        case .days7: return 7
        case .days14: return 14
        case .days30: return 30
        case .days90: return 90
        }
    }

    public var title: String {
        switch self {
        case .never: return "Keep Played Forever"
        case .days7: return "7 Days After Played"
        case .days14: return "14 Days After Played"
        case .days30: return "30 Days After Played"
        case .days90: return "90 Days After Played"
        }
    }
}

public enum RetentionMaxEpisodesLimit: String, Codable, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case unlimited
    case keep1
    case keep3
    case keep5
    case keep10
    case keep20

    public var id: String { rawValue }

    public var maxCount: Int? {
        switch self {
        case .unlimited: return nil
        case .keep1: return 1
        case .keep3: return 3
        case .keep5: return 5
        case .keep10: return 10
        case .keep20: return 20
        }
    }

    public var title: String {
        switch self {
        case .unlimited: return "Keep All Episodes"
        case .keep1: return "Keep Latest 1"
        case .keep3: return "Keep Latest 3"
        case .keep5: return "Keep Latest 5"
        case .keep10: return "Keep Latest 10"
        case .keep20: return "Keep Latest 20"
        }
    }
}

public enum RetentionSection: String, Codable, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case preview
    case showRules
    case protectedEpisodes

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .preview: return "Archive Preview"
        case .showRules: return "Show Rules"
        case .protectedEpisodes: return "Protected"
        }
    }
}

public struct ShowRetentionRule: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var showKey: String
    public var showName: String
    public var maxEpisodes: RetentionMaxEpisodesLimit
    public var playedAgeLimit: RetentionPlayedAgeLimit
    public var exemptFromGlobalPolicy: Bool

    public var id: String { showKey }

    public init(
        showKey: String,
        showName: String,
        maxEpisodes: RetentionMaxEpisodesLimit = .unlimited,
        playedAgeLimit: RetentionPlayedAgeLimit = .never,
        exemptFromGlobalPolicy: Bool = false
    ) {
        self.showKey = showKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedName = showName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.showName = cleanedName.isEmpty ? self.showKey : cleanedName
        self.maxEpisodes = maxEpisodes
        self.playedAgeLimit = playedAgeLimit
        self.exemptFromGlobalPolicy = exemptFromGlobalPolicy
    }

    private enum CodingKeys: String, CodingKey {
        case showKey
        case showName
        case maxEpisodes
        case playedAgeLimit
        case exemptFromGlobalPolicy
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let key = try container.decode(String.self, forKey: .showKey)
        let name = try container.decodeIfPresent(String.self, forKey: .showName) ?? key
        let maxEpisodes = try container.decodeIfPresent(RetentionMaxEpisodesLimit.self, forKey: .maxEpisodes) ?? .unlimited
        let playedAgeLimit = try container.decodeIfPresent(RetentionPlayedAgeLimit.self, forKey: .playedAgeLimit) ?? .never
        let exempt = try container.decodeIfPresent(Bool.self, forKey: .exemptFromGlobalPolicy) ?? false
        self.init(
            showKey: key,
            showName: name,
            maxEpisodes: maxEpisodes,
            playedAgeLimit: playedAgeLimit,
            exemptFromGlobalPolicy: exempt
        )
    }
}

public struct EpisodeRetentionPreferences: Codable, Equatable, Sendable {
    public var defaultMaxEpisodes: RetentionMaxEpisodesLimit
    public var defaultPlayedAgeLimit: RetentionPlayedAgeLimit
    public var archiveAction: RetentionArchiveAction
    public var protectPinned: Bool
    public var protectBookmarked: Bool
    public var protectHighRated: Bool
    public var protectInProgress: Bool
    public var showRules: [ShowRetentionRule]

    public static let standard = EpisodeRetentionPreferences()

    public init(
        defaultMaxEpisodes: RetentionMaxEpisodesLimit = .unlimited,
        defaultPlayedAgeLimit: RetentionPlayedAgeLimit = .days30,
        archiveAction: RetentionArchiveAction = .hideFromLibrary,
        protectPinned: Bool = true,
        protectBookmarked: Bool = true,
        protectHighRated: Bool = true,
        protectInProgress: Bool = true,
        showRules: [ShowRetentionRule] = []
    ) {
        self.defaultMaxEpisodes = defaultMaxEpisodes
        self.defaultPlayedAgeLimit = defaultPlayedAgeLimit
        self.archiveAction = archiveAction
        self.protectPinned = protectPinned
        self.protectBookmarked = protectBookmarked
        self.protectHighRated = protectHighRated
        self.protectInProgress = protectInProgress
        self.showRules = EpisodeRetentionEvaluator.normalizedRules(showRules)
    }

    private enum CodingKeys: String, CodingKey {
        case defaultMaxEpisodes
        case defaultPlayedAgeLimit
        case archiveAction
        case protectPinned
        case protectBookmarked
        case protectHighRated
        case protectInProgress
        case showRules
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaultMaxEpisodes = try container.decodeIfPresent(RetentionMaxEpisodesLimit.self, forKey: .defaultMaxEpisodes) ?? .unlimited
        let defaultPlayedAgeLimit = try container.decodeIfPresent(RetentionPlayedAgeLimit.self, forKey: .defaultPlayedAgeLimit) ?? .days30
        let archiveAction = try container.decodeIfPresent(RetentionArchiveAction.self, forKey: .archiveAction) ?? .hideFromLibrary
        let protectPinned = try container.decodeIfPresent(Bool.self, forKey: .protectPinned) ?? true
        let protectBookmarked = try container.decodeIfPresent(Bool.self, forKey: .protectBookmarked) ?? true
        let protectHighRated = try container.decodeIfPresent(Bool.self, forKey: .protectHighRated) ?? true
        let protectInProgress = try container.decodeIfPresent(Bool.self, forKey: .protectInProgress) ?? true
        let showRules = try container.decodeIfPresent([ShowRetentionRule].self, forKey: .showRules) ?? []
        self.init(
            defaultMaxEpisodes: defaultMaxEpisodes,
            defaultPlayedAgeLimit: defaultPlayedAgeLimit,
            archiveAction: archiveAction,
            protectPinned: protectPinned,
            protectBookmarked: protectBookmarked,
            protectHighRated: protectHighRated,
            protectInProgress: protectInProgress,
            showRules: showRules
        )
    }
}

public struct EpisodeRetentionTrackInput: Equatable, Sendable {
    public let trackID: UUID
    public let title: String
    public let showKey: String
    public let showName: String
    public let duration: TimeInterval
    public let status: ListeningStatus
    public let lastPlayedAt: Date?
    public let libraryOrderIndex: Int
    public let isPinned: Bool
    public let bookmarkCount: Int
    public let ratingStars: Int?
    public let isHidden: Bool
    public let isCurrentlyPlaying: Bool

    public init(
        trackID: UUID,
        title: String,
        showKey: String,
        showName: String,
        duration: TimeInterval,
        status: ListeningStatus,
        lastPlayedAt: Date? = nil,
        libraryOrderIndex: Int = 0,
        isPinned: Bool = false,
        bookmarkCount: Int = 0,
        ratingStars: Int? = nil,
        isHidden: Bool = false,
        isCurrentlyPlaying: Bool = false
    ) {
        self.trackID = trackID
        self.title = title
        self.showKey = showKey
        self.showName = showName
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.status = status
        self.lastPlayedAt = lastPlayedAt
        self.libraryOrderIndex = libraryOrderIndex
        self.isPinned = isPinned
        self.bookmarkCount = max(0, bookmarkCount)
        self.ratingStars = ratingStars
        self.isHidden = isHidden
        self.isCurrentlyPlaying = isCurrentlyPlaying
    }
}

public enum RetentionMatchReason: String, Codable, Equatable, Hashable, Sendable {
    case playedPastAgeLimit
    case exceedsMaxEpisodes
    case both

    public var shortTitle: String {
        switch self {
        case .playedPastAgeLimit: return "Old Played"
        case .exceedsMaxEpisodes: return "Over Episode Limit"
        case .both: return "Old & Over Limit"
        }
    }
}

public enum RetentionProtectionReason: String, Codable, Equatable, Hashable, Sendable {
    case currentlyPlaying
    case pinned
    case bookmarked
    case highRated
    case inProgress
    case showExempt

    public var title: String {
        switch self {
        case .currentlyPlaying: return "Playing Now"
        case .pinned: return "Pinned"
        case .bookmarked: return "Bookmarked"
        case .highRated: return "4+ Stars"
        case .inProgress: return "In Progress"
        case .showExempt: return "Show Exempt"
        }
    }
}

public struct RetentionCandidate: Identifiable, Equatable, Sendable {
    public let trackID: UUID
    public let title: String
    public let showKey: String
    public let showName: String
    public let duration: TimeInterval
    public let status: ListeningStatus
    public let reason: RetentionMatchReason
    public let reasonText: String
    public let daysSincePlayed: Int?

    public var id: UUID { trackID }

    public init(
        trackID: UUID,
        title: String,
        showKey: String,
        showName: String,
        duration: TimeInterval,
        status: ListeningStatus,
        reason: RetentionMatchReason,
        reasonText: String,
        daysSincePlayed: Int? = nil
    ) {
        self.trackID = trackID
        self.title = title
        self.showKey = showKey
        self.showName = showName
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.status = status
        self.reason = reason
        self.reasonText = reasonText
        self.daysSincePlayed = daysSincePlayed
    }
}

public struct RetentionProtectedEntry: Identifiable, Equatable, Sendable {
    public let trackID: UUID
    public let title: String
    public let showKey: String
    public let showName: String
    public let reasons: [RetentionProtectionReason]
    public let wouldHaveMatchedReason: RetentionMatchReason

    public var id: UUID { trackID }

    public var reasonSummary: String {
        reasons.map(\.title).joined(separator: ", ")
    }

    public init(
        trackID: UUID,
        title: String,
        showKey: String,
        showName: String,
        reasons: [RetentionProtectionReason],
        wouldHaveMatchedReason: RetentionMatchReason
    ) {
        self.trackID = trackID
        self.title = title
        self.showKey = showKey
        self.showName = showName
        self.reasons = reasons
        self.wouldHaveMatchedReason = wouldHaveMatchedReason
    }
}

public struct RetentionShowSummary: Identifiable, Equatable, Sendable {
    public let showKey: String
    public let showName: String
    public let totalEpisodes: Int
    public let candidateCount: Int
    public let protectedCount: Int
    public let candidateDuration: TimeInterval
    public let effectiveMaxEpisodes: RetentionMaxEpisodesLimit
    public let effectivePlayedAgeLimit: RetentionPlayedAgeLimit
    public let isExempt: Bool
    public let hasCustomRule: Bool

    public var id: String { showKey }

    public init(
        showKey: String,
        showName: String,
        totalEpisodes: Int,
        candidateCount: Int,
        protectedCount: Int,
        candidateDuration: TimeInterval,
        effectiveMaxEpisodes: RetentionMaxEpisodesLimit,
        effectivePlayedAgeLimit: RetentionPlayedAgeLimit,
        isExempt: Bool,
        hasCustomRule: Bool
    ) {
        self.showKey = showKey
        self.showName = showName
        self.totalEpisodes = max(0, totalEpisodes)
        self.candidateCount = max(0, candidateCount)
        self.protectedCount = max(0, protectedCount)
        self.candidateDuration = candidateDuration.isFinite ? max(0, candidateDuration) : 0
        self.effectiveMaxEpisodes = effectiveMaxEpisodes
        self.effectivePlayedAgeLimit = effectivePlayedAgeLimit
        self.isExempt = isExempt
        self.hasCustomRule = hasCustomRule
    }
}

public struct EpisodeRetentionReport: Equatable, Sendable {
    public let evaluatedAt: Date
    public let totalEpisodes: Int
    public let candidates: [RetentionCandidate]
    public let protectedEntries: [RetentionProtectedEntry]
    public let shows: [RetentionShowSummary]

    public static let empty = EpisodeRetentionReport(
        evaluatedAt: Date(timeIntervalSince1970: 0),
        totalEpisodes: 0,
        candidates: [],
        protectedEntries: [],
        shows: []
    )

    public init(
        evaluatedAt: Date,
        totalEpisodes: Int,
        candidates: [RetentionCandidate],
        protectedEntries: [RetentionProtectedEntry],
        shows: [RetentionShowSummary]
    ) {
        self.evaluatedAt = evaluatedAt
        self.totalEpisodes = max(0, totalEpisodes)
        self.candidates = candidates
        self.protectedEntries = protectedEntries
        self.shows = shows
    }

    public var candidateTrackIDs: [UUID] {
        candidates.map(\.trackID)
    }

    public var totalCandidateDuration: TimeInterval {
        candidates.reduce(0) { $0 + $1.duration }
    }
}

public enum EpisodeRetentionEvaluator {
    public static let highRatingThreshold = 4

    public static func normalizedRules(_ rules: [ShowRetentionRule]) -> [ShowRetentionRule] {
        var byKey: [String: ShowRetentionRule] = [:]
        var order: [String] = []
        for rule in rules {
            let key = rule.showKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { continue }
            if byKey[key] == nil {
                order.append(key)
            }
            byKey[key] = ShowRetentionRule(
                showKey: key,
                showName: rule.showName,
                maxEpisodes: rule.maxEpisodes,
                playedAgeLimit: rule.playedAgeLimit,
                exemptFromGlobalPolicy: rule.exemptFromGlobalPolicy
            )
        }
        return order.compactMap { byKey[$0] }
    }

    public static func upsertRule(_ rule: ShowRetentionRule, in preferences: EpisodeRetentionPreferences) -> EpisodeRetentionPreferences {
        var updated = preferences
        var rules = preferences.showRules.filter { $0.showKey != rule.showKey }
        rules.append(rule)
        updated.showRules = normalizedRules(rules)
        return updated
    }

    public static func removeRule(showKey: String, in preferences: EpisodeRetentionPreferences) -> EpisodeRetentionPreferences {
        var updated = preferences
        updated.showRules = preferences.showRules.filter { $0.showKey != showKey }
        return updated
    }

    public static func evaluate(
        inputs: [EpisodeRetentionTrackInput],
        preferences: EpisodeRetentionPreferences,
        now: Date = Date()
    ) -> EpisodeRetentionReport {
        let activeInputs: [EpisodeRetentionTrackInput]
        if preferences.archiveAction == .hideFromLibrary {
            activeInputs = inputs.filter { !$0.isHidden }
        } else {
            activeInputs = inputs
        }

        let ruleByShow = Dictionary(uniqueKeysWithValues: preferences.showRules.map { ($0.showKey, $0) })
        var grouped: [String: [EpisodeRetentionTrackInput]] = [:]
        var showNames: [String: String] = [:]
        var showOrder: [String] = []

        for item in activeInputs {
            if grouped[item.showKey] == nil {
                showOrder.append(item.showKey)
                showNames[item.showKey] = item.showName
            }
            grouped[item.showKey, default: []].append(item)
        }

        var allCandidates: [RetentionCandidate] = []
        var allProtected: [RetentionProtectedEntry] = []
        var showSummaries: [RetentionShowSummary] = []

        for showKey in showOrder {
            let showItems = (grouped[showKey] ?? []).sorted { lhs, rhs in
                if lhs.libraryOrderIndex != rhs.libraryOrderIndex {
                    return lhs.libraryOrderIndex > rhs.libraryOrderIndex
                }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
            let showName = showNames[showKey] ?? showKey
            let customRule = ruleByShow[showKey]
            let isExempt = customRule?.exemptFromGlobalPolicy ?? false
            let effectiveMax = isExempt ? .unlimited : (customRule?.maxEpisodes ?? preferences.defaultMaxEpisodes)
            let effectiveAge = isExempt ? .never : (customRule?.playedAgeLimit ?? preferences.defaultPlayedAgeLimit)

            let referenceMax = isExempt ? preferences.defaultMaxEpisodes : effectiveMax
            let referenceAge = isExempt ? preferences.defaultPlayedAgeLimit : effectiveAge

            var showCandidateCount = 0
            var showProtectedCount = 0
            var showCandidateDuration: TimeInterval = 0

            for (positionFromNewest, item) in showItems.enumerated() {
                let exceedsCount: Bool
                if let maxCount = referenceMax.maxCount {
                    exceedsCount = positionFromNewest >= maxCount
                } else {
                    exceedsCount = false
                }

                let daysSincePlayed: Int?
                if item.status == .played, let playedDate = item.lastPlayedAt {
                    let delta = max(0, now.timeIntervalSince(playedDate))
                    daysSincePlayed = Int(floor(delta / 86_400))
                } else {
                    daysSincePlayed = nil
                }

                let pastAgeLimit: Bool
                if item.status == .played, let ageDays = referenceAge.days, let elapsed = daysSincePlayed {
                    pastAgeLimit = elapsed >= ageDays
                } else {
                    pastAgeLimit = false
                }

                guard exceedsCount || pastAgeLimit else { continue }

                let matchReason: RetentionMatchReason
                if exceedsCount && pastAgeLimit {
                    matchReason = .both
                } else if exceedsCount {
                    matchReason = .exceedsMaxEpisodes
                } else {
                    matchReason = .playedPastAgeLimit
                }

                var protectionReasons: [RetentionProtectionReason] = []
                if isExempt {
                    protectionReasons.append(.showExempt)
                }
                if item.isCurrentlyPlaying {
                    protectionReasons.append(.currentlyPlaying)
                }
                if preferences.protectPinned && item.isPinned {
                    protectionReasons.append(.pinned)
                }
                if preferences.protectBookmarked && item.bookmarkCount > 0 {
                    protectionReasons.append(.bookmarked)
                }
                if preferences.protectHighRated, let stars = item.ratingStars, stars >= highRatingThreshold {
                    protectionReasons.append(.highRated)
                }
                if preferences.protectInProgress && item.status == .inProgress {
                    protectionReasons.append(.inProgress)
                }

                if !protectionReasons.isEmpty {
                    showProtectedCount += 1
                    allProtected.append(
                        RetentionProtectedEntry(
                            trackID: item.trackID,
                            title: item.title,
                            showKey: showKey,
                            showName: showName,
                            reasons: protectionReasons,
                            wouldHaveMatchedReason: matchReason
                        )
                    )
                    continue
                }

                let reasonText = formatReasonText(
                    reason: matchReason,
                    maxCount: referenceMax.maxCount,
                    daysSincePlayed: daysSincePlayed,
                    ageLimitDays: referenceAge.days
                )
                showCandidateCount += 1
                showCandidateDuration += item.duration
                allCandidates.append(
                    RetentionCandidate(
                        trackID: item.trackID,
                        title: item.title,
                        showKey: showKey,
                        showName: showName,
                        duration: item.duration,
                        status: item.status,
                        reason: matchReason,
                        reasonText: reasonText,
                        daysSincePlayed: daysSincePlayed
                    )
                )
            }

            showSummaries.append(
                RetentionShowSummary(
                    showKey: showKey,
                    showName: showName,
                    totalEpisodes: showItems.count,
                    candidateCount: showCandidateCount,
                    protectedCount: showProtectedCount,
                    candidateDuration: showCandidateDuration,
                    effectiveMaxEpisodes: effectiveMax,
                    effectivePlayedAgeLimit: effectiveAge,
                    isExempt: isExempt,
                    hasCustomRule: customRule != nil
                )
            )
        }

        showSummaries.sort { lhs, rhs in
            if lhs.candidateCount != rhs.candidateCount {
                return lhs.candidateCount > rhs.candidateCount
            }
            if lhs.totalEpisodes != rhs.totalEpisodes {
                return lhs.totalEpisodes > rhs.totalEpisodes
            }
            return lhs.showName.localizedCaseInsensitiveCompare(rhs.showName) == .orderedAscending
        }

        return EpisodeRetentionReport(
            evaluatedAt: now,
            totalEpisodes: activeInputs.count,
            candidates: allCandidates,
            protectedEntries: allProtected,
            shows: showSummaries
        )
    }

    public static func filteredCandidates(
        in report: EpisodeRetentionReport,
        searchText: String,
        showKey: String? = nil
    ) -> [RetentionCandidate] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return report.candidates.filter { candidate in
            if let showKey, !showKey.isEmpty, candidate.showKey != showKey {
                return false
            }
            guard !query.isEmpty else { return true }
            return candidate.title.lowercased().contains(query)
                || candidate.showName.lowercased().contains(query)
                || candidate.reasonText.lowercased().contains(query)
        }
    }

    public static func filteredShows(
        in report: EpisodeRetentionReport,
        searchText: String
    ) -> [RetentionShowSummary] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return report.shows }
        return report.shows.filter { $0.showName.lowercased().contains(query) }
    }

    public static func filteredProtected(
        in report: EpisodeRetentionReport,
        searchText: String
    ) -> [RetentionProtectedEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return report.protectedEntries }
        return report.protectedEntries.filter {
            $0.title.lowercased().contains(query)
                || $0.showName.lowercased().contains(query)
                || $0.reasonSummary.lowercased().contains(query)
        }
    }

    public static func summaryText(
        report: EpisodeRetentionReport,
        preferences: EpisodeRetentionPreferences
    ) -> String {
        let candidateWord = report.candidates.count == 1 ? "episode" : "episodes"
        let protectedCount = report.protectedEntries.count
        let actionLabel = preferences.archiveAction == .hideFromLibrary ? "hide" : "remove"
        if report.candidates.isEmpty {
            return "No episodes match retention rules (\(protectedCount) protected)"
        }
        return "\(report.candidates.count) \(candidateWord) ready to \(actionLabel) (\(LibraryShowGrouping.durationText(report.totalCandidateDuration)), \(protectedCount) protected)"
    }

    public static func exportMarkdown(
        report: EpisodeRetentionReport,
        preferences: EpisodeRetentionPreferences
    ) -> String {
        var lines: [String] = [
            "# Episode Retention Audit",
            "",
            "- Default episode cap: \(preferences.defaultMaxEpisodes.title)",
            "- Played age limit: \(preferences.defaultPlayedAgeLimit.title)",
            "- Archive action: \(preferences.archiveAction.title)",
            "- Evaluated episodes: \(report.totalEpisodes)",
            "- Ready to archive: \(report.candidates.count) (\(LibraryShowGrouping.durationText(report.totalCandidateDuration)))",
            "- Protected: \(report.protectedEntries.count)",
            ""
        ]
        if !report.candidates.isEmpty {
            lines.append("## Archive Candidates")
            for candidate in report.candidates {
                lines.append("- [\(candidate.showName)] \(candidate.title) — \(candidate.reasonText)")
            }
            lines.append("")
        }
        if !report.shows.isEmpty {
            lines.append("## Shows")
            for show in report.shows {
                let policy = show.isExempt
                    ? "Exempt"
                    : "\(show.effectiveMaxEpisodes.title), \(show.effectivePlayedAgeLimit.title)"
                lines.append("- \(show.showName): \(show.candidateCount)/\(show.totalEpisodes) to archive (\(policy))")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func formatReasonText(
        reason: RetentionMatchReason,
        maxCount: Int?,
        daysSincePlayed: Int?,
        ageLimitDays: Int?
    ) -> String {
        switch reason {
        case .exceedsMaxEpisodes:
            if let maxCount {
                return "Exceeds latest \(maxCount) episode\(maxCount == 1 ? "" : "s")"
            }
            return "Exceeds episode cap"
        case .playedPastAgeLimit:
            if let daysSincePlayed, let ageLimitDays {
                return "Played \(daysSincePlayed)d ago (limit \(ageLimitDays)d)"
            }
            return "Played past age limit"
        case .both:
            let capText = maxCount.map { "latest \($0)" } ?? "cap"
            let ageText = daysSincePlayed.map { "played \($0)d ago" } ?? "old"
            return "Exceeds \(capText) and \(ageText)"
        }
    }
}
