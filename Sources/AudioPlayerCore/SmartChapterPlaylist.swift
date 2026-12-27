import Foundation

public struct SmartChapterKey: Codable, Hashable, Identifiable, Sendable {
    public var trackID: UUID
    public var chapterID: UUID

    public init(trackID: UUID, chapterID: UUID) {
        self.trackID = trackID
        self.chapterID = chapterID
    }

    public var id: String { trackID.uuidString + ":" + chapterID.uuidString }
}

public struct SmartChapterItem: Identifiable, Codable, Equatable, Sendable {
    public var key: SmartChapterKey
    public var title: String
    public var episodeTitle: String
    public var artist: String
    public var show: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var order: Int
    public var coverage: Double
    public var completed: Bool
    public var noteCount: Int
    public var openQuestionCount: Int
    public var tags: [String]

    public var id: SmartChapterKey { key }
    public var duration: TimeInterval { max(0, end - start) }

    public init(key: SmartChapterKey, title: String, episodeTitle: String, artist: String = "", show: String = "", start: TimeInterval, end: TimeInterval, order: Int = 0, coverage: Double = 0, completed: Bool = false, noteCount: Int = 0, openQuestionCount: Int = 0, tags: [String] = []) {
        self.key = key
        self.title = title
        self.episodeTitle = episodeTitle
        self.artist = artist
        self.show = show
        self.start = start
        self.end = end
        self.order = order
        self.coverage = coverage
        self.completed = completed
        self.noteCount = noteCount
        self.openQuestionCount = openQuestionCount
        self.tags = tags
    }

    public func makeEntry() -> ChapterPlaylistEntry {
        ChapterPlaylistEntry(trackID: key.trackID, chapterID: key.chapterID, title: title, episodeTitle: episodeTitle, startTime: start, endTime: end)
    }
}

public enum SmartChapterConditionKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case titleContains
    case titleExcludes
    case episodeContains
    case showContains
    case shorterThan
    case longerThan
    case unheard
    case inProgress
    case completed
    case hasNotes
    case noNotes
    case openQuestions
    case hasTag

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .titleContains: return "Chapter title contains"
        case .titleExcludes: return "Chapter title does not contain"
        case .episodeContains: return "Episode title contains"
        case .showContains: return "Show or host contains"
        case .shorterThan: return "Chapter is at most (minutes)"
        case .longerThan: return "Chapter is at least (minutes)"
        case .unheard: return "Chapter is unheard"
        case .inProgress: return "Chapter is partly heard"
        case .completed: return "Chapter is completed"
        case .hasNotes: return "Chapter has notes"
        case .noNotes: return "Chapter has no notes"
        case .openQuestions: return "Chapter has open questions"
        case .hasTag: return "Chapter note has tag"
        }
    }

    public var usesText: Bool {
        switch self {
        case .titleContains, .titleExcludes, .episodeContains, .showContains, .hasTag: return true
        default: return false
        }
    }

    public var usesMinutes: Bool { self == .shorterThan || self == .longerThan }
    public var usesListening: Bool { self == .unheard || self == .inProgress || self == .completed }
    public var usesNotes: Bool { self == .hasNotes || self == .noNotes || self == .openQuestions || self == .hasTag }
}

public struct SmartChapterCondition: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var kind: SmartChapterConditionKind
    public var text: String
    public var minutes: Double

    public init(id: UUID = UUID(), kind: SmartChapterConditionKind = .unheard, text: String = "", minutes: Double = 10) {
        self.id = id
        self.kind = kind
        self.text = text
        self.minutes = minutes
    }

    public func validate() throws {
        if kind.usesText {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, value.count <= 200 else {
                throw ChapterPlaylistError.invalid("Enter between 1 and 200 characters for \(kind.title.lowercased())")
            }
        }
        if kind.usesMinutes {
            guard minutes.isFinite, minutes > 0, minutes <= 1_440 else {
                throw ChapterPlaylistError.invalid("Enter a chapter length greater than 0 and up to 1,440 minutes")
            }
        }
    }

    public func matches(_ item: SmartChapterItem) -> Bool {
        let alternatives = text.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let terms = alternatives.isEmpty ? [text.trimmingCharacters(in: .whitespacesAndNewlines)] : alternatives
        func contains(_ values: [String]) -> Bool {
            terms.contains { term in
                values.contains { SmartChapterPlaylist.contains($0, term) }
            }
        }
        switch kind {
        case .titleContains: return contains([item.title])
        case .titleExcludes: return !contains([item.title])
        case .episodeContains: return contains([item.episodeTitle])
        case .showContains: return contains([item.show, item.artist])
        case .shorterThan: return item.duration <= minutes * 60
        case .longerThan: return item.duration >= minutes * 60
        case .unheard: return !item.completed && item.coverage <= 0
        case .inProgress: return !item.completed && item.coverage > 0
        case .completed: return item.completed
        case .hasNotes: return item.noteCount > 0
        case .noNotes: return item.noteCount == 0
        case .openQuestions: return item.openQuestionCount > 0
        case .hasTag:
            return terms.contains { term in
                item.tags.contains { SmartChapterPlaylist.fold($0) == SmartChapterPlaylist.fold(term) }
            }
        }
    }
}

public enum SmartChapterSort: String, Codable, CaseIterable, Identifiable, Sendable {
    case library
    case title
    case shortest
    case longest
    case leastHeard
    case mostNotes

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .library: return "Library Order"
        case .title: return "Chapter Title"
        case .shortest: return "Shortest First"
        case .longest: return "Longest First"
        case .leastHeard: return "Least Heard First"
        case .mostNotes: return "Most Notes First"
        }
    }
}

public struct SmartChapterPlaylist: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var name: String = ""
    public var conditions: [SmartChapterCondition] = []
    public var matchAll = true
    public var sort: SmartChapterSort = .library
    public var maximumChapters = 50
    public var maximumMinutes = 0
    public var maximumPerEpisode = 0
    public var includeMusic = false
    public var automaticRefresh = true
    public var pinned: [SmartChapterKey] = []
    public var excluded: [SmartChapterKey] = []
    public var items: [SmartChapterItem] = []
    public var refreshedAt: Date?
    public var lastAdded = 0
    public var lastRemoved = 0
    public var playbackPlaylistID: UUID?

    public init(name: String = "") {
        self.name = name
    }

    public var duration: TimeInterval { items.reduce(0) { $0 + $1.duration } }

    public func validate() throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 120 else {
            throw ChapterPlaylistError.invalid("Enter a smart playlist name of 1 to 120 characters")
        }
        guard conditions.count <= 20 else {
            throw ChapterPlaylistError.invalid("Use no more than 20 conditions")
        }
        guard Set(conditions.map { $0.id }).count == conditions.count else {
            throw ChapterPlaylistError.invalid("The smart playlist contains duplicate conditions")
        }
        for condition in conditions { try condition.validate() }
        guard (1...500).contains(maximumChapters),
              (0...1_440).contains(maximumMinutes),
              (0...500).contains(maximumPerEpisode) else {
            throw ChapterPlaylistError.invalid("Choose 1 to 500 chapters, up to 1,440 minutes, and up to 500 chapters per episode")
        }
        let pinnedSet = Set(pinned)
        let excludedSet = Set(excluded)
        guard pinnedSet.count == pinned.count, excludedSet.count == excluded.count,
              pinnedSet.isDisjoint(with: excludedSet) else {
            throw ChapterPlaylistError.invalid("A chapter cannot be both pinned and excluded")
        }
        guard Set(items.map { $0.key }).count == items.count else {
            throw ChapterPlaylistError.invalid("The smart playlist contains duplicate chapters")
        }
        for item in items {
            guard item.start.isFinite, item.end.isFinite, item.start >= 0,
                  item.end - item.start >= ChapterPlaylistEntry.minimumLength,
                  item.coverage.isFinite, item.coverage >= 0, item.coverage <= 1 else {
                throw ChapterPlaylistError.invalid("The smart playlist contains an invalid chapter")
            }
        }
    }

    public func matches(_ item: SmartChapterItem) -> Bool {
        if conditions.isEmpty { return true }
        if matchAll { return conditions.allSatisfy { $0.matches(item) } }
        return conditions.contains { $0.matches(item) }
    }

    public func evaluate(_ catalog: [SmartChapterItem]) -> [SmartChapterItem] {
        let excludedSet = Set(excluded)
        var byKey: [SmartChapterKey: SmartChapterItem] = [:]
        for item in catalog where byKey[item.key] == nil {
            if item.start.isFinite, item.end.isFinite, item.start >= 0,
               item.end - item.start >= ChapterPlaylistEntry.minimumLength {
                byKey[item.key] = item
            }
        }
        let pinnedSet = Set(pinned)
        var ordered: [SmartChapterItem] = pinned.compactMap { byKey[$0] }
        let matching = catalog.filter { item in
            !pinnedSet.contains(item.key) && !excludedSet.contains(item.key)
                && byKey[item.key] == item && matches(item)
        }
        ordered.append(contentsOf: matching.sorted(by: precedes))

        var result: [SmartChapterItem] = []
        var seen = Set<SmartChapterKey>()
        var perEpisode: [UUID: Int] = [:]
        var total: TimeInterval = 0
        for item in ordered {
            guard !excludedSet.contains(item.key), seen.insert(item.key).inserted else { continue }
            if result.count >= maximumChapters { break }
            let count = perEpisode[item.key.trackID, default: 0]
            if maximumPerEpisode > 0 && count >= maximumPerEpisode { continue }
            if maximumMinutes > 0 && total + item.duration > Double(maximumMinutes) * 60 { continue }
            result.append(item)
            perEpisode[item.key.trackID] = count + 1
            total += item.duration
        }
        return result
    }

    private func precedes(_ lhs: SmartChapterItem, _ rhs: SmartChapterItem) -> Bool {
        switch sort {
        case .library: break
        case .title:
            let comparison = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
            if comparison != .orderedSame { return comparison == .orderedAscending }
        case .shortest:
            if lhs.duration != rhs.duration { return lhs.duration < rhs.duration }
        case .longest:
            if lhs.duration != rhs.duration { return lhs.duration > rhs.duration }
        case .leastHeard:
            if lhs.coverage != rhs.coverage { return lhs.coverage < rhs.coverage }
        case .mostNotes:
            if lhs.noteCount != rhs.noteCount { return lhs.noteCount > rhs.noteCount }
        }
        if lhs.order != rhs.order { return lhs.order < rhs.order }
        return lhs.key.id < rhs.key.id
    }

    public mutating func apply(_ next: [SmartChapterItem], at date: Date, force: Bool = false) {
        let before = Set(items.map { $0.key })
        let after = Set(next.map { $0.key })
        let changed = items != next
        if changed || refreshedAt == nil {
            lastAdded = after.subtracting(before).count
            lastRemoved = before.subtracting(after).count
        } else if force {
            lastAdded = 0
            lastRemoved = 0
        }
        items = next
        if changed || force || refreshedAt == nil {
            refreshedAt = date
        }
    }

    public static func fold(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    public static func contains(_ text: String, _ term: String) -> Bool {
        fold(text).contains(fold(term))
    }

    public static func noteBelongs(_ note: ChapterNotebookNote, to candidate: ChapterPlaylistCandidate) -> Bool {
        guard note.trackID == candidate.chapter.trackID else { return false }
        if let chapterID = note.chapterID {
            return chapterID == candidate.chapter.id
        }
        guard let position = note.position, let end = candidate.endTime else { return false }
        return position >= candidate.chapter.startTime && position < end
    }

    public static func coverage(records: [ChapterListeningRecord], candidate: ChapterPlaylistCandidate) -> Double {
        guard let end = candidate.endTime, end > candidate.chapter.startTime else { return 0 }
        let start = candidate.chapter.startTime
        var intervals: [ChapterListeningInterval] = []
        for record in records where record.trackID == candidate.chapter.trackID {
            for interval in record.intervals {
                let lower = max(start, interval.start)
                let upper = min(end, interval.end)
                if upper > lower {
                    intervals.append(ChapterListeningInterval(start: lower, end: upper))
                }
            }
        }
        let covered = ChapterListeningInterval.merged(intervals).reduce(0) { $0 + ($1.end - $1.start) }
        return min(1, max(0, covered / (end - start)))
    }
}

public struct SmartChapterPlaylistState: StudyPersistedState {
    public var playlists: [SmartChapterPlaylist] = []
    public var selectedID: UUID?

    public init() {}

    public var selected: SmartChapterPlaylist? {
        playlists.first { $0.id == selectedID } ?? playlists.first
    }

    public func validate() throws {
        var ids = Set<UUID>()
        var names = Set<String>()
        for playlist in playlists {
            try playlist.validate()
            guard ids.insert(playlist.id).inserted,
                  names.insert(SmartChapterPlaylist.fold(playlist.name)).inserted else {
                throw ChapterPlaylistError.invalid("Each smart chapter playlist needs a unique name")
            }
        }
        guard playlists.count <= 100 else {
            throw ChapterPlaylistError.invalid("You can save up to 100 smart chapter playlists")
        }
    }
}
