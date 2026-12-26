import Foundation

public enum SeriesArcStatus: String, Codable, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case notStarted
    case inProgress
    case completed

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .notStarted: return "Not Started"
        case .inProgress: return "In Progress"
        case .completed: return "Completed"
        }
    }
}

public enum SeriesSortOrder: String, Codable, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case pinnedThenProgress
    case nameAscending
    case remainingTimeAscending
    case recentlyUpdated

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .pinnedThenProgress: return "Pinned & Active"
        case .nameAscending: return "Name (A-Z)"
        case .remainingTimeAscending: return "Shortest Remaining"
        case .recentlyUpdated: return "Recently Updated"
        }
    }
}

public enum SeriesTrackerError: Error, LocalizedError, Equatable, Sendable {
    case emptyName
    case duplicateName
    case notEnoughTracks
    case arcNotFound
    case trackAlreadyInArc
    case maxArcsReached(limit: Int)

    public var errorDescription: String? {
        switch self {
        case .emptyName:
            return "Enter a name for this episode series."
        case .duplicateName:
            return "A series with that name already exists."
        case .notEnoughTracks:
            return "Select at least one episode for a series."
        case .arcNotFound:
            return "That episode series could not be found."
        case .trackAlreadyInArc:
            return "That episode is already in this series."
        case .maxArcsReached(let limit):
            return "You can track up to \(limit) episode series."
        }
    }
}

public struct EpisodeSeriesArc: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var note: String
    public var trackIDs: [UUID]
    public var isPinned: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        note: String = "",
        trackIDs: [UUID],
        isPinned: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen = Set<UUID>()
        self.trackIDs = trackIDs.filter { seen.insert($0).inserted }
        self.isPinned = isPinned
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case note
        case trackIDs
        case isPinned
        case createdAt
        case updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = (try? container.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        let name = (try? container.decodeIfPresent(String.self, forKey: .name)) ?? "Untitled Series"
        let note = (try? container.decodeIfPresent(String.self, forKey: .note)) ?? ""
        let trackIDs = (try? container.decodeIfPresent([UUID].self, forKey: .trackIDs)) ?? []
        let isPinned = (try? container.decodeIfPresent(Bool.self, forKey: .isPinned)) ?? false
        let createdAt = (try? container.decodeIfPresent(Date.self, forKey: .createdAt)) ?? Date(timeIntervalSinceReferenceDate: 0)
        let updatedAt = (try? container.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? createdAt
        self.init(
            id: id,
            name: name,
            note: note,
            trackIDs: trackIDs,
            isPinned: isPinned,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}

public struct SeriesTrackerPreferences: Codable, Equatable, Sendable {
    public var arcs: [EpisodeSeriesArc]
    public var hideCompletedArcs: Bool
    public var sortOrder: SeriesSortOrder

    public static let standard = SeriesTrackerPreferences(
        arcs: [],
        hideCompletedArcs: false,
        sortOrder: .pinnedThenProgress
    )

    public init(
        arcs: [EpisodeSeriesArc] = [],
        hideCompletedArcs: Bool = false,
        sortOrder: SeriesSortOrder = .pinnedThenProgress
    ) {
        self.arcs = arcs
        self.hideCompletedArcs = hideCompletedArcs
        self.sortOrder = sortOrder
    }

    private enum CodingKeys: String, CodingKey {
        case arcs
        case hideCompletedArcs
        case sortOrder
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let arcs = ((try? container.decodeIfPresent([EpisodeSeriesArc].self, forKey: .arcs)) ?? nil) ?? []
        let hideCompletedArcs = ((try? container.decodeIfPresent(Bool.self, forKey: .hideCompletedArcs)) ?? nil) ?? false
        let sortOrder = ((try? container.decodeIfPresent(SeriesSortOrder.self, forKey: .sortOrder)) ?? nil) ?? .pinnedThenProgress
        self.init(arcs: arcs, hideCompletedArcs: hideCompletedArcs, sortOrder: sortOrder)
    }
}

public struct SeriesTrackInput: Equatable, Sendable {
    public let trackID: UUID
    public let title: String
    public let showKey: String
    public let showName: String
    public let duration: TimeInterval
    public let playbackRate: Float
    public let status: ListeningStatus
    public let isHidden: Bool

    public init(
        trackID: UUID,
        title: String,
        showKey: String,
        showName: String,
        duration: TimeInterval,
        playbackRate: Float = 1.0,
        status: ListeningStatus = .unplayed,
        isHidden: Bool = false
    ) {
        self.trackID = trackID
        self.title = title
        self.showKey = showKey
        self.showName = showName
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.playbackRate = playbackRate.isFinite && playbackRate > 0 ? playbackRate : 1.0
        self.status = status
        self.isHidden = isHidden
    }

    public var effectiveDuration: TimeInterval {
        duration / Double(playbackRate)
    }
}

public struct SeriesProgressSummary: Identifiable, Equatable, Sendable {
    public var id: UUID { arc.id }
    public let arc: EpisodeSeriesArc
    public let totalEpisodes: Int
    public let completedEpisodes: Int
    public let inProgressEpisodes: Int
    public let unplayedEpisodes: Int
    public let missingTrackCount: Int
    public let completionFraction: Double
    public let remainingSeconds: TimeInterval
    public let nextTrackID: UUID?
    public let remainingTrackIDs: [UUID]
    public let status: SeriesArcStatus

    public var completionPercent: Int {
        Int((completionFraction * 100).rounded())
    }
}

public struct SeriesAutoSuggestion: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { showKey + "::" + suggestedName.lowercased() }
    public let suggestedName: String
    public let showKey: String
    public let showName: String
    public let trackIDs: [UUID]
}

public enum EpisodeSeriesAnalyzer {
    public static let maxArcCount = 100

    public static func createArc(
        name: String,
        note: String = "",
        trackIDs: [UUID],
        existing: [EpisodeSeriesArc],
        now: Date = Date()
    ) -> Result<EpisodeSeriesArc, SeriesTrackerError> {
        guard existing.count < maxArcCount else {
            return .failure(.maxArcsReached(limit: maxArcCount))
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(.emptyName)
        }
        if existing.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return .failure(.duplicateName)
        }
        var seen = Set<UUID>()
        let uniqueIDs = trackIDs.filter { seen.insert($0).inserted }
        guard !uniqueIDs.isEmpty else {
            return .failure(.notEnoughTracks)
        }
        return .success(
            EpisodeSeriesArc(
                name: trimmed,
                note: note,
                trackIDs: uniqueIDs,
                isPinned: false,
                createdAt: now,
                updatedAt: now
            )
        )
    }

    public static func addTrack(
        _ trackID: UUID,
        to arcID: UUID,
        in arcs: [EpisodeSeriesArc],
        now: Date = Date()
    ) -> Result<[EpisodeSeriesArc], SeriesTrackerError> {
        guard let index = arcs.firstIndex(where: { $0.id == arcID }) else {
            return .failure(.arcNotFound)
        }
        if arcs[index].trackIDs.contains(trackID) {
            return .failure(.trackAlreadyInArc)
        }
        var updated = arcs
        updated[index].trackIDs.append(trackID)
        updated[index].updatedAt = now
        return .success(updated)
    }

    public static func removeTrack(
        _ trackID: UUID,
        from arcID: UUID,
        in arcs: [EpisodeSeriesArc],
        now: Date = Date()
    ) -> Result<[EpisodeSeriesArc], SeriesTrackerError> {
        guard let index = arcs.firstIndex(where: { $0.id == arcID }) else {
            return .failure(.arcNotFound)
        }
        var updated = arcs
        updated[index].trackIDs.removeAll { $0 == trackID }
        updated[index].updatedAt = now
        return .success(updated)
    }

    public static func moveTrack(
        in arcID: UUID,
        from sourceIndex: Int,
        to destinationIndex: Int,
        arcs: [EpisodeSeriesArc],
        now: Date = Date()
    ) -> Result<[EpisodeSeriesArc], SeriesTrackerError> {
        guard let arcIndex = arcs.firstIndex(where: { $0.id == arcID }) else {
            return .failure(.arcNotFound)
        }
        var updated = arcs
        var ids = updated[arcIndex].trackIDs
        guard ids.indices.contains(sourceIndex),
              destinationIndex >= 0,
              destinationIndex < ids.count,
              sourceIndex != destinationIndex else {
            return .success(updated)
        }
        let item = ids.remove(at: sourceIndex)
        ids.insert(item, at: destinationIndex)
        updated[arcIndex].trackIDs = ids
        updated[arcIndex].updatedAt = now
        return .success(updated)
    }

    public static func progress(
        for arc: EpisodeSeriesArc,
        inputsByID: [UUID: SeriesTrackInput]
    ) -> SeriesProgressSummary {
        var completed = 0
        var inProgress = 0
        var unplayed = 0
        var missing = 0
        var remainingSeconds: TimeInterval = 0
        var remainingTrackIDs: [UUID] = []

        for trackID in arc.trackIDs {
            guard let input = inputsByID[trackID] else {
                missing += 1
                continue
            }
            switch input.status {
            case .played:
                completed += 1
            case .inProgress:
                inProgress += 1
                remainingSeconds += input.effectiveDuration
                remainingTrackIDs.append(trackID)
            case .unplayed:
                unplayed += 1
                remainingSeconds += input.effectiveDuration
                remainingTrackIDs.append(trackID)
            }
        }

        let presentTotal = completed + inProgress + unplayed
        let fraction: Double = presentTotal > 0 ? Double(completed) / Double(presentTotal) : 0
        let status: SeriesArcStatus
        if presentTotal > 0 && completed == presentTotal {
            status = .completed
        } else if completed > 0 || inProgress > 0 {
            status = .inProgress
        } else {
            status = .notStarted
        }

        return SeriesProgressSummary(
            arc: arc,
            totalEpisodes: presentTotal,
            completedEpisodes: completed,
            inProgressEpisodes: inProgress,
            unplayedEpisodes: unplayed,
            missingTrackCount: missing,
            completionFraction: fraction,
            remainingSeconds: remainingSeconds,
            nextTrackID: remainingTrackIDs.first,
            remainingTrackIDs: remainingTrackIDs,
            status: status
        )
    }

    public static func summaries(
        preferences: SeriesTrackerPreferences,
        inputs: [SeriesTrackInput],
        searchText: String = ""
    ) -> [SeriesProgressSummary] {
        let inputsByID = Dictionary(uniqueKeysWithValues: inputs.map { ($0.trackID, $0) })
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        var list = preferences.arcs.map { progress(for: $0, inputsByID: inputsByID) }
        if preferences.hideCompletedArcs {
            list = list.filter { $0.status != .completed }
        }
        if !query.isEmpty {
            list = list.filter { summary in
                summary.arc.name.lowercased().contains(query) ||
                summary.arc.note.lowercased().contains(query)
            }
        }

        return list.sorted { lhs, rhs in
            switch preferences.sortOrder {
            case .pinnedThenProgress:
                if lhs.arc.isPinned != rhs.arc.isPinned { return lhs.arc.isPinned }
                if statusRank(lhs.status) != statusRank(rhs.status) {
                    return statusRank(lhs.status) < statusRank(rhs.status)
                }
                return lhs.arc.name.localizedCaseInsensitiveCompare(rhs.arc.name) == .orderedAscending
            case .nameAscending:
                return lhs.arc.name.localizedCaseInsensitiveCompare(rhs.arc.name) == .orderedAscending
            case .remainingTimeAscending:
                if lhs.remainingSeconds != rhs.remainingSeconds {
                    return lhs.remainingSeconds < rhs.remainingSeconds
                }
                return lhs.arc.name.localizedCaseInsensitiveCompare(rhs.arc.name) == .orderedAscending
            case .recentlyUpdated:
                if lhs.arc.updatedAt != rhs.arc.updatedAt {
                    return lhs.arc.updatedAt > rhs.arc.updatedAt
                }
                return lhs.arc.name.localizedCaseInsensitiveCompare(rhs.arc.name) == .orderedAscending
            }
        }
    }

    public static func detectMultiPartSuggestions(
        inputs: [SeriesTrackInput],
        existingArcs: [EpisodeSeriesArc]
    ) -> [SeriesAutoSuggestion] {
        let existingNames = Set(existingArcs.map { $0.name.lowercased() })
        let existingTrackSets = Set(existingArcs.map { Set($0.trackIDs) })

        var groups: [String: (baseName: String, showKey: String, showName: String, items: [(part: Int, trackID: UUID)])] = [:]

        for input in inputs where !input.isHidden {
            guard let parsed = parsePartTitle(input.title) else { continue }
            let groupKey = input.showKey + "::" + parsed.baseName.lowercased()
            if var entry = groups[groupKey] {
                entry.items.append((parsed.partNumber, input.trackID))
                groups[groupKey] = entry
            } else {
                groups[groupKey] = (parsed.baseName, input.showKey, input.showName, [(parsed.partNumber, input.trackID)])
            }
        }

        var suggestions: [SeriesAutoSuggestion] = []
        for (_, group) in groups where group.items.count >= 2 {
            let sortedIDs = group.items
                .sorted { lhs, rhs in
                    if lhs.part != rhs.part { return lhs.part < rhs.part }
                    return lhs.trackID.uuidString < rhs.trackID.uuidString
                }
                .map(\.trackID)
            let suggestedName = group.baseName
            if existingNames.contains(suggestedName.lowercased()) || existingTrackSets.contains(Set(sortedIDs)) {
                continue
            }
            suggestions.append(
                SeriesAutoSuggestion(
                    suggestedName: suggestedName,
                    showKey: group.showKey,
                    showName: group.showName,
                    trackIDs: sortedIDs
                )
            )
        }

        return suggestions.sorted { lhs, rhs in
            if lhs.trackIDs.count != rhs.trackIDs.count { return lhs.trackIDs.count > rhs.trackIDs.count }
            return lhs.suggestedName.localizedCaseInsensitiveCompare(rhs.suggestedName) == .orderedAscending
        }
    }

    public static func parsePartTitle(_ title: String) -> (baseName: String, partNumber: Int)? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let patterns = [
            "^(.*?)\\s*(?:[-:|–—]\\s*)?(?:Part|Pt\\.?|Episode|Ep\\.?)\\s*(\\d+)\\b.*$",
            "^(.*?)\\s*#(\\d+)\\b.*$",
            "^(.*?)\\s*\\((\\d+)\\s*/\\s*\\d+\\)\\s*$"
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
            guard let match = regex.firstMatch(in: trimmed, options: [], range: range),
                  match.numberOfRanges >= 3,
                  let baseRange = Range(match.range(at: 1), in: trimmed),
                  let numRange = Range(match.range(at: 2), in: trimmed),
                  let partNumber = Int(trimmed[numRange]) else {
                continue
            }
            let base = String(trimmed[baseRange])
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-:|–—")))
            if base.count >= 2 {
                return (base, partNumber)
            }
        }
        return nil
    }

    public static func formatDuration(_ seconds: TimeInterval) -> String {
        let safe = seconds.isFinite ? max(0, Int(seconds.rounded())) : 0
        let hours = safe / 3600
        let minutes = (safe % 3600) / 60
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        return "\(minutes)m"
    }

    public static func exportMarkdown(
        summaries: [SeriesProgressSummary],
        trackTitles: [UUID: String]
    ) -> String {
        var lines: [String] = []
        lines.append("# Episode Series & Arc Tracker")
        lines.append("")
        if summaries.isEmpty {
            lines.append("_No episode series tracked._")
            return lines.joined(separator: "\n")
        }
        for summary in summaries {
            let pinMarker = summary.arc.isPinned ? "[Pinned] " : ""
            lines.append("## \(pinMarker)\(summary.arc.name) — \(summary.completedEpisodes)/\(summary.totalEpisodes) (\(summary.completionPercent)%)")
            if !summary.arc.note.isEmpty {
                lines.append("_\(summary.arc.note)_")
            }
            lines.append("- Status: \(summary.status.displayName) | Remaining: \(formatDuration(summary.remainingSeconds))")
            for (index, id) in summary.arc.trackIDs.enumerated() {
                let title = trackTitles[id] ?? "Missing Episode"
                lines.append("  \(index + 1). \(title)")
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    private static func statusRank(_ status: SeriesArcStatus) -> Int {
        switch status {
        case .inProgress: return 0
        case .notStarted: return 1
        case .completed: return 2
        }
    }
}
