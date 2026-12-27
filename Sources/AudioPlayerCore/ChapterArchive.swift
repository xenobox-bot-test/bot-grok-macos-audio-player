import AVFoundation
import Foundation

public enum ChapterArchiveReason: String, Codable, CaseIterable, Identifiable, Sendable {
    case completed
    case old
    case duplicate
    case broken

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .completed: return "Completed"
        case .old: return "Old Episodes"
        case .duplicate: return "Duplicates"
        case .broken: return "Missing or Damaged Files"
        }
    }
}

public struct ChapterArchiveRules: Codable, Equatable, Sendable {
    public var includeCompleted = true
    public var includeOld = false
    public var includeDuplicates = true
    public var includeBroken = true
    public var completedAfterDays = 7
    public var oldAfterDays = 90
    public var keepLatestPerShow = 0
    public var protectFavorites = true
    public var protectOpenQuestions = true
    public var protectAnnotated = false
    public var protectInProgress = true
    public var removeFromPlaylists = true
    public var scanOnOpen = true

    public init() {}

    public func validate() throws {
        guard (0...3650).contains(completedAfterDays),
              (1...3650).contains(oldAfterDays),
              (0...1000).contains(keepLatestPerShow) else {
            throw ChapterPlaylistError.invalid("Use 0 to 3,650 days for completed episodes, 1 to 3,650 days for old episodes, and keep 0 to 1,000 episodes per show")
        }
    }
}

public struct ChapterArchiveShowRule: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var keepAll: Bool
    public var completedAfterDays: Int
    public var oldAfterDays: Int

    public init(id: String, name: String, keepAll: Bool = false, completedAfterDays: Int = 7, oldAfterDays: Int = 90) {
        self.id = id
        self.name = name
        self.keepAll = keepAll
        self.completedAfterDays = completedAfterDays
        self.oldAfterDays = oldAfterDays
    }
}

public struct ChapterArchiveFileInfo: Equatable, Sendable {
    public var size: Int64
    public var modifiedAt: Date?
    public var fingerprint: String?
    public var problem: String?

    public init(size: Int64 = 0, modifiedAt: Date? = nil, fingerprint: String? = nil, problem: String? = nil) {
        self.size = size
        self.modifiedAt = modifiedAt
        self.fingerprint = fingerprint
        self.problem = problem
    }
}

public enum ChapterArchiveInspector {
    public static func inspect(_ url: URL) throws -> ChapterArchiveFileInfo {
        try Task.checkCancellation()
        do {
            let size = try AudioContentHasher.regularFileSize(url)
            let attributes = try FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path)
            let modified = attributes[.modificationDate] as? Date
            guard ["wav", "mp3", "m4a", "aac", "aif", "aiff", "caf", "flac"].contains(url.pathExtension.lowercased()) else {
                return ChapterArchiveFileInfo(size: size, modifiedAt: modified, problem: "Unsupported audio format")
            }
            guard size > 0 else {
                return ChapterArchiveFileInfo(size: size, modifiedAt: modified, problem: "The audio file is empty")
            }
            do {
                let file = try AVAudioFile(forReading: url)
                guard file.length > 0 else {
                    return ChapterArchiveFileInfo(size: size, modifiedAt: modified, problem: "The audio file contains no audio")
                }
            } catch {
                return ChapterArchiveFileInfo(size: size, modifiedAt: modified, problem: "The audio file cannot be decoded")
            }
            let fingerprint = try AudioContentHasher.fingerprint(of: url, isCancelled: { Task.isCancelled })
            return ChapterArchiveFileInfo(size: size, modifiedAt: modified, fingerprint: fingerprint.sha256)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return ChapterArchiveFileInfo(problem: error.localizedDescription)
        }
    }
}

public struct ChapterArchiveInput: Sendable {
    public var track: AudioTrack
    public var title: String
    public var completed: Bool
    public var inProgress: Bool
    public var favorite: Bool
    public var current: Bool
    public var hidden: Bool
    public var noteCount: Int
    public var bookmarkCount: Int
    public var openQuestions: Int
    public var lastListenedDay: String?
    public var firstSeen: Date
    public var file: ChapterArchiveFileInfo

    public init(track: AudioTrack, title: String, completed: Bool = false, inProgress: Bool = false, favorite: Bool = false, current: Bool = false, hidden: Bool = false, noteCount: Int = 0, bookmarkCount: Int = 0, openQuestions: Int = 0, lastListenedDay: String? = nil, firstSeen: Date, file: ChapterArchiveFileInfo = ChapterArchiveFileInfo()) {
        self.track = track
        self.title = title
        self.completed = completed
        self.inProgress = inProgress
        self.favorite = favorite
        self.current = current
        self.hidden = hidden
        self.noteCount = noteCount
        self.bookmarkCount = bookmarkCount
        self.openQuestions = openQuestions
        self.lastListenedDay = lastListenedDay
        self.firstSeen = firstSeen
        self.file = file
    }
}

public struct ChapterArchiveCandidate: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var url: URL
    public var title: String
    public var show: String
    public var reasons: [ChapterArchiveReason]
    public var protection: [String]
    public var details: [String]
    public var size: Int64
    public var noteCount: Int
    public var bookmarkCount: Int
    public var duplicateOf: UUID?

    public var isProtected: Bool { !protection.isEmpty }

    public init(id: UUID, url: URL, title: String, show: String, reasons: [ChapterArchiveReason], protection: [String], details: [String], size: Int64, noteCount: Int, bookmarkCount: Int, duplicateOf: UUID?) {
        self.id = id
        self.url = url
        self.title = title
        self.show = show
        self.reasons = reasons
        self.protection = protection
        self.details = details
        self.size = size
        self.noteCount = noteCount
        self.bookmarkCount = bookmarkCount
        self.duplicateOf = duplicateOf
    }
}

public struct ChapterArchivePlaylistEntry: Codable, Equatable, Sendable {
    public var playlistID: UUID
    public var playlistName: String
    public var index: Int
    public var entry: ChapterPlaylistEntry

    public init(playlistID: UUID, playlistName: String, index: Int, entry: ChapterPlaylistEntry) {
        self.playlistID = playlistID
        self.playlistName = playlistName
        self.index = index
        self.entry = entry
    }
}

public struct ChapterArchivedEpisode: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var show: String
    public var url: URL
    public var archivedAt: Date
    public var reasons: [ChapterArchiveReason]
    public var chapters: [Chapter]
    public var notes: [ChapterNotebookNote]
    public var bookmarks: [Bookmark]
    public var playlistEntries: [ChapterArchivePlaylistEntry]

    public func markdown() -> String {
        var lines = ["# " + title, "", "Show: " + show, ""]
        if !chapters.isEmpty {
            lines.append("## Chapters")
            lines.append("")
            for chapter in chapters {
                lines.append("- " + SharedChapterPlaylist.timestamp(chapter.startTime) + " " + chapter.title)
            }
            lines.append("")
        }
        if !notes.isEmpty {
            lines.append("## Notes")
            lines.append("")
            for note in notes {
                lines.append("- " + note.timeLabel + " " + note.text.replacingOccurrences(of: "\n", with: " "))
            }
            lines.append("")
        }
        if !bookmarks.isEmpty {
            lines.append("## Bookmarks")
            lines.append("")
            for bookmark in bookmarks {
                var line = "- " + SharedChapterPlaylist.timestamp(bookmark.time) + " " + bookmark.title
                if let note = bookmark.note, !note.isEmpty { line += ": " + note }
                lines.append(line)
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    public init(id: UUID, title: String, show: String, url: URL, archivedAt: Date, reasons: [ChapterArchiveReason], chapters: [Chapter], notes: [ChapterNotebookNote], bookmarks: [Bookmark], playlistEntries: [ChapterArchivePlaylistEntry]) {
        self.id = id
        self.title = title
        self.show = show
        self.url = url
        self.archivedAt = archivedAt
        self.reasons = reasons
        self.chapters = chapters
        self.notes = notes
        self.bookmarks = bookmarks
        self.playlistEntries = playlistEntries
    }
}

public struct ChapterArchiveHistory: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    public var trackIDs: [UUID]
    public var titles: [String]
    public var restoredIDs: [UUID]

    public var remainingIDs: [UUID] {
        trackIDs.filter { !restoredIDs.contains($0) }
    }

    public init(id: UUID, date: Date, trackIDs: [UUID], titles: [String], restoredIDs: [UUID]) {
        self.id = id
        self.date = date
        self.trackIDs = trackIDs
        self.titles = titles
        self.restoredIDs = restoredIDs
    }
}

public struct ChapterArchiveSeen: Codable, Equatable, Sendable {
    public var trackID: UUID
    public var date: Date

    public init(trackID: UUID, date: Date) {
        self.trackID = trackID
        self.date = date
    }
}

public struct ChapterArchiveState: StudyPersistedState {
    public var rules = ChapterArchiveRules()
    public var showRules: [ChapterArchiveShowRule] = []
    public var keptIDs: [UUID] = []
    public var archived: [ChapterArchivedEpisode] = []
    public var history: [ChapterArchiveHistory] = []
    public var seen: [ChapterArchiveSeen] = []

    public init() {}

    public func validate() throws {
        try rules.validate()
        guard Set(showRules.map { $0.id }).count == showRules.count,
              Set(keptIDs).count == keptIDs.count,
              Set(archived.map { $0.id }).count == archived.count,
              Set(history.map { $0.id }).count == history.count,
              Set(seen.map { $0.trackID }).count == seen.count else {
            throw ChapterPlaylistError.invalid("The saved episode archive contains duplicate records")
        }
        for rule in showRules {
            guard !rule.id.isEmpty,
                  (0...3650).contains(rule.completedAfterDays),
                  (1...3650).contains(rule.oldAfterDays) else {
                throw ChapterPlaylistError.invalid("A show retention rule has an invalid number of days")
            }
        }
        for item in history {
            guard Set(item.restoredIDs).isSubset(of: Set(item.trackIDs)),
                  item.trackIDs.count == item.titles.count else {
                throw ChapterPlaylistError.invalid("The saved archive history is invalid")
            }
        }
    }
}

public enum ChapterArchiveScanner {
    public static func evaluate(inputs: [ChapterArchiveInput], state: ChapterArchiveState, now: Date, calendar: Calendar = .current) -> [ChapterArchiveCandidate] {
        let rules = state.rules
        let kept = Set(state.keptIDs)
        let archived = Set(state.archived.map { $0.id })
        let showRules = Dictionary(state.showRules.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        func referenceDate(_ input: ChapterArchiveInput) -> Date {
            if let day = input.lastListenedDay {
                let parts = day.split(separator: "-").compactMap { Int($0) }
                if parts.count == 3,
                   let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) {
                    return date
                }
            }
            return input.file.modifiedAt ?? input.firstSeen
        }

        func age(_ date: Date) -> Int {
            let start = calendar.startOfDay(for: date)
            let end = calendar.startOfDay(for: now)
            return max(0, calendar.dateComponents([.day], from: start, to: end).day ?? 0)
        }

        let visible = inputs.filter { $0.track.kind == .podcast && !$0.hidden && !archived.contains($0.track.id) }

        var originals: [String: ChapterArchiveInput] = [:]
        var duplicates: [UUID: ChapterArchiveInput] = [:]
        let duplicateOrder = visible.enumerated().sorted { lhs, rhs in
            func priority(_ input: ChapterArchiveInput) -> Int {
                if input.current { return 0 }
                if input.favorite || kept.contains(input.track.id) { return 1 }
                if input.noteCount + input.bookmarkCount > 0 { return 2 }
                return 3
            }
            let a = priority(lhs.element)
            let b = priority(rhs.element)
            if a != b { return a < b }
            return lhs.offset < rhs.offset
        }
        for pair in duplicateOrder {
            let input = pair.element
            guard let fingerprint = input.file.fingerprint, input.file.problem == nil else { continue }
            let key = "\(input.file.size):\(fingerprint)"
            if let original = originals[key] {
                duplicates[input.track.id] = original
            } else {
                originals[key] = input
            }
        }

        var latest = Set<UUID>()
        if rules.keepLatestPerShow > 0 {
            let groups = Dictionary(grouping: visible, by: { ShowIdentity.key(for: $0.track) ?? "" })
            for group in groups.values {
                let sorted = group.enumerated().sorted { lhs, rhs in
                    let a = lhs.element.file.modifiedAt ?? lhs.element.firstSeen
                    let b = rhs.element.file.modifiedAt ?? rhs.element.firstSeen
                    if a != b { return a > b }
                    return lhs.offset < rhs.offset
                }
                for pair in sorted.prefix(rules.keepLatestPerShow) {
                    latest.insert(pair.element.track.id)
                }
            }
        }

        var result: [ChapterArchiveCandidate] = []
        for input in visible {
            let showKey = ShowIdentity.key(for: input.track)
            let showRule = showKey.flatMap { showRules[$0] }
            let completedDays = showRule?.completedAfterDays ?? rules.completedAfterDays
            let oldDays = showRule?.oldAfterDays ?? rules.oldAfterDays
            let days = age(referenceDate(input))
            var reasons: [ChapterArchiveReason] = []
            var details: [String] = []

            if rules.includeCompleted && input.completed && days >= completedDays {
                reasons.append(.completed)
                details.append("Completed, last activity \(days) days ago")
            }
            if rules.includeOld && days >= oldDays {
                reasons.append(.old)
                details.append("No activity for \(days) days")
            }
            if rules.includeDuplicates, let original = duplicates[input.track.id] {
                reasons.append(.duplicate)
                details.append("Same audio as " + original.title)
            }
            if rules.includeBroken, let problem = input.file.problem {
                reasons.append(.broken)
                details.append(problem)
            }
            guard !reasons.isEmpty else { continue }

            var protection: [String] = []
            if input.current { protection.append("Currently open in the player") }
            if kept.contains(input.track.id) { protection.append("Marked to keep") }
            if showRule?.keepAll == true { protection.append("Show is protected") }
            if rules.protectFavorites && input.favorite { protection.append("Favorite") }
            if rules.protectOpenQuestions && input.openQuestions > 0 { protection.append("Has open questions") }
            if rules.protectAnnotated && input.noteCount + input.bookmarkCount > 0 { protection.append("Has notes or bookmarks") }
            if rules.protectInProgress && input.inProgress { protection.append("Listening in progress") }
            if latest.contains(input.track.id) { protection.append("Among the latest episodes of this show") }

            result.append(ChapterArchiveCandidate(
                id: input.track.id,
                url: input.track.url,
                title: input.title,
                show: ShowIdentity.name(for: input.track) ?? "Unknown Show",
                reasons: reasons,
                protection: protection,
                details: details,
                size: input.file.size,
                noteCount: input.noteCount,
                bookmarkCount: input.bookmarkCount,
                duplicateOf: duplicates[input.track.id]?.track.id
            ))
        }
        return result
    }
}
