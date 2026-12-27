import Foundation

public enum ListeningRoutineActivity: String, Codable, CaseIterable, Identifiable, Sendable {
    case commute
    case workout
    case focus

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .commute: return "Commute"
        case .workout: return "Workout"
        case .focus: return "Focus"
        }
    }

    public var systemImage: String {
        switch self {
        case .commute: return "tram.fill"
        case .workout: return "figure.walk"
        case .focus: return "brain.head.profile"
        }
    }

    public var defaultSettings: ListeningRoutineSettings {
        var settings = ListeningRoutineSettings()
        settings.activity = self
        switch self {
        case .commute:
            settings.minutes = 25
            settings.rate = 1.25
            settings.priority = .shared
            settings.allowTrimming = true
        case .workout:
            settings.minutes = 45
            settings.rate = 1.5
            settings.priority = .unfinished
            settings.allowTrimming = true
        case .focus:
            settings.minutes = 60
            settings.rate = 1
            settings.priority = .smart
            settings.groupEpisodes = true
        }
        return settings
    }
}

public enum ListeningRoutinePriority: String, Codable, CaseIterable, Identifiable, Sendable {
    case unfinished
    case smart
    case shared
    case library
    case shortest

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .unfinished: return "Unfinished Chapters First"
        case .smart: return "Smart Playlist First"
        case .shared: return "Pending Shared Chapters First"
        case .library: return "Library Order"
        case .shortest: return "Shortest Chapters First"
        }
    }
}

public struct ListeningRoutineSettings: Codable, Equatable, Sendable {
    public var activity: ListeningRoutineActivity = .commute
    public var minutes: Double = 25
    public var rate: Float = 1
    public var breakSeconds: Double = 0
    public var priority: ListeningRoutinePriority = .unfinished
    public var smartPlaylistID: UUID? = nil
    public var onlySmartPlaylist = false
    public var includeCompleted = false
    public var includeMusic = false
    public var resumePartial = true
    public var allowTrimming = false
    public var groupEpisodes = false
    public var maximumPerEpisode = 0
    public var excludedWords = ""
    public var weekdays: [Int] = []

    public init() {}

    public var budget: TimeInterval { minutes * 60 }

    public func validate() throws {
        guard minutes.isFinite, minutes >= 1, minutes <= 600 else {
            throw ChapterPlaylistError.invalid("Choose a session length between 1 and 600 minutes")
        }
        guard rate.isFinite, rate >= PlaybackRate.minimum, rate <= PlaybackRate.maximum else {
            throw ChapterPlaylistError.invalid("Choose a playback speed between 0.5x and 2x")
        }
        guard breakSeconds.isFinite, breakSeconds >= 0, breakSeconds <= 300 else {
            throw ChapterPlaylistError.invalid("Choose a break between 0 and 300 seconds")
        }
        guard (0...100).contains(maximumPerEpisode) else {
            throw ChapterPlaylistError.invalid("Choose between 0 and 100 chapters per episode")
        }
        guard excludedWords.count <= 500 else {
            throw ChapterPlaylistError.invalid("Excluded words must be 500 characters or fewer")
        }
        guard Set(weekdays).count == weekdays.count, weekdays.allSatisfy({ (1...7).contains($0) }) else {
            throw ChapterPlaylistError.invalid("Choose valid days for this routine")
        }
        if onlySmartPlaylist && smartPlaylistID == nil {
            throw ChapterPlaylistError.invalid("Choose a smart playlist or allow chapters from the whole library")
        }
    }
}

public struct ListeningRoutineCandidate: Identifiable, Equatable, Sendable {
    public var item: SmartChapterItem
    public var resumeStart: TimeInterval
    public var isShared: Bool
    public var isSmart: Bool

    public var id: SmartChapterKey { item.key }

    public init(item: SmartChapterItem, resumeStart: TimeInterval? = nil, isShared: Bool = false, isSmart: Bool = false) {
        self.item = item
        self.resumeStart = resumeStart ?? item.start
        self.isShared = isShared
        self.isSmart = isSmart
    }
}

public struct ListeningRoutineItem: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var key: SmartChapterKey
    public var title: String
    public var episodeTitle: String
    public var show: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var chapterStart: TimeInterval
    public var chapterEnd: TimeInterval
    public var pinned = false
    public var isShared = false
    public var isSmart = false

    public init(candidate: ListeningRoutineCandidate, resume: Bool) {
        let item = candidate.item
        key = item.key
        title = item.title
        episodeTitle = item.episodeTitle
        show = item.show
        start = item.start
        if resume, !item.completed, candidate.resumeStart.isFinite,
           candidate.resumeStart >= item.start, item.end - candidate.resumeStart >= ChapterPlaylistEntry.minimumLength {
            start = candidate.resumeStart
        }
        end = item.end
        chapterStart = item.start
        chapterEnd = item.end
        isShared = candidate.isShared
        isSmart = candidate.isSmart
    }

    public var duration: TimeInterval { max(0, end - start) }
    public var isTrimmed: Bool { end < chapterEnd - 0.001 }

    public func entry(rate: Float) -> ChapterPlaylistEntry {
        var result = ChapterPlaylistEntry(
            id: id,
            trackID: key.trackID,
            chapterID: key.chapterID,
            title: title,
            episodeTitle: episodeTitle,
            startTime: chapterStart,
            endTime: chapterEnd
        )
        result.startTime = start
        result.endTime = end
        result.playbackRate = rate
        return result
    }
}

public struct ListeningRoutine: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var name: String
    public var settings: ListeningRoutineSettings
    public var items: [ListeningRoutineItem] = []
    public var excluded: [SmartChapterKey] = []
    public var notes = ""
    public var createdAt: Date = Date()
    public var updatedAt: Date = Date()
    public var lastPlayedAt: Date? = nil
    public var playCount = 0
    public var playbackPlaylistID: UUID? = nil

    public init(name: String, settings: ListeningRoutineSettings = ListeningRoutineSettings(), date: Date = Date()) {
        self.name = name
        self.settings = settings
        self.createdAt = date
        self.updatedAt = date
    }

    public var listeningDuration: TimeInterval {
        ListeningRoutineBuilder.duration(of: items, settings: settings)
    }

    public var remainingTime: TimeInterval {
        settings.budget - listeningDuration
    }

    public func isScheduled(on date: Date, calendar: Calendar = .current) -> Bool {
        settings.weekdays.contains(calendar.component(.weekday, from: date))
    }

    public func validate() throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 120 else {
            throw ChapterPlaylistError.invalid("Enter a routine name between 1 and 120 characters")
        }
        try settings.validate()
        guard items.count <= 500, notes.count <= 10_000, playCount >= 0 else {
            throw ChapterPlaylistError.invalid("This listening routine contains too much data or invalid history")
        }
        var ids = Set<UUID>()
        var keys = Set<SmartChapterKey>()
        for item in items {
            guard ids.insert(item.id).inserted, keys.insert(item.key).inserted,
                  item.start.isFinite, item.end.isFinite,
                  item.chapterStart.isFinite, item.chapterEnd.isFinite,
                  item.chapterStart >= 0, item.start >= item.chapterStart,
                  item.end <= item.chapterEnd,
                  item.end - item.start >= ChapterPlaylistEntry.minimumLength,
                  !item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ChapterPlaylistError.invalid("This listening routine contains an invalid or duplicate chapter")
            }
        }
    }
}

public enum ListeningRoutineBuilder {
    public static func duration(of items: [ListeningRoutineItem], settings: ListeningRoutineSettings) -> TimeInterval {
        let rate = Double(settings.rate.isFinite && settings.rate > 0 ? settings.rate : 1)
        let audio = items.reduce(0) { $0 + $1.duration } / rate
        return audio + Double(max(0, items.count - 1)) * settings.breakSeconds
    }

    public static func eligible(_ candidate: ListeningRoutineCandidate, settings: ListeningRoutineSettings, excluded: Set<SmartChapterKey>) -> Bool {
        let item = candidate.item
        guard item.start.isFinite, item.end.isFinite, item.start >= 0,
              item.end - item.start >= ChapterPlaylistEntry.minimumLength,
              !excluded.contains(item.key) else { return false }
        if !settings.includeCompleted && item.completed { return false }
        if settings.onlySmartPlaylist && !candidate.isSmart { return false }
        let words = settings.excludedWords.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return !words.contains { word in
            [item.title, item.episodeTitle, item.show, item.artist].contains {
                SmartChapterPlaylist.contains($0, word)
            }
        }
    }

    public static func prioritized(_ candidates: [ListeningRoutineCandidate], settings: ListeningRoutineSettings) -> [ListeningRoutineCandidate] {
        func score(_ candidate: ListeningRoutineCandidate) -> Int {
            switch settings.priority {
            case .unfinished:
                if candidate.item.completed { return 3 }
                if candidate.item.coverage > 0 { return 0 }
                if candidate.isShared { return 1 }
                return 2
            case .smart:
                if candidate.isSmart { return 0 }
                if candidate.isShared { return 1 }
                return candidate.item.completed ? 3 : 2
            case .shared:
                if candidate.isShared { return 0 }
                if candidate.isSmart { return 1 }
                return candidate.item.completed ? 3 : 2
            case .library, .shortest:
                return 0
            }
        }
        return candidates.enumerated().sorted { lhs, rhs in
            let left = score(lhs.element)
            let right = score(rhs.element)
            if left != right { return left < right }
            if settings.priority == .shortest, lhs.element.item.duration != rhs.element.item.duration {
                return lhs.element.item.duration < rhs.element.item.duration
            }
            if lhs.element.item.order != rhs.element.item.order {
                return lhs.element.item.order < rhs.element.item.order
            }
            return lhs.offset < rhs.offset
        }.map { $0.element }
    }

    public static func build(_ routine: ListeningRoutine, candidates: [ListeningRoutineCandidate]) throws -> ListeningRoutine {
        try routine.validate()
        let settings = routine.settings
        var result = routine
        var selected = routine.items.filter { $0.pinned }
        guard duration(of: selected, settings: settings) <= settings.budget + 0.001 else {
            throw ChapterPlaylistError.invalid("Pinned chapters are longer than this session. Unpin a chapter or increase the session length")
        }
        if settings.maximumPerEpisode > 0 {
            let counts = Dictionary(grouping: selected, by: { $0.key.trackID })
            if counts.values.contains(where: { $0.count > settings.maximumPerEpisode }) {
                throw ChapterPlaylistError.invalid("Pinned chapters exceed the limit for one episode")
            }
        }
        var used = Set(selected.map { $0.key })
        let excluded = Set(routine.excluded)
        let ordered = prioritized(candidates, settings: settings).filter {
            eligible($0, settings: settings, excluded: excluded)
        }

        func allowed(_ candidate: ListeningRoutineCandidate) -> Bool {
            guard !used.contains(candidate.id), selected.count < 500 else { return false }
            if settings.maximumPerEpisode > 0 {
                let count = selected.filter { $0.key.trackID == candidate.item.key.trackID }.count
                if count >= settings.maximumPerEpisode { return false }
            }
            return true
        }

        for candidate in ordered where allowed(candidate) {
            let item = ListeningRoutineItem(candidate: candidate, resume: settings.resumePartial)
            if duration(of: selected + [item], settings: settings) <= settings.budget + 0.001 {
                selected.append(item)
                used.insert(candidate.id)
            }
        }

        if settings.allowTrimming {
            for candidate in ordered where allowed(candidate) {
                let usedTime = duration(of: selected, settings: settings)
                let available = settings.budget - usedTime - (selected.isEmpty ? 0 : settings.breakSeconds)
                let audio = available * Double(settings.rate)
                guard audio >= min(30, candidate.item.duration), audio >= ChapterPlaylistEntry.minimumLength else { break }
                var item = ListeningRoutineItem(candidate: candidate, resume: settings.resumePartial)
                item.end = min(item.end, item.start + audio)
                if item.duration >= ChapterPlaylistEntry.minimumLength {
                    selected.append(item)
                    used.insert(candidate.id)
                    break
                }
            }
        }

        if settings.groupEpisodes {
            var groups: [UUID: [ListeningRoutineItem]] = [:]
            var order: [UUID] = []
            for item in selected {
                if groups[item.key.trackID] == nil { order.append(item.key.trackID) }
                groups[item.key.trackID, default: []].append(item)
            }
            selected = order.flatMap { id in
                (groups[id] ?? []).sorted { $0.start < $1.start }
            }
        }
        result.items = selected
        try result.validate()
        return result
    }

    public static func alternatives(for itemID: UUID, in routine: ListeningRoutine, candidates: [ListeningRoutineCandidate]) -> [ListeningRoutineItem] {
        guard let index = routine.items.firstIndex(where: { $0.id == itemID }),
              !routine.items[index].pinned else { return [] }
        let settings = routine.settings
        let used = Set(routine.items.map { $0.key })
        let excluded = Set(routine.excluded)
        var result: [ListeningRoutineItem] = []
        var seen = Set<SmartChapterKey>()
        for candidate in prioritized(candidates, settings: settings) {
            guard !used.contains(candidate.id), seen.insert(candidate.id).inserted,
                  eligible(candidate, settings: settings, excluded: excluded) else { continue }
            let item = ListeningRoutineItem(candidate: candidate, resume: settings.resumePartial)
            var trial = routine.items
            trial[index] = item
            guard duration(of: trial, settings: settings) <= settings.budget + 0.001 else { continue }
            if settings.maximumPerEpisode > 0,
               trial.filter({ $0.key.trackID == item.key.trackID }).count > settings.maximumPerEpisode {
                continue
            }
            result.append(item)
        }
        return result
    }
}

public struct ListeningRoutineState: StudyPersistedState {
    public var routines: [ListeningRoutine] = []
    public var selectedID: UUID?

    public init() {}

    public var selected: ListeningRoutine? {
        routines.first { $0.id == selectedID } ?? routines.first
    }

    public func validate() throws {
        guard routines.count <= 100 else {
            throw ChapterPlaylistError.invalid("You can save up to 100 listening routines")
        }
        var ids = Set<UUID>()
        var names = Set<String>()
        for routine in routines {
            try routine.validate()
            guard ids.insert(routine.id).inserted,
                  names.insert(SmartChapterPlaylist.fold(routine.name)).inserted else {
                throw ChapterPlaylistError.invalid("Each listening routine needs a unique name")
            }
        }
    }
}
