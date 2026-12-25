import Foundation

public struct EpisodeNumber: Equatable, Hashable, Sendable {
    public var season: Int?
    public var episode: Int

    public init(season: Int?, episode: Int) {
        self.season = season
        self.episode = episode
    }

    public var label: String {
        if let season {
            return "S\(season) E\(episode)"
        }
        return "E\(episode)"
    }
}

public enum EpisodeNumberParser {
    private static let seasonEpisodePatterns = [
        "(?i)\\bS(\\d{1,3})\\s*[.\\-_ ]?\\s*E(?:P)?\\s*(\\d{1,4})\\b",
        "(?i)\\bseason\\s*(\\d{1,3})\\s*[,:\\-]?\\s*(?:episode|ep)\\.?\\s*(\\d{1,4})\\b",
        "(?i)\\b(\\d{1,3})x(\\d{1,4})\\b"
    ]

    private static let episodeOnlyPatterns = [
        "(?i)\\b(?:episode|ep)\\.?\\s*#?\\s*(\\d{1,4})\\b",
        "#\\s*(\\d{1,4})\\b",
        "^\\s*(\\d{1,4})\\s*[-–—:.)]\\s*\\S"
    ]

    public static func parse(_ title: String) -> EpisodeNumber? {
        for pattern in seasonEpisodePatterns {
            if let groups = firstMatch(pattern, in: title), groups.count == 2,
               let season = Int(groups[0]), let episode = Int(groups[1]) {
                return EpisodeNumber(season: season, episode: episode)
            }
        }
        for pattern in episodeOnlyPatterns {
            if let groups = firstMatch(pattern, in: title), let first = groups.first,
               let episode = Int(first) {
                if first.count == 4, (1900...2099).contains(episode) {
                    continue
                }
                return EpisodeNumber(season: nil, episode: episode)
            }
        }
        return nil
    }

    private static func firstMatch(_ pattern: String, in title: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(title.startIndex..<title.endIndex, in: title)
        guard let match = regex.firstMatch(in: title, range: range) else { return nil }
        var groups: [String] = []
        for index in 1..<match.numberOfRanges {
            guard let groupRange = Range(match.range(at: index), in: title) else { return nil }
            groups.append(String(title[groupRange]))
        }
        return groups
    }
}

public enum BingeScope: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case unfinished
    case unplayedOnly
    case allEpisodes

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .unfinished: return "Unfinished"
        case .unplayedOnly: return "Unplayed Only"
        case .allEpisodes: return "All Episodes"
        }
    }

    public func includes(_ status: ListeningStatus) -> Bool {
        switch self {
        case .unfinished: return status != .played
        case .unplayedOnly: return status == .unplayed
        case .allEpisodes: return true
        }
    }
}

public enum BingeOrder: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case seriesOrder
    case newestFirst
    case libraryOrder

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .seriesOrder: return "Series Order"
        case .newestFirst: return "Newest First"
        case .libraryOrder: return "Library Order"
        }
    }
}

public struct BingeShowEdit: Codable, Equatable, Hashable, Sendable {
    public var showKey: String
    public var excludedTrackIDs: [UUID]
    public var manualOrderTrackIDs: [UUID]

    public init(showKey: String, excludedTrackIDs: [UUID] = [], manualOrderTrackIDs: [UUID] = []) {
        self.showKey = showKey
        self.excludedTrackIDs = BingeShowEditLog.deduplicated(excludedTrackIDs)
        self.manualOrderTrackIDs = BingeShowEditLog.deduplicated(manualOrderTrackIDs)
    }

    public var isEmpty: Bool {
        excludedTrackIDs.isEmpty && manualOrderTrackIDs.isEmpty
    }

    private enum CodingKeys: String, CodingKey {
        case showKey
        case excludedTrackIDs
        case manualOrderTrackIDs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        showKey = ((try? container.decodeIfPresent(String.self, forKey: .showKey)) ?? nil) ?? ""
        excludedTrackIDs = BingeShowEditLog.deduplicated(((try? container.decodeIfPresent([UUID].self, forKey: .excludedTrackIDs)) ?? nil) ?? [])
        manualOrderTrackIDs = BingeShowEditLog.deduplicated(((try? container.decodeIfPresent([UUID].self, forKey: .manualOrderTrackIDs)) ?? nil) ?? [])
    }
}

public enum BingeShowEditLog {
    public static func deduplicated(_ ids: [UUID]) -> [UUID] {
        var seen = Set<UUID>()
        return ids.filter { seen.insert($0).inserted }
    }

    public static func normalized(_ edits: [BingeShowEdit]) -> [BingeShowEdit] {
        var order: [String] = []
        var merged: [String: BingeShowEdit] = [:]
        for edit in edits where !edit.showKey.isEmpty {
            if var existing = merged[edit.showKey] {
                existing.excludedTrackIDs = deduplicated(existing.excludedTrackIDs + edit.excludedTrackIDs)
                existing.manualOrderTrackIDs = deduplicated(existing.manualOrderTrackIDs + edit.manualOrderTrackIDs)
                merged[edit.showKey] = existing
            } else {
                order.append(edit.showKey)
                merged[edit.showKey] = edit
            }
        }
        return order.compactMap { merged[$0] }.filter { !$0.isEmpty }
    }

    public static func edit(for showKey: String, in edits: [BingeShowEdit]) -> BingeShowEdit {
        edits.first(where: { $0.showKey == showKey }) ?? BingeShowEdit(showKey: showKey)
    }

    public static func replacing(_ edit: BingeShowEdit, in edits: [BingeShowEdit]) -> [BingeShowEdit] {
        var result = edits.filter { $0.showKey != edit.showKey }
        if !edit.isEmpty {
            result.append(edit)
        }
        return normalized(result)
    }
}

public struct BingeBuilderPreferences: Codable, Equatable, Hashable, Sendable {
    public var scope: BingeScope
    public var order: BingeOrder
    public var episodeLimit: Int
    public var selectedShowKey: String?
    public var showEdits: [BingeShowEdit]

    public static let standard = BingeBuilderPreferences(scope: .unfinished, order: .seriesOrder, episodeLimit: 0, selectedShowKey: nil)

    public init(scope: BingeScope = .unfinished, order: BingeOrder = .seriesOrder, episodeLimit: Int = 0, selectedShowKey: String? = nil, showEdits: [BingeShowEdit] = []) {
        self.scope = scope
        self.order = order
        self.episodeLimit = BingeQueueBuilder.sanitizedLimit(episodeLimit)
        self.selectedShowKey = selectedShowKey
        self.showEdits = BingeShowEditLog.normalized(showEdits)
    }

    private enum CodingKeys: String, CodingKey {
        case scope
        case order
        case episodeLimit
        case selectedShowKey
        case showEdits
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let scopeRaw = ((try? container.decodeIfPresent(String.self, forKey: .scope)) ?? nil) ?? ""
        let orderRaw = ((try? container.decodeIfPresent(String.self, forKey: .order)) ?? nil) ?? ""
        scope = BingeScope(rawValue: scopeRaw) ?? .unfinished
        order = BingeOrder(rawValue: orderRaw) ?? .seriesOrder
        episodeLimit = BingeQueueBuilder.sanitizedLimit(((try? container.decodeIfPresent(Int.self, forKey: .episodeLimit)) ?? nil) ?? 0)
        selectedShowKey = (try? container.decodeIfPresent(String.self, forKey: .selectedShowKey)) ?? nil
        showEdits = BingeShowEditLog.normalized(((try? container.decodeIfPresent([BingeShowEdit].self, forKey: .showEdits)) ?? nil) ?? [])
    }
}

public struct BingeEpisodeInput: Equatable, Sendable {
    public var trackID: UUID
    public var title: String
    public var showKey: String
    public var showName: String
    public var duration: TimeInterval
    public var resumePosition: TimeInterval
    public var status: ListeningStatus
    public var libraryIndex: Int

    public init(
        trackID: UUID,
        title: String,
        showKey: String,
        showName: String,
        duration: TimeInterval,
        resumePosition: TimeInterval,
        status: ListeningStatus,
        libraryIndex: Int
    ) {
        self.trackID = trackID
        self.title = title
        self.showKey = showKey
        self.showName = showName
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.resumePosition = resumePosition.isFinite ? max(0, resumePosition) : 0
        self.status = status
        self.libraryIndex = libraryIndex
    }
}

public struct BingeShowSummary: Identifiable, Equatable, Sendable {
    public var showKey: String
    public var showName: String
    public var episodeCount: Int
    public var unfinishedCount: Int

    public var id: String { showKey }

    public var menuTitle: String {
        "\(showName) (\(unfinishedCount) unfinished)"
    }
}

public struct BingeEpisode: Identifiable, Equatable, Sendable {
    public var trackID: UUID
    public var title: String
    public var number: EpisodeNumber?
    public var status: ListeningStatus
    public var duration: TimeInterval
    public var remainingSeconds: TimeInterval
    public var seriesPosition: Int

    public var id: UUID { trackID }

    public var numberLabel: String {
        number?.label ?? "–"
    }
}

public struct BingeSeasonGap: Equatable, Sendable, Identifiable {
    public var season: Int?
    public var missingEpisodes: [Int]

    public var id: String { season.map { "season-\($0)" } ?? "no-season" }
}

public struct BingeShowProgress: Equatable, Sendable {
    public var episodeCount: Int
    public var playedCount: Int
    public var inProgressCount: Int
    public var remainingSeconds: TimeInterval

    public init(episodeCount: Int, playedCount: Int, inProgressCount: Int, remainingSeconds: TimeInterval) {
        self.episodeCount = episodeCount
        self.playedCount = playedCount
        self.inProgressCount = inProgressCount
        self.remainingSeconds = remainingSeconds
    }

    public var fraction: Double {
        guard episodeCount > 0 else { return 0 }
        return min(1, max(0, Double(playedCount) / Double(episodeCount)))
    }

    public var percent: Int {
        Int((fraction * 100).rounded())
    }

    public var isComplete: Bool {
        episodeCount > 0 && playedCount == episodeCount
    }
}

public struct BingePlan: Equatable, Sendable {
    public var shows: [BingeShowSummary]
    public var selectedShowKey: String?
    public var selectedShowName: String?
    public var startChoices: [BingeEpisode]
    public var startFromTrackID: UUID?
    public var episodes: [BingeEpisode]
    public var matchingCountBeforeLimit: Int
    public var totalRemainingSeconds: TimeInterval
    public var gaps: [BingeSeasonGap]
    public var numberedEpisodeCount: Int
    public var excludedEpisodes: [BingeEpisode]
    public var usesManualOrder: Bool
    public var progress: BingeShowProgress

    public var isEmpty: Bool { episodes.isEmpty }
}

public enum BingeQueueBuilder {
    public static let limitChoices = [0, 3, 5, 10, 20]
    public static let maximumLimit = 500

    public static func sanitizedLimit(_ limit: Int) -> Int {
        guard limit > 0 else { return 0 }
        return min(limit, maximumLimit)
    }

    public static func limitTitle(_ limit: Int) -> String {
        limit <= 0 ? "No Limit" : "Next \(limit)"
    }

    public static func shows(from inputs: [BingeEpisodeInput]) -> [BingeShowSummary] {
        var order: [String] = []
        var names: [String: String] = [:]
        var counts: [String: Int] = [:]
        var unfinished: [String: Int] = [:]
        for input in inputs {
            if counts[input.showKey] == nil {
                order.append(input.showKey)
                names[input.showKey] = input.showName
            }
            counts[input.showKey, default: 0] += 1
            if input.status != .played {
                unfinished[input.showKey, default: 0] += 1
            }
        }
        let summaries = order.map { key in
            BingeShowSummary(
                showKey: key,
                showName: names[key] ?? key,
                episodeCount: counts[key] ?? 0,
                unfinishedCount: unfinished[key] ?? 0
            )
        }
        return summaries.sorted { lhs, rhs in
            if lhs.unfinishedCount != rhs.unfinishedCount {
                return lhs.unfinishedCount > rhs.unfinishedCount
            }
            return lhs.showName.localizedCaseInsensitiveCompare(rhs.showName) == .orderedAscending
        }
    }

    public static func seriesSorted(_ inputs: [BingeEpisodeInput]) -> [BingeEpisodeInput] {
        let numbered = inputs.map { ($0, EpisodeNumberParser.parse($0.title)) }
        return numbered.sorted { lhs, rhs in
            switch (lhs.1, rhs.1) {
            case let (l?, r?):
                let ls = l.season ?? 0
                let rs = r.season ?? 0
                if ls != rs { return ls < rs }
                if l.episode != r.episode { return l.episode < r.episode }
                return lhs.0.libraryIndex < rhs.0.libraryIndex
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                return lhs.0.libraryIndex < rhs.0.libraryIndex
            }
        }.map(\.0)
    }

    public static func ordered(_ inputs: [BingeEpisodeInput], by order: BingeOrder) -> [BingeEpisodeInput] {
        switch order {
        case .seriesOrder:
            return seriesSorted(inputs)
        case .newestFirst:
            let series = seriesSorted(inputs)
            let numbered = series.filter { EpisodeNumberParser.parse($0.title) != nil }
            let unnumbered = series.filter { EpisodeNumberParser.parse($0.title) == nil }
            return numbered.reversed() + unnumbered
        case .libraryOrder:
            return inputs.sorted { $0.libraryIndex < $1.libraryIndex }
        }
    }

    public static func remainingSeconds(for input: BingeEpisodeInput) -> TimeInterval {
        guard input.status != .played else { return 0 }
        guard input.status == .inProgress else { return input.duration }
        let remaining = input.duration - min(input.resumePosition, input.duration)
        return max(0, remaining)
    }

    public static func gaps(in showInputs: [BingeEpisodeInput]) -> [BingeSeasonGap] {
        var bySeason: [Int: Set<Int>] = [:]
        var seasonKeys: [Int?] = []
        var noSeason: Set<Int> = []
        var sawNoSeason = false
        for input in showInputs {
            guard let number = EpisodeNumberParser.parse(input.title) else { continue }
            if let season = number.season {
                if bySeason[season] == nil { seasonKeys.append(season) }
                bySeason[season, default: []].insert(number.episode)
            } else {
                sawNoSeason = true
                noSeason.insert(number.episode)
            }
        }
        var result: [BingeSeasonGap] = []
        if sawNoSeason, let gap = gap(season: nil, episodes: noSeason) {
            result.append(gap)
        }
        for season in seasonKeys.compactMap({ $0 }).sorted() {
            if let gap = gap(season: season, episodes: bySeason[season] ?? []) {
                result.append(gap)
            }
        }
        return result
    }

    private static func gap(season: Int?, episodes: Set<Int>) -> BingeSeasonGap? {
        guard let lowest = episodes.min(), let highest = episodes.max(), highest > lowest else { return nil }
        let missing = (lowest...highest).filter { !episodes.contains($0) }
        guard !missing.isEmpty else { return nil }
        return BingeSeasonGap(season: season, missingEpisodes: missing)
    }

    public static func applyManualOrder(_ inputs: [BingeEpisodeInput], manualOrder: [UUID]) -> [BingeEpisodeInput] {
        guard !manualOrder.isEmpty else { return inputs }
        var ranks: [UUID: Int] = [:]
        for (index, id) in manualOrder.enumerated() where ranks[id] == nil {
            ranks[id] = index
        }
        let known = inputs.filter { ranks[$0.trackID] != nil }.sorted { (ranks[$0.trackID] ?? 0) < (ranks[$1.trackID] ?? 0) }
        let unknown = inputs.filter { ranks[$0.trackID] == nil }
        return known + unknown
    }

    public static func progress(in showInputs: [BingeEpisodeInput]) -> BingeShowProgress {
        BingeShowProgress(
            episodeCount: showInputs.count,
            playedCount: showInputs.filter { $0.status == .played }.count,
            inProgressCount: showInputs.filter { $0.status == .inProgress }.count,
            remainingSeconds: showInputs.reduce(0) { $0 + remainingSeconds(for: $1) }
        )
    }

    public static func buildPlan(
        inputs: [BingeEpisodeInput],
        preferences: BingeBuilderPreferences,
        startFromTrackID: UUID?
    ) -> BingePlan {
        let showList = shows(from: inputs)
        let selectedKey: String?
        if let wanted = preferences.selectedShowKey, showList.contains(where: { $0.showKey == wanted }) {
            selectedKey = wanted
        } else {
            selectedKey = showList.first?.showKey
        }
        guard let selectedKey, let show = showList.first(where: { $0.showKey == selectedKey }) else {
            return BingePlan(
                shows: showList,
                selectedShowKey: nil,
                selectedShowName: nil,
                startChoices: [],
                startFromTrackID: nil,
                episodes: [],
                matchingCountBeforeLimit: 0,
                totalRemainingSeconds: 0,
                gaps: [],
                numberedEpisodeCount: 0,
                excludedEpisodes: [],
                usesManualOrder: false,
                progress: BingeShowProgress(episodeCount: 0, playedCount: 0, inProgressCount: 0, remainingSeconds: 0)
            )
        }
        let showInputs = inputs.filter { $0.showKey == selectedKey }
        let series = seriesSorted(showInputs)
        var positions: [UUID: Int] = [:]
        for (index, input) in series.enumerated() {
            positions[input.trackID] = index
        }
        let startChoices = series.map { episode(from: $0, position: positions[$0.trackID] ?? 0) }
        let validStart = startFromTrackID.flatMap { positions[$0] != nil ? $0 : nil }
        let startPosition = validStart.flatMap { positions[$0] } ?? Int.min

        let edit = BingeShowEditLog.edit(for: selectedKey, in: preferences.showEdits)
        let excludedIDs = Set(edit.excludedTrackIDs)
        let eligible = showInputs.filter { input in
            preferences.scope.includes(input.status) && (positions[input.trackID] ?? 0) >= startPosition
        }
        let kept = eligible.filter { !excludedIDs.contains($0.trackID) }
        let orderedEligible = applyManualOrder(ordered(kept, by: preferences.order), manualOrder: edit.manualOrderTrackIDs)
        let limit = sanitizedLimit(preferences.episodeLimit)
        let limited = limit > 0 ? Array(orderedEligible.prefix(limit)) : orderedEligible
        let episodes = limited.map { episode(from: $0, position: positions[$0.trackID] ?? 0) }
        let excludedEpisodes = seriesSorted(showInputs.filter { excludedIDs.contains($0.trackID) })
            .map { episode(from: $0, position: positions[$0.trackID] ?? 0) }
        return BingePlan(
            shows: showList,
            selectedShowKey: selectedKey,
            selectedShowName: show.showName,
            startChoices: startChoices,
            startFromTrackID: validStart,
            episodes: episodes,
            matchingCountBeforeLimit: orderedEligible.count,
            totalRemainingSeconds: episodes.reduce(0) { $0 + $1.remainingSeconds },
            gaps: gaps(in: showInputs),
            numberedEpisodeCount: showInputs.filter { EpisodeNumberParser.parse($0.title) != nil }.count,
            excludedEpisodes: excludedEpisodes,
            usesManualOrder: !edit.manualOrderTrackIDs.isEmpty,
            progress: progress(in: showInputs)
        )
    }

    private static func episode(from input: BingeEpisodeInput, position: Int) -> BingeEpisode {
        BingeEpisode(
            trackID: input.trackID,
            title: input.title,
            number: EpisodeNumberParser.parse(input.title),
            status: input.status,
            duration: input.duration,
            remainingSeconds: remainingSeconds(for: input),
            seriesPosition: position
        )
    }

    public static func formatDuration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 1 else { return "0 min" }
        let totalMinutes = Int((seconds / 60).rounded())
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 {
            return minutes > 0 ? "\(hours) hr \(minutes) min" : "\(hours) hr"
        }
        if totalMinutes > 0 {
            return "\(totalMinutes) min"
        }
        return "under 1 min"
    }

    public static func gapText(_ gaps: [BingeSeasonGap]) -> String? {
        guard !gaps.isEmpty else { return nil }
        let parts = gaps.map { gap -> String in
            let numbers = gap.missingEpisodes.map(String.init).joined(separator: ", ")
            if let season = gap.season {
                return "Season \(season): \(numbers)"
            }
            return numbers
        }
        return "Missing episodes " + parts.joined(separator: "; ")
    }

    public static func progressText(_ progress: BingeShowProgress) -> String {
        guard progress.episodeCount > 0 else { return "No episodes in this show" }
        let word = progress.episodeCount == 1 ? "episode" : "episodes"
        var text = "\(progress.playedCount) of \(progress.episodeCount) \(word) played (\(progress.percent)%)"
        if progress.inProgressCount > 0 {
            text += ", \(progress.inProgressCount) in progress"
        }
        if progress.isComplete {
            text += ", show complete"
        } else {
            text += ", \(formatDuration(progress.remainingSeconds)) left in the show"
        }
        return text
    }

    public static func exportText(for plan: BingePlan, order: BingeOrder) -> String {
        guard let showName = plan.selectedShowName, !plan.episodes.isEmpty else { return "" }
        let orderLabel = plan.usesManualOrder ? "Custom Order" : order.title
        var lines = ["Binge: \(showName) (\(orderLabel))"]
        for (index, episode) in plan.episodes.enumerated() {
            lines.append("\(index + 1). [\(episode.numberLabel)] \(episode.title), \(episode.status.title), \(formatDuration(episode.remainingSeconds)) left")
        }
        lines.append("Total left: \(formatDuration(plan.totalRemainingSeconds))")
        if let gaps = gapText(plan.gaps) {
            lines.append(gaps)
        }
        if !plan.excludedEpisodes.isEmpty {
            lines.append("Excluded: " + plan.excludedEpisodes.map(\.title).joined(separator: ", "))
        }
        lines.append("Progress: \(progressText(plan.progress))")
        return lines.joined(separator: "\n")
    }
}
