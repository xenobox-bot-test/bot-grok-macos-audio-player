import Foundation

public enum SharedChapterPreviewLength: String, Codable, CaseIterable, Identifiable, Sendable {
    case fifteenSeconds
    case thirtySeconds
    case oneMinute
    case entireChapter

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .fifteenSeconds: return "15 Seconds"
        case .thirtySeconds: return "30 Seconds"
        case .oneMinute: return "1 Minute"
        case .entireChapter: return "Entire Chapter"
        }
    }

    public func endTime(start: TimeInterval, chapterEnd: TimeInterval) -> TimeInterval {
        switch self {
        case .fifteenSeconds: return min(chapterEnd, start + 15)
        case .thirtySeconds: return min(chapterEnd, start + 30)
        case .oneMinute: return min(chapterEnd, start + 60)
        case .entireChapter: return chapterEnd
        }
    }
}

public struct SharedChapterBannerGroup: Codable, Equatable, Sendable {
    public var pendingID: UUID
    public var selected: [Int] = []
    public var held: [Int] = []
    public var previewed: [Int] = []

    public init(pendingID: UUID) {
        self.pendingID = pendingID
    }

    public var isEmpty: Bool {
        selected.isEmpty && held.isEmpty && previewed.isEmpty
    }
}

public struct SharedChapterBannerState: StudyPersistedState {
    public var groups: [SharedChapterBannerGroup] = []
    public var previewLength: SharedChapterPreviewLength = .thirtySeconds
    public var addToEnd = false
    public var resumeMainPlayback = true

    public init() {}

    public func group(_ id: UUID) -> SharedChapterBannerGroup {
        groups.first { $0.pendingID == id } ?? SharedChapterBannerGroup(pendingID: id)
    }

    public mutating func setGroup(_ group: SharedChapterBannerGroup) {
        var value = group
        value.selected = Array(Set(value.selected)).sorted()
        value.held = Array(Set(value.held)).sorted()
        value.previewed = Array(Set(value.previewed)).sorted()
        groups.removeAll { $0.pendingID == group.pendingID }
        if !value.isEmpty {
            groups.append(value)
        }
    }

    public mutating func prune(using pending: [PendingChapterPlaylistImport]) {
        var kept: [SharedChapterBannerGroup] = []
        for group in groups {
            guard let item = pending.first(where: { $0.id == group.pendingID }) else { continue }
            let remaining = Set(item.pendingChapters)
            var value = group
            value.selected = value.selected.filter { remaining.contains($0) }
            value.held = value.held.filter { remaining.contains($0) }
            value.previewed = value.previewed.filter { remaining.contains($0) }
            if !value.isEmpty { kept.append(value) }
        }
        groups = kept
    }

    public func validate() throws {
        guard Set(groups.map { $0.pendingID }).count == groups.count else {
            throw ChapterPlaylistError.invalid("The saved shared chapter choices contain duplicates")
        }
        for group in groups {
            for values in [group.selected, group.held, group.previewed] {
                guard values.allSatisfy({ $0 >= 0 }), Set(values).count == values.count else {
                    throw ChapterPlaylistError.invalid("The saved shared chapter choices are invalid")
                }
            }
            guard Set(group.selected).isDisjoint(with: Set(group.held)) else {
                throw ChapterPlaylistError.invalid("A held shared chapter cannot also be selected")
            }
        }
    }
}

public struct SharedChapterBannerRow: Identifiable, Equatable, Sendable {
    public let id: Int
    public let title: String
    public let episodeTitle: String
    public let entry: ChapterPlaylistEntry?
    public let message: String
    public let selected: Bool
    public let held: Bool
    public let previewed: Bool
    public let duplicate: Bool

    public init(
        id: Int,
        title: String,
        episodeTitle: String,
        entry: ChapterPlaylistEntry?,
        message: String,
        selected: Bool,
        held: Bool,
        previewed: Bool,
        duplicate: Bool
    ) {
        self.id = id
        self.title = title
        self.episodeTitle = episodeTitle
        self.entry = entry
        self.message = message
        self.selected = selected
        self.held = held
        self.previewed = previewed
        self.duplicate = duplicate
    }

    public var isReady: Bool { entry != nil }
}

public enum SharedChapterBannerDestination: Equatable, Hashable, Sendable {
    case original
    case existing(UUID)
    case newPlaylist(String)
}

public extension PendingChapterPlaylistImport {
    func bannerPlan(
        library: [ChapterPlaylistLocalEpisode],
        chapters: Set<Int>? = nil
    ) -> SharedChapterImportPlan {
        var choices: [Int: SharedChapterChoice] = [:]
        if let chapters {
            for chapter in shared.chapters where !chapters.contains(chapter.id) {
                var choice = SharedChapterChoice()
                choice.skipped = true
                choices[chapter.id] = choice
            }
        }
        return plan(library: library, matches: automaticMatches(in: library), choices: choices)
    }

    func bannerRows(
        library: [ChapterPlaylistLocalEpisode],
        destination: ChapterPlaylist?,
        group: SharedChapterBannerGroup
    ) -> [SharedChapterBannerRow] {
        let current = bannerPlan(library: library)
        return pendingChapters.compactMap { index in
            guard let chapter = shared.chapters.first(where: { $0.id == index }),
                  let resolution = current.resolutions.first(where: { $0.id == index }) else {
                return nil
            }
            let entry = resolution.entry
            let episode = shared.episodes.first { $0.id == chapter.episode }
            let local = entry.flatMap { value in library.first { $0.id == value.trackID } }
            let duplicate = entry.map { value in
                destination?.entries.contains {
                    $0.trackID == value.trackID
                        && abs($0.startTime - value.startTime) < 0.01
                        && abs($0.endTime - value.endTime) < 0.01
                } ?? false
            } ?? false
            return SharedChapterBannerRow(
                id: index,
                title: chapter.title,
                episodeTitle: local?.displayTitle ?? episode?.title ?? "",
                entry: entry,
                message: entry == nil ? resolution.message : "",
                selected: group.selected.contains(index),
                held: group.held.contains(index),
                previewed: group.previewed.contains(index),
                duplicate: duplicate
            )
        }
    }
}

public func sharedChapterEntriesMatch(_ left: ChapterPlaylistEntry?, _ right: ChapterPlaylistEntry?) -> Bool {
    switch (left, right) {
    case (nil, nil):
        return true
    case (let a?, let b?):
        return a.trackID == b.trackID && a.chapterID == b.chapterID
            && a.title == b.title && a.episodeTitle == b.episodeTitle
            && a.startTime == b.startTime && a.endTime == b.endTime
            && a.chapterStart == b.chapterStart && a.chapterEnd == b.chapterEnd
            && a.playbackRate == b.playbackRate
    default:
        return false
    }
}
