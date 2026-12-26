import Foundation

public enum SponsorSegmentCategory: String, Codable, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case sponsor
    case intro
    case outro
    case promo
    case recap
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .sponsor: return "Sponsor"
        case .intro: return "Intro"
        case .outro: return "Outro"
        case .promo: return "Promo"
        case .recap: return "Recap"
        case .custom: return "Custom"
        }
    }

    public var systemImage: String {
        switch self {
        case .sponsor: return "megaphone.fill"
        case .intro: return "forward.end.fill"
        case .outro: return "backward.end.fill"
        case .promo: return "sparkles"
        case .recap: return "arrow.counterclockwise"
        case .custom: return "scissors"
        }
    }
}

public enum SponsorSegmentValidationError: Error, LocalizedError, Equatable, Sendable {
    case invalidTimeRange
    case durationTooShort(minimumSeconds: TimeInterval)
    case exceedsTrackDuration(trackDuration: TimeInterval)
    case overlappingSegment
    case emptyKeyword
    case duplicateKeyword
    case segmentLimitReached(maxCount: Int)

    public var errorDescription: String? {
        switch self {
        case .invalidTimeRange:
            return "End time must be greater than start time and non-negative."
        case .durationTooShort(let minimumSeconds):
            return "Segment must be at least \(Int(minimumSeconds)) second long."
        case .exceedsTrackDuration(let trackDuration):
            return "End time exceeds track duration (\(SponsorSegmentEngine.formatTimestamp(trackDuration)))."
        case .overlappingSegment:
            return "This range overlaps an existing segment on the same episode."
        case .emptyKeyword:
            return "Enter a chapter keyword to add."
        case .duplicateKeyword:
            return "That chapter keyword is already in the list."
        case .segmentLimitReached(let maxCount):
            return "You can store up to \(maxCount) sponsor segments."
        }
    }
}

public struct SponsorSegment: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var trackID: UUID
    public var startTime: TimeInterval
    public var endTime: TimeInterval
    public var category: SponsorSegmentCategory
    public var label: String
    public var isEnabled: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        trackID: UUID,
        startTime: TimeInterval,
        endTime: TimeInterval,
        category: SponsorSegmentCategory = .sponsor,
        label: String = "",
        isEnabled: Bool = true,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.trackID = trackID
        let safeStart = startTime.isFinite ? max(0, startTime) : 0
        let safeEnd = endTime.isFinite ? max(safeStart, endTime) : safeStart
        self.startTime = safeStart
        self.endTime = safeEnd
        self.category = category
        self.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        self.isEnabled = isEnabled
        self.createdAt = createdAt
    }

    public var duration: TimeInterval {
        max(0, endTime - startTime)
    }

    public var displayTitle: String {
        label.isEmpty ? category.displayName : label
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case trackID
        case startTime
        case endTime
        case category
        case label
        case isEnabled
        case createdAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = (try? container.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        let trackID = try container.decode(UUID.self, forKey: .trackID)
        let startTime = (try? container.decodeIfPresent(TimeInterval.self, forKey: .startTime)) ?? 0
        let endTime = (try? container.decodeIfPresent(TimeInterval.self, forKey: .endTime)) ?? startTime
        let category = (try? container.decodeIfPresent(SponsorSegmentCategory.self, forKey: .category)) ?? .sponsor
        let label = (try? container.decodeIfPresent(String.self, forKey: .label)) ?? ""
        let isEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? true
        let createdAt = (try? container.decodeIfPresent(Date.self, forKey: .createdAt)) ?? Date(timeIntervalSinceReferenceDate: 0)
        self.init(
            id: id,
            trackID: trackID,
            startTime: startTime,
            endTime: endTime,
            category: category,
            label: label,
            isEnabled: isEnabled,
            createdAt: createdAt
        )
    }
}

public struct SponsorSkipPreferences: Codable, Equatable, Sendable {
    public var isAutoSkipEnabled: Bool
    public var enabledCategories: [SponsorSegmentCategory]
    public var chapterTitleKeywords: [String]
    public var segments: [SponsorSegment]
    public var totalSkippedSeconds: TimeInterval
    public var totalSkipCount: Int

    public static let defaultKeywords: [String] = [
        "sponsor",
        "ad break",
        "advertisement",
        "brought to you by",
        "promo"
    ]

    public static let standard = SponsorSkipPreferences(
        isAutoSkipEnabled: true,
        enabledCategories: SponsorSegmentCategory.allCases,
        chapterTitleKeywords: defaultKeywords,
        segments: [],
        totalSkippedSeconds: 0,
        totalSkipCount: 0
    )

    public init(
        isAutoSkipEnabled: Bool = true,
        enabledCategories: [SponsorSegmentCategory] = SponsorSegmentCategory.allCases,
        chapterTitleKeywords: [String] = SponsorSkipPreferences.defaultKeywords,
        segments: [SponsorSegment] = [],
        totalSkippedSeconds: TimeInterval = 0,
        totalSkipCount: Int = 0
    ) {
        self.isAutoSkipEnabled = isAutoSkipEnabled
        var seenCategories = Set<SponsorSegmentCategory>()
        self.enabledCategories = enabledCategories.filter { seenCategories.insert($0).inserted }
        self.chapterTitleKeywords = SponsorSegmentEngine.normalizedKeywords(chapterTitleKeywords)
        self.segments = segments.sorted { lhs, rhs in
            if lhs.trackID != rhs.trackID { return lhs.trackID.uuidString < rhs.trackID.uuidString }
            if lhs.startTime != rhs.startTime { return lhs.startTime < rhs.startTime }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        self.totalSkippedSeconds = totalSkippedSeconds.isFinite ? max(0, totalSkippedSeconds) : 0
        self.totalSkipCount = max(0, totalSkipCount)
    }

    private enum CodingKeys: String, CodingKey {
        case isAutoSkipEnabled
        case enabledCategories
        case chapterTitleKeywords
        case segments
        case totalSkippedSeconds
        case totalSkipCount
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let isAutoSkipEnabled = ((try? container.decodeIfPresent(Bool.self, forKey: .isAutoSkipEnabled)) ?? nil) ?? true
        let enabledCategories = ((try? container.decodeIfPresent([SponsorSegmentCategory].self, forKey: .enabledCategories)) ?? nil) ?? SponsorSegmentCategory.allCases
        let chapterTitleKeywords = ((try? container.decodeIfPresent([String].self, forKey: .chapterTitleKeywords)) ?? nil) ?? SponsorSkipPreferences.defaultKeywords
        let segments = ((try? container.decodeIfPresent([SponsorSegment].self, forKey: .segments)) ?? nil) ?? []
        let totalSkippedSeconds = ((try? container.decodeIfPresent(TimeInterval.self, forKey: .totalSkippedSeconds)) ?? nil) ?? 0
        let totalSkipCount = ((try? container.decodeIfPresent(Int.self, forKey: .totalSkipCount)) ?? nil) ?? 0
        self.init(
            isAutoSkipEnabled: isAutoSkipEnabled,
            enabledCategories: enabledCategories,
            chapterTitleKeywords: chapterTitleKeywords,
            segments: segments,
            totalSkippedSeconds: totalSkippedSeconds,
            totalSkipCount: totalSkipCount
        )
    }
}

public struct SponsorSkipSummary: Equatable, Sendable {
    public let trackSegmentCount: Int
    public let trackActiveSegmentCount: Int
    public let trackSkippableSeconds: TimeInterval
    public let totalSegmentCount: Int
    public let lifetimeSkippedSeconds: TimeInterval
    public let lifetimeSkipCount: Int

    public static let empty = SponsorSkipSummary(
        trackSegmentCount: 0,
        trackActiveSegmentCount: 0,
        trackSkippableSeconds: 0,
        totalSegmentCount: 0,
        lifetimeSkippedSeconds: 0,
        lifetimeSkipCount: 0
    )
}

public enum SponsorSegmentEngine {
    public static let minimumSegmentDuration: TimeInterval = 1.0
    public static let maxStoredSegments = 500
    public static let endBufferTolerance: TimeInterval = 0.25

    public static func normalizedKeywords(_ keywords: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for keyword in keywords {
            let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
            let folded = trimmed.lowercased()
            guard !folded.isEmpty, seen.insert(folded).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    public static func validateAndCreateSegment(
        trackID: UUID,
        startTime: TimeInterval,
        endTime: TimeInterval,
        trackDuration: TimeInterval,
        category: SponsorSegmentCategory,
        label: String = "",
        existing: [SponsorSegment],
        now: Date = Date()
    ) -> Result<SponsorSegment, SponsorSegmentValidationError> {
        guard existing.count < maxStoredSegments else {
            return .failure(.segmentLimitReached(maxCount: maxStoredSegments))
        }
        guard startTime.isFinite, endTime.isFinite, startTime >= 0, endTime > startTime else {
            return .failure(.invalidTimeRange)
        }
        guard endTime - startTime >= minimumSegmentDuration else {
            return .failure(.durationTooShort(minimumSeconds: minimumSegmentDuration))
        }
        if trackDuration.isFinite, trackDuration > 0, endTime > trackDuration + 0.5 {
            return .failure(.exceedsTrackDuration(trackDuration: trackDuration))
        }
        let clampedEnd = (trackDuration.isFinite && trackDuration > 0) ? min(endTime, trackDuration) : endTime
        let hasOverlap = existing.contains { segment in
            segment.trackID == trackID && startTime < segment.endTime && clampedEnd > segment.startTime
        }
        if hasOverlap {
            return .failure(.overlappingSegment)
        }
        let segment = SponsorSegment(
            trackID: trackID,
            startTime: startTime,
            endTime: clampedEnd,
            category: category,
            label: label,
            isEnabled: true,
            createdAt: now
        )
        return .success(segment)
    }

    public static func addKeyword(
        _ rawKeyword: String,
        to existing: [String]
    ) -> Result<[String], SponsorSegmentValidationError> {
        let trimmed = rawKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(.emptyKeyword)
        }
        let folded = trimmed.lowercased()
        if existing.contains(where: { $0.lowercased() == folded }) {
            return .failure(.duplicateKeyword)
        }
        return .success(existing + [trimmed])
    }

    public static func segments(for trackID: UUID, in preferences: SponsorSkipPreferences) -> [SponsorSegment] {
        preferences.segments
            .filter { $0.trackID == trackID }
            .sorted { lhs, rhs in
                if lhs.startTime != rhs.startTime { return lhs.startTime < rhs.startTime }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    public static func detectSponsorSegmentsFromChapters(
        trackID: UUID,
        trackDuration: TimeInterval,
        chapters: [Chapter],
        keywords: [String],
        existing: [SponsorSegment],
        now: Date = Date()
    ) -> [SponsorSegment] {
        let orderedChapters = ChapterIndex.chapters(chapters, for: trackID)
        let normalizedKeys = normalizedKeywords(keywords).map { $0.lowercased() }
        guard !orderedChapters.isEmpty, !normalizedKeys.isEmpty else { return [] }

        var created: [SponsorSegment] = []
        var workingExisting = existing

        for index in orderedChapters.indices {
            let chapter = orderedChapters[index]
            let titleLower = chapter.title.lowercased()
            guard normalizedKeys.contains(where: { titleLower.contains($0) }) else { continue }
            let endTime: TimeInterval
            if index + 1 < orderedChapters.count {
                endTime = orderedChapters[index + 1].startTime
            } else if trackDuration.isFinite && trackDuration > chapter.startTime {
                endTime = trackDuration
            } else {
                continue
            }
            let category: SponsorSegmentCategory
            if titleLower.contains("intro") {
                category = .intro
            } else if titleLower.contains("outro") {
                category = .outro
            } else if titleLower.contains("promo") {
                category = .promo
            } else if titleLower.contains("recap") {
                category = .recap
            } else {
                category = .sponsor
            }
            if case .success(let segment) = validateAndCreateSegment(
                trackID: trackID,
                startTime: chapter.startTime,
                endTime: endTime,
                trackDuration: trackDuration,
                category: category,
                label: chapter.title,
                existing: workingExisting,
                now: now
            ) {
                created.append(segment)
                workingExisting.append(segment)
            }
        }
        return created
    }

    public static func activeSkipTarget(
        for trackID: UUID,
        at playbackTime: TimeInterval,
        preferences: SponsorSkipPreferences
    ) -> SponsorSegment? {
        guard preferences.isAutoSkipEnabled, playbackTime.isFinite else { return nil }
        let enabledSet = Set(preferences.enabledCategories)
        return segments(for: trackID, in: preferences).first { segment in
            segment.isEnabled &&
            enabledSet.contains(segment.category) &&
            playbackTime >= segment.startTime &&
            playbackTime < max(segment.startTime, segment.endTime - endBufferTolerance)
        }
    }

    public static func effectiveDuration(
        for trackID: UUID,
        rawDuration: TimeInterval,
        preferences: SponsorSkipPreferences
    ) -> TimeInterval {
        guard rawDuration.isFinite, rawDuration > 0 else { return 0 }
        guard preferences.isAutoSkipEnabled else { return rawDuration }
        let enabledSet = Set(preferences.enabledCategories)
        let activeSegments = segments(for: trackID, in: preferences).filter {
            $0.isEnabled && enabledSet.contains($0.category)
        }
        let skipped = mergedSkippedDuration(activeSegments, clampedTo: rawDuration)
        return max(0, rawDuration - skipped)
    }

    public static func summary(
        for trackID: UUID?,
        preferences: SponsorSkipPreferences
    ) -> SponsorSkipSummary {
        let enabledSet = Set(preferences.enabledCategories)
        let trackSegs = trackID.map { segments(for: $0, in: preferences) } ?? []
        let activeTrackSegs = trackSegs.filter { $0.isEnabled && enabledSet.contains($0.category) }
        let skippable = mergedSkippedDuration(activeTrackSegs, clampedTo: nil)
        return SponsorSkipSummary(
            trackSegmentCount: trackSegs.count,
            trackActiveSegmentCount: activeTrackSegs.count,
            trackSkippableSeconds: skippable,
            totalSegmentCount: preferences.segments.count,
            lifetimeSkippedSeconds: preferences.totalSkippedSeconds,
            lifetimeSkipCount: preferences.totalSkipCount
        )
    }

    public static func parseTimestamp(_ raw: String) -> TimeInterval? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let seconds = Double(trimmed), seconds.isFinite, seconds >= 0 {
            return seconds
        }
        let parts = trimmed.split(separator: ":").map(String.init)
        guard parts.count == 2 || parts.count == 3 else { return nil }
        var total: TimeInterval = 0
        for part in parts {
            guard let value = Double(part), value.isFinite, value >= 0 else { return nil }
            total = total * 60 + value
        }
        return total
    }

    public static func formatTimestamp(_ seconds: TimeInterval) -> String {
        let safe = seconds.isFinite ? max(0, Int(seconds.rounded())) : 0
        let hours = safe / 3600
        let minutes = (safe % 3600) / 60
        let secs = safe % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    public static func exportMarkdown(
        trackTitle: String,
        segments: [SponsorSegment],
        preferences: SponsorSkipPreferences
    ) -> String {
        var lines: [String] = []
        lines.append("# Sponsor Skip Segments — \(trackTitle)")
        lines.append("")
        lines.append("- Auto-skip enabled: \(preferences.isAutoSkipEnabled ? "Yes" : "No")")
        lines.append("- Segments on episode: \(segments.count)")
        lines.append("- Lifetime skips: \(preferences.totalSkipCount) (\(formatTimestamp(preferences.totalSkippedSeconds)) saved)")
        lines.append("")
        if segments.isEmpty {
            lines.append("_No segments configured for this episode._")
        } else {
            for segment in segments {
                let state = segment.isEnabled ? "Active" : "Paused"
                lines.append("- [\(formatTimestamp(segment.startTime)) - \(formatTimestamp(segment.endTime))] **\(segment.displayTitle)** (\(segment.category.displayName), \(state), \(formatTimestamp(segment.duration)))")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func mergedSkippedDuration(
        _ segments: [SponsorSegment],
        clampedTo maxDuration: TimeInterval?
    ) -> TimeInterval {
        let intervals: [(TimeInterval, TimeInterval)] = segments.compactMap { segment in
            let start = max(0, segment.startTime)
            let end = maxDuration.map { min($0, segment.endTime) } ?? segment.endTime
            guard end > start else { return nil }
            return (start, end)
        }.sorted { $0.0 < $1.0 }

        guard !intervals.isEmpty else { return 0 }
        var total: TimeInterval = 0
        var currentStart = intervals[0].0
        var currentEnd = intervals[0].1
        for (start, end) in intervals.dropFirst() {
            if start <= currentEnd {
                currentEnd = max(currentEnd, end)
            } else {
                total += currentEnd - currentStart
                currentStart = start
                currentEnd = end
            }
        }
        total += currentEnd - currentStart
        return total
    }
}
