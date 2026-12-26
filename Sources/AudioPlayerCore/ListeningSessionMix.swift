import Foundation

public enum SessionMixPace: String, Codable, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case quickWins
    case balanced
    case deepDives

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .quickWins: return "Quick Wins"
        case .balanced: return "Balanced"
        case .deepDives: return "Deep Dives"
        }
    }
}

public struct SessionMixTemplate: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var targetMinutes: Int
    public var maxEpisodesPerShow: Int
    public var pace: SessionMixPace
    public var inProgressFirst: Bool
    public var boostPriorityShows: Bool
    public var usePlaybackSpeed: Bool
    public var allowOverageMinutes: Int

    public static let morningCommuteID = UUID(uuidString: "11111111-2222-3333-4444-555555555501")!
    public static let quickErrandID = UUID(uuidString: "11111111-2222-3333-4444-555555555502")!
    public static let deepFocusID = UUID(uuidString: "11111111-2222-3333-4444-555555555503")!

    public static let builtInDefaults: [SessionMixTemplate] = [
        SessionMixTemplate(
            id: morningCommuteID,
            name: "Morning Commute",
            targetMinutes: 35,
            maxEpisodesPerShow: 1,
            pace: .balanced,
            inProgressFirst: true,
            boostPriorityShows: true,
            usePlaybackSpeed: true,
            allowOverageMinutes: 5
        ),
        SessionMixTemplate(
            id: quickErrandID,
            name: "Quick Errand",
            targetMinutes: 15,
            maxEpisodesPerShow: 1,
            pace: .quickWins,
            inProgressFirst: true,
            boostPriorityShows: false,
            usePlaybackSpeed: true,
            allowOverageMinutes: 3
        ),
        SessionMixTemplate(
            id: deepFocusID,
            name: "Deep Focus",
            targetMinutes: 90,
            maxEpisodesPerShow: 2,
            pace: .deepDives,
            inProgressFirst: false,
            boostPriorityShows: true,
            usePlaybackSpeed: true,
            allowOverageMinutes: 10
        )
    ]

    public init(
        id: UUID = UUID(),
        name: String,
        targetMinutes: Int = 35,
        maxEpisodesPerShow: Int = 1,
        pace: SessionMixPace = .balanced,
        inProgressFirst: Bool = true,
        boostPriorityShows: Bool = true,
        usePlaybackSpeed: Bool = true,
        allowOverageMinutes: Int = 5
    ) {
        self.id = id
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = trimmed.isEmpty ? "Listening Session" : trimmed
        self.targetMinutes = ListeningSessionMixGenerator.clampedTargetMinutes(targetMinutes)
        self.maxEpisodesPerShow = ListeningSessionMixGenerator.clampedMaxPerShow(maxEpisodesPerShow)
        self.pace = pace
        self.inProgressFirst = inProgressFirst
        self.boostPriorityShows = boostPriorityShows
        self.usePlaybackSpeed = usePlaybackSpeed
        self.allowOverageMinutes = ListeningSessionMixGenerator.clampedOverageMinutes(allowOverageMinutes)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case targetMinutes
        case maxEpisodesPerShow
        case pace
        case inProgressFirst
        case boostPriorityShows
        case usePlaybackSpeed
        case allowOverageMinutes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        let name = try container.decodeIfPresent(String.self, forKey: .name) ?? "Listening Session"
        let targetMinutes = try container.decodeIfPresent(Int.self, forKey: .targetMinutes) ?? 35
        let maxEpisodesPerShow = try container.decodeIfPresent(Int.self, forKey: .maxEpisodesPerShow) ?? 1
        let pace = try container.decodeIfPresent(SessionMixPace.self, forKey: .pace) ?? .balanced
        let inProgressFirst = try container.decodeIfPresent(Bool.self, forKey: .inProgressFirst) ?? true
        let boostPriorityShows = try container.decodeIfPresent(Bool.self, forKey: .boostPriorityShows) ?? true
        let usePlaybackSpeed = try container.decodeIfPresent(Bool.self, forKey: .usePlaybackSpeed) ?? true
        let allowOverageMinutes = try container.decodeIfPresent(Int.self, forKey: .allowOverageMinutes) ?? 5
        self.init(
            id: id,
            name: name,
            targetMinutes: targetMinutes,
            maxEpisodesPerShow: maxEpisodesPerShow,
            pace: pace,
            inProgressFirst: inProgressFirst,
            boostPriorityShows: boostPriorityShows,
            usePlaybackSpeed: usePlaybackSpeed,
            allowOverageMinutes: allowOverageMinutes
        )
    }
}

public struct SessionMixPreferences: Codable, Equatable, Sendable {
    public var templates: [SessionMixTemplate]
    public var selectedTemplateID: UUID?

    public static let standard = SessionMixPreferences()

    public init(
        templates: [SessionMixTemplate] = SessionMixTemplate.builtInDefaults,
        selectedTemplateID: UUID? = SessionMixTemplate.morningCommuteID
    ) {
        let normalized = ListeningSessionMixGenerator.normalizedTemplates(templates)
        self.templates = normalized.isEmpty ? SessionMixTemplate.builtInDefaults : normalized
        if let selectedTemplateID, self.templates.contains(where: { $0.id == selectedTemplateID }) {
            self.selectedTemplateID = selectedTemplateID
        } else {
            self.selectedTemplateID = self.templates.first?.id
        }
    }

    private enum CodingKeys: String, CodingKey {
        case templates
        case selectedTemplateID
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let templates = try container.decodeIfPresent([SessionMixTemplate].self, forKey: .templates) ?? SessionMixTemplate.builtInDefaults
        let selectedTemplateID = try container.decodeIfPresent(UUID.self, forKey: .selectedTemplateID)
        self.init(templates: templates, selectedTemplateID: selectedTemplateID)
    }

    public var activeTemplate: SessionMixTemplate {
        if let selectedTemplateID, let match = templates.first(where: { $0.id == selectedTemplateID }) {
            return match
        }
        return templates.first ?? SessionMixTemplate.builtInDefaults[0]
    }
}

public struct SessionMixTrackInput: Equatable, Sendable {
    public let trackID: UUID
    public let title: String
    public let showKey: String
    public let showName: String
    public let duration: TimeInterval
    public let playbackRate: Double
    public let status: ListeningStatus
    public let priorityTier: ShowPriorityTier
    public let isHidden: Bool
    public let isFailed: Bool

    public init(
        trackID: UUID,
        title: String,
        showKey: String,
        showName: String,
        duration: TimeInterval,
        playbackRate: Double = 1.0,
        status: ListeningStatus = .unplayed,
        priorityTier: ShowPriorityTier = .normal,
        isHidden: Bool = false,
        isFailed: Bool = false
    ) {
        self.trackID = trackID
        self.title = title
        self.showKey = showKey
        self.showName = showName
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.playbackRate = (playbackRate.isFinite && playbackRate > 0.25) ? playbackRate : 1.0
        self.status = status
        self.priorityTier = priorityTier
        self.isHidden = isHidden
        self.isFailed = isFailed
    }

    public func effectiveDuration(usePlaybackSpeed: Bool) -> TimeInterval {
        guard usePlaybackSpeed else { return duration }
        return duration / playbackRate
    }
}

public struct SessionMixItem: Identifiable, Equatable, Sendable {
    public let trackID: UUID
    public let title: String
    public let showKey: String
    public let showName: String
    public let rawDuration: TimeInterval
    public let effectiveDuration: TimeInterval
    public let playbackRate: Double
    public let status: ListeningStatus
    public let priorityTier: ShowPriorityTier
    public let isLocked: Bool

    public var id: UUID { trackID }

    public init(
        trackID: UUID,
        title: String,
        showKey: String,
        showName: String,
        rawDuration: TimeInterval,
        effectiveDuration: TimeInterval,
        playbackRate: Double,
        status: ListeningStatus,
        priorityTier: ShowPriorityTier,
        isLocked: Bool
    ) {
        self.trackID = trackID
        self.title = title
        self.showKey = showKey
        self.showName = showName
        self.rawDuration = rawDuration.isFinite ? max(0, rawDuration) : 0
        self.effectiveDuration = effectiveDuration.isFinite ? max(0, effectiveDuration) : 0
        self.playbackRate = (playbackRate.isFinite && playbackRate > 0.25) ? playbackRate : 1.0
        self.status = status
        self.priorityTier = priorityTier
        self.isLocked = isLocked
    }
}

public struct SessionMixPlan: Equatable, Sendable {
    public let templateName: String
    public let targetDuration: TimeInterval
    public let items: [SessionMixItem]
    public let totalRawDuration: TimeInterval
    public let totalEffectiveDuration: TimeInterval
    public let uniqueShowCount: Int
    public let excludedTrackIDs: [UUID]

    public static let empty = SessionMixPlan(
        templateName: "Morning Commute",
        targetDuration: 35 * 60,
        items: [],
        totalRawDuration: 0,
        totalEffectiveDuration: 0,
        uniqueShowCount: 0,
        excludedTrackIDs: []
    )

    public init(
        templateName: String,
        targetDuration: TimeInterval,
        items: [SessionMixItem],
        totalRawDuration: TimeInterval,
        totalEffectiveDuration: TimeInterval,
        uniqueShowCount: Int,
        excludedTrackIDs: [UUID]
    ) {
        self.templateName = templateName
        self.targetDuration = targetDuration.isFinite ? max(0, targetDuration) : 0
        self.items = items
        self.totalRawDuration = totalRawDuration.isFinite ? max(0, totalRawDuration) : 0
        self.totalEffectiveDuration = totalEffectiveDuration.isFinite ? max(0, totalEffectiveDuration) : 0
        self.uniqueShowCount = max(0, uniqueShowCount)
        self.excludedTrackIDs = excludedTrackIDs
    }

    public var trackIDs: [UUID] {
        items.map(\.trackID)
    }

    public var remainingDuration: TimeInterval {
        max(0, targetDuration - totalEffectiveDuration)
    }

    public var overageDuration: TimeInterval {
        max(0, totalEffectiveDuration - targetDuration)
    }

    public var fillRatio: Double {
        guard targetDuration > 0 else { return 0 }
        return min(1.0, totalEffectiveDuration / targetDuration)
    }
}

public enum ListeningSessionMixGenerator {
    public static let minimumTargetMinutes = 5
    public static let maximumTargetMinutes = 360
    public static let minimumPerShow = 1
    public static let maximumPerShow = 10
    public static let maximumOverageMinutes = 30
    private static let balancedIdealEpisodeSeconds: TimeInterval = 25 * 60

    public static func clampedTargetMinutes(_ value: Int) -> Int {
        min(maximumTargetMinutes, max(minimumTargetMinutes, value))
    }

    public static func clampedMaxPerShow(_ value: Int) -> Int {
        min(maximumPerShow, max(minimumPerShow, value))
    }

    public static func clampedOverageMinutes(_ value: Int) -> Int {
        min(maximumOverageMinutes, max(0, value))
    }

    public static func normalizedTemplates(_ templates: [SessionMixTemplate]) -> [SessionMixTemplate] {
        var seen = Set<UUID>()
        var result: [SessionMixTemplate] = []
        for template in templates {
            guard seen.insert(template.id).inserted else { continue }
            result.append(template)
        }
        return result
    }

    public static func upsertTemplate(_ template: SessionMixTemplate, in preferences: SessionMixPreferences) -> SessionMixPreferences {
        var updated = preferences.templates
        if let index = updated.firstIndex(where: { $0.id == template.id }) {
            updated[index] = template
        } else {
            updated.append(template)
        }
        return SessionMixPreferences(templates: updated, selectedTemplateID: template.id)
    }

    public static func deleteTemplate(id: UUID, in preferences: SessionMixPreferences) -> SessionMixPreferences {
        let remaining = preferences.templates.filter { $0.id != id }
        let fallback = remaining.isEmpty ? SessionMixTemplate.builtInDefaults : remaining
        let nextSelected = preferences.selectedTemplateID == id ? fallback.first?.id : preferences.selectedTemplateID
        return SessionMixPreferences(templates: fallback, selectedTemplateID: nextSelected)
    }

    public static func generate(
        inputs: [SessionMixTrackInput],
        template: SessionMixTemplate,
        lockedTrackIDs: [UUID] = [],
        excludedTrackIDs: [UUID] = []
    ) -> SessionMixPlan {
        let excludedSet = Set(excludedTrackIDs)
        let eligible = inputs.filter { item in
            !item.isHidden
                && !item.isFailed
                && item.status != .played
                && item.duration > 0
                && !excludedSet.contains(item.trackID)
        }

        let targetSeconds = TimeInterval(template.targetMinutes * 60)
        let ceilingSeconds = targetSeconds + TimeInterval(template.allowOverageMinutes * 60)

        var selected: [SessionMixItem] = []
        var usedTrackIDs = Set<UUID>()
        var countByShow: [String: Int] = [:]
        var totalRaw: TimeInterval = 0
        var totalEffective: TimeInterval = 0

        let eligibleByID = Dictionary(uniqueKeysWithValues: eligible.map { ($0.trackID, $0) })
        for lockedID in lockedTrackIDs {
            guard !usedTrackIDs.contains(lockedID), let input = eligibleByID[lockedID] else { continue }
            let eff = input.effectiveDuration(usePlaybackSpeed: template.usePlaybackSpeed)
            usedTrackIDs.insert(lockedID)
            countByShow[input.showKey, default: 0] += 1
            totalRaw += input.duration
            totalEffective += eff
            selected.append(makeItem(from: input, effectiveDuration: eff, isLocked: true))
        }

        let remainingCandidates = eligible
            .filter { !usedTrackIDs.contains($0.trackID) }
            .sorted { lhs, rhs in
                compareCandidates(lhs, rhs, template: template)
            }

        var queuesByShow: [String: [SessionMixTrackInput]] = [:]
        var showOrder: [String] = []
        for candidate in remainingCandidates {
            if queuesByShow[candidate.showKey] == nil {
                showOrder.append(candidate.showKey)
            }
            queuesByShow[candidate.showKey, default: []].append(candidate)
        }

        var madeProgress = true
        while madeProgress && totalEffective < targetSeconds {
            madeProgress = false
            for showKey in showOrder {
                guard totalEffective < targetSeconds else { break }
                let currentShowCount = countByShow[showKey, default: 0]
                guard currentShowCount < template.maxEpisodesPerShow else { continue }
                guard var queue = queuesByShow[showKey], !queue.isEmpty else { continue }

                if let fitIndex = queue.firstIndex(where: { candidate in
                    let eff = candidate.effectiveDuration(usePlaybackSpeed: template.usePlaybackSpeed)
                    return totalEffective + eff <= ceilingSeconds
                }) {
                    let chosen = queue.remove(at: fitIndex)
                    queuesByShow[showKey] = queue
                    let eff = chosen.effectiveDuration(usePlaybackSpeed: template.usePlaybackSpeed)
                    usedTrackIDs.insert(chosen.trackID)
                    countByShow[showKey, default: 0] += 1
                    totalRaw += chosen.duration
                    totalEffective += eff
                    selected.append(makeItem(from: chosen, effectiveDuration: eff, isLocked: false))
                    madeProgress = true
                }
            }
        }

        let uniqueShows = Set(selected.map(\.showKey)).count
        return SessionMixPlan(
            templateName: template.name,
            targetDuration: targetSeconds,
            items: selected,
            totalRawDuration: totalRaw,
            totalEffectiveDuration: totalEffective,
            uniqueShowCount: uniqueShows,
            excludedTrackIDs: excludedTrackIDs
        )
    }

    public static func summaryText(plan: SessionMixPlan) -> String {
        if plan.items.isEmpty {
            return "No unplayed episodes fit \(plan.templateName) (\(LibraryShowGrouping.durationText(plan.targetDuration)))"
        }
        let epWord = plan.items.count == 1 ? "episode" : "episodes"
        let showWord = plan.uniqueShowCount == 1 ? "show" : "shows"
        let effectiveText = LibraryShowGrouping.durationText(plan.totalEffectiveDuration)
        let targetText = LibraryShowGrouping.durationText(plan.targetDuration)
        return "\(plan.items.count) \(epWord) across \(plan.uniqueShowCount) \(showWord) — \(effectiveText) of \(targetText)"
    }

    public static func exportMarkdown(plan: SessionMixPlan, template: SessionMixTemplate) -> String {
        var lines: [String] = [
            "# Session Mix: \(plan.templateName)",
            "",
            "- Target duration: \(template.targetMinutes) min (overage allowance: \(template.allowOverageMinutes) min)",
            "- Pace: \(template.pace.title), max \(template.maxEpisodesPerShow) per show",
            "- Playback speed aware: \(template.usePlaybackSpeed ? "Yes" : "No")",
            "- Total duration: \(LibraryShowGrouping.durationText(plan.totalEffectiveDuration)) across \(plan.uniqueShowCount) show\(plan.uniqueShowCount == 1 ? "" : "s")",
            ""
        ]
        if !plan.items.isEmpty {
            lines.append("## Lineup")
            for (index, item) in plan.items.enumerated() {
                let lockBadge = item.isLocked ? " [Locked]" : ""
                let rateBadge = abs(item.playbackRate - 1.0) > 0.01 ? String(format: " @ %.2gx", item.playbackRate) : ""
                lines.append("\(index + 1). [\(item.showName)] \(item.title) (\(LibraryShowGrouping.durationText(item.effectiveDuration))\(rateBadge))\(lockBadge)")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func makeItem(from input: SessionMixTrackInput, effectiveDuration: TimeInterval, isLocked: Bool) -> SessionMixItem {
        SessionMixItem(
            trackID: input.trackID,
            title: input.title,
            showKey: input.showKey,
            showName: input.showName,
            rawDuration: input.duration,
            effectiveDuration: effectiveDuration,
            playbackRate: input.playbackRate,
            status: input.status,
            priorityTier: input.priorityTier,
            isLocked: isLocked
        )
    }

    private static func compareCandidates(
        _ lhs: SessionMixTrackInput,
        _ rhs: SessionMixTrackInput,
        template: SessionMixTemplate
    ) -> Bool {
        if template.inProgressFirst {
            let lhsInProgress = lhs.status == .inProgress
            let rhsInProgress = rhs.status == .inProgress
            if lhsInProgress != rhsInProgress {
                return lhsInProgress
            }
        }
        if template.boostPriorityShows && lhs.priorityTier.rank != rhs.priorityTier.rank {
            return lhs.priorityTier.rank < rhs.priorityTier.rank
        }
        let lhsEff = lhs.effectiveDuration(usePlaybackSpeed: template.usePlaybackSpeed)
        let rhsEff = rhs.effectiveDuration(usePlaybackSpeed: template.usePlaybackSpeed)
        switch template.pace {
        case .quickWins:
            if lhsEff != rhsEff { return lhsEff < rhsEff }
        case .deepDives:
            if lhsEff != rhsEff { return lhsEff > rhsEff }
        case .balanced:
            let lhsDist = abs(lhsEff - balancedIdealEpisodeSeconds)
            let rhsDist = abs(rhsEff - balancedIdealEpisodeSeconds)
            if lhsDist != rhsDist { return lhsDist < rhsDist }
        }
        return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
    }
}
