import Foundation

public enum HighlightReelCategory: String, CaseIterable, Codable, Equatable, Hashable, Sendable, Identifiable {
    case insights
    case quotes
    case study
    case interviews
    case funny
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .insights: return "Insights"
        case .quotes: return "Quotes"
        case .study: return "Study Notes"
        case .interviews: return "Interviews"
        case .funny: return "Funny Moments"
        case .custom: return "Custom"
        }
    }

    public var symbolName: String {
        switch self {
        case .insights: return "lightbulb"
        case .quotes: return "quote.opening"
        case .study: return "book"
        case .interviews: return "mic"
        case .funny: return "face.smiling"
        case .custom: return "sparkles"
        }
    }
}

public struct HighlightSegment: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var trackID: UUID
    public var trackTitle: String
    public var showName: String
    public var startTime: TimeInterval
    public var endTime: TimeInterval
    public var quoteText: String
    public var speakerName: String
    public var label: String
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        trackID: UUID,
        trackTitle: String,
        showName: String = "",
        startTime: TimeInterval,
        endTime: TimeInterval,
        quoteText: String = "",
        speakerName: String = "",
        label: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.trackID = trackID
        self.trackTitle = trackTitle
        self.showName = showName
        self.startTime = max(0, startTime.isFinite ? startTime : 0)
        self.endTime = max(self.startTime, endTime.isFinite ? endTime : self.startTime)
        self.quoteText = quoteText
        self.speakerName = speakerName
        self.label = label
        self.createdAt = createdAt
    }

    public var duration: TimeInterval {
        max(0, endTime - startTime)
    }

    public var formattedRange: String {
        "\(HighlightReelEngine.formatTimestamp(startTime)) – \(HighlightReelEngine.formatTimestamp(endTime))"
    }
}

public struct HighlightReel: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var title: String
    public var subtitle: String
    public var category: HighlightReelCategory
    public var segments: [HighlightSegment]
    public var defaultPlaybackRate: Double
    public var transitionGapSeconds: Double
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        subtitle: String = "",
        category: HighlightReelCategory = .insights,
        segments: [HighlightSegment] = [],
        defaultPlaybackRate: Double = 1.0,
        transitionGapSeconds: Double = 1.0,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.category = category
        self.segments = segments
        self.defaultPlaybackRate = min(3.0, max(0.5, defaultPlaybackRate.isFinite ? defaultPlaybackRate : 1.0))
        self.transitionGapSeconds = min(10.0, max(0.0, transitionGapSeconds.isFinite ? transitionGapSeconds : 1.0))
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var totalDuration: TimeInterval {
        let segmentSum = segments.reduce(0.0) { $0 + $1.duration }
        let gaps = segments.count > 1 ? Double(segments.count - 1) * transitionGapSeconds : 0.0
        return segmentSum + gaps
    }

    public var uniqueTrackCount: Int {
        Set(segments.map(\.trackID)).count
    }

    public var uniqueShowCount: Int {
        let names = segments.map { $0.showName.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return Set(names.map { $0.lowercased() }).count
    }
}

public struct HighlightReelSummary: Equatable, Sendable {
    public let reelCount: Int
    public let segmentCount: Int
    public let totalDuration: TimeInterval
    public let uniqueTrackCount: Int

    public init(reelCount: Int, segmentCount: Int, totalDuration: TimeInterval, uniqueTrackCount: Int) {
        self.reelCount = reelCount
        self.segmentCount = segmentCount
        self.totalDuration = totalDuration
        self.uniqueTrackCount = uniqueTrackCount
    }
}

public struct HighlightPlaybackStep: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let trackID: UUID
    public let trackTitle: String
    public let startTime: TimeInterval
    public let endTime: TimeInterval
    public let orderIndex: Int

    public init(
        id: UUID,
        trackID: UUID,
        trackTitle: String,
        startTime: TimeInterval,
        endTime: TimeInterval,
        orderIndex: Int
    ) {
        self.id = id
        self.trackID = trackID
        self.trackTitle = trackTitle
        self.startTime = startTime
        self.endTime = endTime
        self.orderIndex = orderIndex
    }
}

public struct HighlightReelPreferences: Codable, Equatable, Sendable {
    public var reels: [HighlightReel]
    public var selectedReelID: UUID?
    public var defaultCaptureLengthSeconds: Double
    public var includeTimestampsInExport: Bool

    public init(
        reels: [HighlightReel] = [],
        selectedReelID: UUID? = nil,
        defaultCaptureLengthSeconds: Double = 30.0,
        includeTimestampsInExport: Bool = true
    ) {
        self.reels = reels
        self.selectedReelID = selectedReelID
        self.defaultCaptureLengthSeconds = min(300.0, max(5.0, defaultCaptureLengthSeconds.isFinite ? defaultCaptureLengthSeconds : 30.0))
        self.includeTimestampsInExport = includeTimestampsInExport
    }

    public static let standard = HighlightReelPreferences()
}

public enum HighlightReelError: Error, LocalizedError, Equatable, Sendable {
    case emptyTitle
    case duplicateTitle(String)
    case invalidTimeRange
    case segmentOutOfBounds(TimeInterval)
    case duplicateSegment
    case reelNotFound
    case segmentNotFound
    case emptyReel
    case invalidPlaybackRate
    case invalidJSON

    public var errorDescription: String? {
        switch self {
        case .emptyTitle:
            return "Reel title cannot be empty."
        case .duplicateTitle(let title):
            return "A highlight reel named \"\(title)\" already exists."
        case .invalidTimeRange:
            return "Segment end time must be greater than start time."
        case .segmentOutOfBounds(let maxDuration):
            return "Segment range exceeds track duration (\(HighlightReelEngine.formatTimestamp(maxDuration)))."
        case .duplicateSegment:
            return "An identical highlight segment already exists in this reel."
        case .reelNotFound:
            return "Highlight reel could not be found."
        case .segmentNotFound:
            return "Highlight segment could not be found."
        case .emptyReel:
            return "This highlight reel has no segments yet."
        case .invalidPlaybackRate:
            return "Playback rate must be between 0.5x and 3.0x."
        case .invalidJSON:
            return "Could not decode highlight reel JSON."
        }
    }
}

public enum HighlightReelEngine {
    public static func normalizedTitle(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func createReel(
        title: String,
        subtitle: String = "",
        category: HighlightReelCategory = .insights,
        defaultPlaybackRate: Double = 1.0,
        transitionGapSeconds: Double = 1.0,
        in preferences: HighlightReelPreferences,
        now: Date = Date()
    ) -> Result<(preferences: HighlightReelPreferences, reel: HighlightReel), HighlightReelError> {
        let cleanTitle = normalizedTitle(title)
        guard !cleanTitle.isEmpty else { return .failure(.emptyTitle) }
        guard defaultPlaybackRate.isFinite, defaultPlaybackRate >= 0.5, defaultPlaybackRate <= 3.0 else {
            return .failure(.invalidPlaybackRate)
        }
        if preferences.reels.contains(where: { $0.title.caseInsensitiveCompare(cleanTitle) == .orderedSame }) {
            return .failure(.duplicateTitle(cleanTitle))
        }
        let reel = HighlightReel(
            title: cleanTitle,
            subtitle: subtitle.trimmingCharacters(in: .whitespacesAndNewlines),
            category: category,
            segments: [],
            defaultPlaybackRate: defaultPlaybackRate,
            transitionGapSeconds: transitionGapSeconds,
            createdAt: now,
            updatedAt: now
        )
        var updated = preferences
        updated.reels.insert(reel, at: 0)
        updated.selectedReelID = reel.id
        return .success((updated, reel))
    }

    public static func renameReel(
        id: UUID,
        title: String,
        subtitle: String,
        category: HighlightReelCategory,
        in preferences: HighlightReelPreferences,
        now: Date = Date()
    ) -> Result<HighlightReelPreferences, HighlightReelError> {
        guard let index = preferences.reels.firstIndex(where: { $0.id == id }) else {
            return .failure(.reelNotFound)
        }
        let cleanTitle = normalizedTitle(title)
        guard !cleanTitle.isEmpty else { return .failure(.emptyTitle) }
        if preferences.reels.contains(where: { $0.id != id && $0.title.caseInsensitiveCompare(cleanTitle) == .orderedSame }) {
            return .failure(.duplicateTitle(cleanTitle))
        }
        var updated = preferences
        updated.reels[index].title = cleanTitle
        updated.reels[index].subtitle = subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.reels[index].category = category
        updated.reels[index].updatedAt = now
        return .success(updated)
    }

    public static func duplicateReel(
        id: UUID,
        in preferences: HighlightReelPreferences,
        now: Date = Date()
    ) -> Result<(preferences: HighlightReelPreferences, reel: HighlightReel), HighlightReelError> {
        guard let source = preferences.reels.first(where: { $0.id == id }) else {
            return .failure(.reelNotFound)
        }
        let existingTitles = Set(preferences.reels.map { $0.title.lowercased() })
        var candidate = "\(source.title) Copy"
        var counter = 2
        while existingTitles.contains(candidate.lowercased()) {
            candidate = "\(source.title) Copy \(counter)"
            counter += 1
        }
        let clonedSegments = source.segments.map { segment in
            HighlightSegment(
                trackID: segment.trackID,
                trackTitle: segment.trackTitle,
                showName: segment.showName,
                startTime: segment.startTime,
                endTime: segment.endTime,
                quoteText: segment.quoteText,
                speakerName: segment.speakerName,
                label: segment.label,
                createdAt: now
            )
        }
        let copy = HighlightReel(
            title: candidate,
            subtitle: source.subtitle,
            category: source.category,
            segments: clonedSegments,
            defaultPlaybackRate: source.defaultPlaybackRate,
            transitionGapSeconds: source.transitionGapSeconds,
            createdAt: now,
            updatedAt: now
        )
        var updated = preferences
        updated.reels.insert(copy, at: 0)
        updated.selectedReelID = copy.id
        return .success((updated, copy))
    }

    public static func deleteReel(
        id: UUID,
        in preferences: HighlightReelPreferences
    ) -> Result<HighlightReelPreferences, HighlightReelError> {
        guard let index = preferences.reels.firstIndex(where: { $0.id == id }) else {
            return .failure(.reelNotFound)
        }
        var updated = preferences
        updated.reels.remove(at: index)
        if updated.selectedReelID == id {
            updated.selectedReelID = updated.reels.first?.id
        }
        return .success(updated)
    }

    public static func addSegment(
        toReelID reelID: UUID,
        trackID: UUID,
        trackTitle: String,
        showName: String = "",
        trackDuration: TimeInterval?,
        startTime: TimeInterval,
        endTime: TimeInterval,
        quoteText: String = "",
        speakerName: String = "",
        label: String = "",
        in preferences: HighlightReelPreferences,
        now: Date = Date()
    ) -> Result<(preferences: HighlightReelPreferences, segment: HighlightSegment), HighlightReelError> {
        guard let reelIndex = preferences.reels.firstIndex(where: { $0.id == reelID }) else {
            return .failure(.reelNotFound)
        }
        guard startTime.isFinite, endTime.isFinite, startTime >= 0, endTime > startTime else {
            return .failure(.invalidTimeRange)
        }
        if let maxDuration = trackDuration, maxDuration.isFinite, maxDuration > 0, endTime > maxDuration + 0.5 {
            return .failure(.segmentOutOfBounds(maxDuration))
        }
        let cleanQuote = quoteText.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSpeaker = speakerName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let isDuplicate = preferences.reels[reelIndex].segments.contains { existing in
            existing.trackID == trackID &&
            abs(existing.startTime - startTime) < 0.5 &&
            abs(existing.endTime - endTime) < 0.5
        }
        if isDuplicate {
            return .failure(.duplicateSegment)
        }
        let segment = HighlightSegment(
            trackID: trackID,
            trackTitle: trackTitle.trimmingCharacters(in: .whitespacesAndNewlines),
            showName: showName.trimmingCharacters(in: .whitespacesAndNewlines),
            startTime: startTime,
            endTime: endTime,
            quoteText: cleanQuote,
            speakerName: cleanSpeaker,
            label: cleanLabel,
            createdAt: now
        )
        var updated = preferences
        updated.reels[reelIndex].segments.append(segment)
        updated.reels[reelIndex].updatedAt = now
        return .success((updated, segment))
    }

    public static func removeSegment(
        segmentID: UUID,
        fromReelID reelID: UUID,
        in preferences: HighlightReelPreferences,
        now: Date = Date()
    ) -> Result<HighlightReelPreferences, HighlightReelError> {
        guard let reelIndex = preferences.reels.firstIndex(where: { $0.id == reelID }) else {
            return .failure(.reelNotFound)
        }
        guard let segIndex = preferences.reels[reelIndex].segments.firstIndex(where: { $0.id == segmentID }) else {
            return .failure(.segmentNotFound)
        }
        var updated = preferences
        updated.reels[reelIndex].segments.remove(at: segIndex)
        updated.reels[reelIndex].updatedAt = now
        return .success(updated)
    }

    public static func moveSegment(
        segmentID: UUID,
        inReelID reelID: UUID,
        direction: Int,
        in preferences: HighlightReelPreferences,
        now: Date = Date()
    ) -> Result<HighlightReelPreferences, HighlightReelError> {
        guard let reelIndex = preferences.reels.firstIndex(where: { $0.id == reelID }) else {
            return .failure(.reelNotFound)
        }
        guard let segIndex = preferences.reels[reelIndex].segments.firstIndex(where: { $0.id == segmentID }) else {
            return .failure(.segmentNotFound)
        }
        let targetIndex = segIndex + direction
        guard targetIndex >= 0, targetIndex < preferences.reels[reelIndex].segments.count else {
            return .success(preferences)
        }
        var updated = preferences
        let item = updated.reels[reelIndex].segments.remove(at: segIndex)
        updated.reels[reelIndex].segments.insert(item, at: targetIndex)
        updated.reels[reelIndex].updatedAt = now
        return .success(updated)
    }

    public static func importBookmarks(
        _ bookmarks: [Bookmark],
        trackLookup: [UUID: AudioTrack],
        titleProvider: (AudioTrack) -> String,
        toReelID reelID: UUID,
        clipLengthSeconds: Double,
        in preferences: HighlightReelPreferences,
        now: Date = Date()
    ) -> Result<(preferences: HighlightReelPreferences, importedCount: Int), HighlightReelError> {
        guard preferences.reels.contains(where: { $0.id == reelID }) else {
            return .failure(.reelNotFound)
        }
        let length = min(300.0, max(5.0, clipLengthSeconds.isFinite ? clipLengthSeconds : 30.0))
        var current = preferences
        var imported = 0
        for bookmark in bookmarks {
            guard let track = trackLookup[bookmark.trackID] else { continue }
            let start = max(0, bookmark.time)
            let rawEnd = start + length
            let end = track.duration > 0 ? min(track.duration, rawEnd) : rawEnd
            guard end > start else { continue }
            let showName = ShowIdentity.name(for: track) ?? ""
            let result = addSegment(
                toReelID: reelID,
                trackID: track.id,
                trackTitle: titleProvider(track),
                showName: showName,
                trackDuration: track.duration > 0 ? track.duration : nil,
                startTime: start,
                endTime: end,
                quoteText: bookmark.note ?? "",
                label: bookmark.title,
                in: current,
                now: now
            )
            if case .success(let step) = result {
                current = step.preferences
                imported += 1
            }
        }
        return .success((current, imported))
    }

    public static func playbackPlan(for reel: HighlightReel) -> [HighlightPlaybackStep] {
        reel.segments.enumerated().map { index, segment in
            HighlightPlaybackStep(
                id: segment.id,
                trackID: segment.trackID,
                trackTitle: segment.trackTitle,
                startTime: segment.startTime,
                endTime: segment.endTime,
                orderIndex: index
            )
        }
    }

    public static func summary(for preferences: HighlightReelPreferences) -> HighlightReelSummary {
        let allSegments = preferences.reels.flatMap(\.segments)
        let totalDuration = preferences.reels.reduce(0.0) { $0 + $1.totalDuration }
        let uniqueTracks = Set(allSegments.map(\.trackID)).count
        return HighlightReelSummary(
            reelCount: preferences.reels.count,
            segmentCount: allSegments.count,
            totalDuration: totalDuration,
            uniqueTrackCount: uniqueTracks
        )
    }

    public static func exportMarkdown(
        for reel: HighlightReel,
        includeTimestamps: Bool = true
    ) -> Result<String, HighlightReelError> {
        guard !reel.segments.isEmpty else { return .failure(.emptyReel) }
        var lines: [String] = []
        lines.append("# \(reel.title)")
        if !reel.subtitle.isEmpty {
            lines.append(reel.subtitle)
        }
        lines.append("")
        lines.append("- Category: \(reel.category.displayName)")
        lines.append("- Segments: \(reel.segments.count)")
        lines.append("- Total Duration: \(formatTimestamp(reel.totalDuration))")
        lines.append("")
        for (index, segment) in reel.segments.enumerated() {
            var header = "\(index + 1). **\(segment.trackTitle)**"
            if !segment.showName.isEmpty {
                header += " (\(segment.showName))"
            }
            if includeTimestamps {
                header += " [\(segment.formattedRange)]"
            }
            lines.append(header)
            if !segment.label.isEmpty {
                lines.append("   - Label: \(segment.label)")
            }
            if !segment.speakerName.isEmpty {
                lines.append("   - Speaker: \(segment.speakerName)")
            }
            if !segment.quoteText.isEmpty {
                lines.append("   > \(segment.quoteText)")
            }
        }
        return .success(lines.joined(separator: "\n"))
    }

    public static func exportJSON(for reel: HighlightReel) -> Result<String, HighlightReelError> {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(reel), let text = String(data: data, encoding: .utf8) else {
            return .failure(.invalidJSON)
        }
        return .success(text)
    }

    public static func importJSON(
        _ jsonText: String,
        into preferences: HighlightReelPreferences,
        now: Date = Date()
    ) -> Result<(preferences: HighlightReelPreferences, reel: HighlightReel), HighlightReelError> {
        guard let data = jsonText.data(using: .utf8) else {
            return .failure(.invalidJSON)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard var decoded = try? decoder.decode(HighlightReel.self, from: data) else {
            return .failure(.invalidJSON)
        }
        let cleanTitle = normalizedTitle(decoded.title)
        guard !cleanTitle.isEmpty else { return .failure(.emptyTitle) }
        let existingTitles = Set(preferences.reels.map { $0.title.lowercased() })
        var finalTitle = cleanTitle
        var suffix = 2
        while existingTitles.contains(finalTitle.lowercased()) {
            finalTitle = "\(cleanTitle) (\(suffix))"
            suffix += 1
        }
        let importedReel = HighlightReel(
            title: finalTitle,
            subtitle: decoded.subtitle,
            category: decoded.category,
            segments: decoded.segments.filter { $0.endTime > $0.startTime }.map { segment in
                HighlightSegment(
                    trackID: segment.trackID,
                    trackTitle: segment.trackTitle,
                    showName: segment.showName,
                    startTime: segment.startTime,
                    endTime: segment.endTime,
                    quoteText: segment.quoteText,
                    speakerName: segment.speakerName,
                    label: segment.label,
                    createdAt: segment.createdAt
                )
            },
            defaultPlaybackRate: decoded.defaultPlaybackRate,
            transitionGapSeconds: decoded.transitionGapSeconds,
            createdAt: now,
            updatedAt: now
        )
        decoded = importedReel
        var updated = preferences
        updated.reels.insert(decoded, at: 0)
        updated.selectedReelID = decoded.id
        return .success((updated, decoded))
    }

    public static func formatTimestamp(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
}
