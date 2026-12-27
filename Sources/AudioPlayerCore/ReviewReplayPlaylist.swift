import Foundation

public enum ReviewReplayError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

public enum ReviewReplayStatus: String, Codable, CaseIterable, Sendable {
    case pending = "Not Played"
    case inProgress = "In Progress"
    case completed = "Completed"
    case skipped = "Skipped"
}

public struct ReviewReplayClip: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var title: String
    public var source: PodcastGlossarySource
    public var notes: String
    public var origin: String
    public var impact: Int?
    public var start: TimeInterval
    public var end: TimeInterval
    public var position: TimeInterval
    public var status: ReviewReplayStatus
    public var speed: Double?
    public var playCount: Int
    public var tags: [String]?

    public init(
        id: UUID = UUID(),
        title: String,
        source: PodcastGlossarySource,
        notes: String = "",
        origin: String = "Current Playback",
        impact: Int? = nil,
        start: TimeInterval,
        end: TimeInterval
    ) {
        self.id = id
        self.title = title
        self.source = source
        self.notes = notes
        self.origin = origin
        self.impact = impact
        self.start = start
        self.end = end
        position = start
        status = .pending
        speed = nil
        playCount = 0
    }

    public var duration: TimeInterval { end - start }

    public var progress: Double {
        if status == .completed { return 1 }
        guard duration > 0 else { return 0 }
        return min(1, max(0, (position - start) / duration))
    }

    public mutating func resetProgress() {
        position = start
        status = .pending
    }

    public func validate() throws {
        try source.validate()
        guard !PodcastGlossaryText.clean(title).isEmpty, title.count <= 300 else {
            throw ReviewReplayError.invalid("Enter a clip title of 1 to 300 characters")
        }
        guard notes.count <= 10_000, origin.count <= 300 else {
            throw ReviewReplayError.invalid("The clip notes are too long")
        }
        guard start.isFinite, end.isFinite, position.isFinite,
              start >= 0, end <= 1_000_000, end > start,
              position >= start, position <= end else {
            throw ReviewReplayError.invalid("The clip end must be after its start, and the position must be inside the clip")
        }
        if let impact, !(1...5).contains(impact) {
            throw ReviewReplayError.invalid("Choose an impact rating from 1 to 5")
        }
        if let speed, !ReviewReplayOptions.validSpeed(speed) {
            throw ReviewReplayError.invalid("Choose a playback speed from 0.5x to 2x")
        }
        guard playCount >= 0 else {
            throw ReviewReplayError.invalid("The clip playback count is invalid")
        }
        if let tags {
            _ = try ReviewClipTags.normalized(tags)
        }
    }
}

public enum ReviewReplayOrder: String, Codable, CaseIterable, Identifiable, Sendable {
    case impact = "Highest Impact First"
    case episode = "Episode and Time"
    case original = "Review Order"

    public var id: String { rawValue }
}

public struct ReviewReplayOptions: Codable, Equatable, Sendable {
    public var before: TimeInterval = 10
    public var after: TimeInterval = 50
    public var minimumImpact = 4
    public var includeActions = false
    public var mergeOverlapping = true
    public var order: ReviewReplayOrder = .impact
    public var maximumMinutes = 0

    public init() {}

    public static func validSpeed(_ value: Double) -> Bool {
        value.isFinite && value >= 0.5 && value <= 2
    }

    public func validate() throws {
        guard before.isFinite, after.isFinite, before >= 0, before <= 600,
              after >= 1, after <= 1_800 else {
            throw ReviewReplayError.invalid("Use 0 to 600 seconds before and 1 to 1,800 seconds after each moment")
        }
        guard (1...5).contains(minimumImpact) else {
            throw ReviewReplayError.invalid("Choose a minimum impact from 1 to 5")
        }
        guard (0...600).contains(maximumMinutes) else {
            throw ReviewReplayError.invalid("Choose a listening limit from 0 to 600 minutes")
        }
    }
}

public struct ReviewReplayPlaylist: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var title: String
    public var clips: [ReviewReplayClip]
    public var currentClipID: UUID?
    public var speed: Double?
    public var repetitions = 1
    public var repeatsPlaylist = false
    public var skipUnavailable = true
    public let createdAt: Date

    public init(id: UUID = UUID(), title: String, clips: [ReviewReplayClip] = [], createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.clips = clips
        self.createdAt = createdAt
        currentClipID = clips.first?.id
    }

    public var currentIndex: Int? {
        guard let currentClipID else { return nil }
        return clips.firstIndex(where: { $0.id == currentClipID })
    }

    public var currentClip: ReviewReplayClip? {
        currentIndex.map { clips[$0] }
    }

    public var duration: TimeInterval {
        clips.reduce(0) { $0 + $1.duration }
    }

    public var completedCount: Int {
        clips.filter { $0.status == .completed }.count
    }

    public var isFinished: Bool {
        !clips.isEmpty && clips.allSatisfy { $0.status == .completed || $0.status == .skipped }
    }

    public var progress: Double {
        guard duration > 0 else { return 0 }
        let elapsed = clips.reduce(0.0) { total, clip in
            if clip.status == .completed || clip.status == .skipped { return total + clip.duration }
            return total + clip.duration * clip.progress
        }
        return min(1, max(0, elapsed / duration))
    }

    public func effectiveSpeed(for clip: ReviewReplayClip, defaultSpeed: Double = 1) -> Double {
        clip.speed ?? speed ?? defaultSpeed
    }

    public func remainingListeningTime(defaultSpeed: Double = 1) -> TimeInterval {
        clips.reduce(0.0) { total, clip in
            if clip.status == .completed || clip.status == .skipped { return total }
            let current = max(0, clip.end - clip.position)
            return total + (current + clip.duration * Double(repetitions - 1)) / effectiveSpeed(for: clip, defaultSpeed: defaultSpeed)
        }
    }

    public mutating func resetProgress() {
        for index in clips.indices { clips[index].resetProgress() }
        currentClipID = clips.first?.id
    }

    public mutating func move(from offsets: IndexSet, to destination: Int) throws {
        guard destination >= 0, destination <= clips.count,
              offsets.allSatisfy({ clips.indices.contains($0) }) else {
            throw ReviewReplayError.invalid("Choose a valid position for the clip")
        }
        let moving = offsets.map { clips[$0] }
        let insertion = destination - offsets.filter { $0 < destination }.count
        var remaining = clips.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        remaining.insert(contentsOf: moving, at: insertion)
        clips = remaining
    }

    public mutating func sort(by order: ReviewReplayOrder) {
        clips = ReviewReplayBuilder.sorted(clips, by: order)
    }

    @discardableResult
    public mutating func append(_ incoming: [ReviewReplayClip]) -> Int {
        var added = 0
        for clip in incoming {
            let duplicate = clips.contains {
                $0.source.trackID == clip.source.trackID && $0.start == clip.start && $0.end == clip.end
            }
            if !duplicate {
                clips.append(clip)
                added += 1
            }
        }
        if currentClipID == nil { currentClipID = clips.first?.id }
        return added
    }

    public mutating func remove(at index: Int) throws {
        guard clips.indices.contains(index) else {
            throw ReviewReplayError.invalid("This clip is no longer in the playlist")
        }
        let removed = clips.remove(at: index)
        if currentClipID == removed.id {
            if index < clips.count {
                currentClipID = clips[index].id
            } else {
                currentClipID = clips.last?.id
            }
        }
    }

    public func validate() throws {
        guard !PodcastGlossaryText.clean(title).isEmpty, title.count <= 200 else {
            throw ReviewReplayError.invalid("Enter a playlist name of 1 to 200 characters")
        }
        guard clips.count <= 500, Set(clips.map(\.id)).count == clips.count else {
            throw ReviewReplayError.invalid("A review playlist can contain up to 500 different clips")
        }
        for clip in clips { try clip.validate() }
        if let currentClipID {
            guard clips.contains(where: { $0.id == currentClipID }) else {
                throw ReviewReplayError.invalid("The saved playback position refers to a missing clip")
            }
        } else if !clips.isEmpty {
            throw ReviewReplayError.invalid("The saved playlist has no current clip")
        }
        if let speed, !ReviewReplayOptions.validSpeed(speed) {
            throw ReviewReplayError.invalid("Choose a playback speed from 0.5x to 2x")
        }
        guard (1...5).contains(repetitions), createdAt.timeIntervalSince1970.isFinite else {
            throw ReviewReplayError.invalid("The playlist playback settings are invalid")
        }
    }

    public func markdown() -> String {
        func inline(_ text: String) -> String {
            PodcastGlossaryText.markdown(text.components(separatedBy: .newlines).joined(separator: " "))
        }
        var lines = ["# \(inline(title))", ""]
        lines.append("Clips: \(clips.count)")
        lines.append("Duration: \(PodcastGlossaryText.timestamp(duration))")
        lines.append("Completed: \(completedCount) of \(clips.count)")
        if let speed {
            lines.append("Playback speed: \(ReviewReplayTime.speed(speed))")
        } else {
            lines.append("Playback speed: Main player speed")
        }
        if repetitions > 1 { lines.append("Plays per clip: \(repetitions)") }
        lines.append("")
        for (index, clip) in clips.enumerated() {
            let check = clip.status == .completed ? "x" : " "
            lines.append("## \(index + 1). \(inline(clip.title))")
            lines.append("")
            lines.append("- [\(check)] \(clip.status.rawValue)")
            var episode = clip.source.episodeTitle
            if !clip.source.show.isEmpty { episode += ", \(clip.source.show)" }
            lines.append("- Episode: \(inline(episode))")
            lines.append("- Time: \(ReviewReplayTime.format(clip.start)) to \(ReviewReplayTime.format(clip.end))")
            lines.append("- Source: \(inline(clip.origin))")
            if let impact = clip.impact { lines.append("- Impact: \(impact)/5") }
            if let speed = clip.speed { lines.append("- Speed: \(ReviewReplayTime.speed(speed))") }
            lines.append("- Times played: \(clip.playCount)")
            if !PodcastGlossaryText.clean(clip.notes).isEmpty {
                lines.append("")
                for note in clip.notes.components(separatedBy: .newlines) {
                    lines.append("> \(PodcastGlossaryText.markdown(note))")
                }
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}

public enum ReviewReplayTime {
    public static func format(_ value: TimeInterval) -> String {
        guard value.isFinite, value >= 0, value <= 1_000_000 else { return "0:00" }
        let milliseconds = Int((value * 1_000).rounded())
        let whole = milliseconds / 1_000
        let fraction = milliseconds % 1_000
        let base = PodcastGlossaryText.timestamp(Double(whole))
        guard fraction > 0 else { return base }
        var suffix = String(format: "%03d", fraction)
        while suffix.last == "0" { suffix.removeLast() }
        return base + "." + suffix
    }

    public static func speed(_ value: Double) -> String {
        var text = String(format: "%.2f", value)
        while text.last == "0" { text.removeLast() }
        if text.last == "." { text.removeLast() }
        return text + "x"
    }
}

public struct ReviewReplayMoment: Equatable, Sendable {
    public var title: String
    public var source: PodcastGlossarySource
    public var notes: String
    public var origin: String
    public var impact: Int?
    public var isAction: Bool

    public init(title: String, source: PodcastGlossarySource, notes: String, origin: String, impact: Int?, isAction: Bool = false) {
        self.title = title
        self.source = source
        self.notes = notes
        self.origin = origin
        self.impact = impact
        self.isAction = isAction
    }
}

public struct ReviewReplayBuild: Equatable, Sendable {
    public var clips: [ReviewReplayClip] = []
    public var unavailable = 0
    public var merged = 0
    public var excludedByLimit = 0

    public init() {}
}

public enum ReviewReplayBuilder {
    public static func moments(month: ReviewMonth, snapshot: MonthlyReviewSnapshot) -> [ReviewReplayMoment] {
        var result: [ReviewReplayMoment] = []
        let origin = "Monthly Review, \(month.title)"
        for episode in snapshot.episodes {
            for item in episode.reflections {
                let reflection = item.reflection
                var notes = reflection.reflection
                let next = PodcastGlossaryText.clean(reflection.nextStep)
                if !next.isEmpty { notes += "\nNext step: \(next)" }
                result.append(ReviewReplayMoment(
                    title: title(from: reflection.reflection, fallback: reflection.source.episodeTitle),
                    source: reflection.source,
                    notes: notes,
                    origin: origin,
                    impact: reflection.impact
                ))
            }
        }
        result += actionMoments(snapshot.completed + snapshot.carriedOver, origin: origin)
        return result
    }

    public static func moments(week: ReviewWeek, state: WeeklyReviewState, actions: [PodcastActionItem]) -> [ReviewReplayMoment] {
        let origin = "Weekly Review, \(week.title)"
        var result: [ReviewReplayMoment] = state.review(for: week).reflections.map { reflection in
            var notes = reflection.reflection
            let next = PodcastGlossaryText.clean(reflection.nextStep)
            if !next.isEmpty { notes += "\nNext step: \(next)" }
            return ReviewReplayMoment(
                title: title(from: reflection.reflection, fallback: reflection.source.episodeTitle),
                source: reflection.source,
                notes: notes,
                origin: origin,
                impact: reflection.impact
            )
        }
        let snapshot = state.snapshot(for: week, actions: actions)
        result += actionMoments(snapshot.completed + snapshot.carriedOver, origin: origin)
        return result
    }

    private static func actionMoments(_ entries: [WeeklyReviewEntry], origin: String) -> [ReviewReplayMoment] {
        entries.map {
            ReviewReplayMoment(
                title: title(from: $0.title, fallback: $0.source.episodeTitle),
                source: $0.source,
                notes: $0.completionNote,
                origin: origin,
                impact: nil,
                isAction: true
            )
        }
    }

    public static func title(from text: String, fallback: String) -> String {
        let first = text.components(separatedBy: .newlines)
            .map { PodcastGlossaryText.clean($0) }
            .first(where: { !$0.isEmpty }) ?? ""
        let value = first.isEmpty ? PodcastGlossaryText.clean(fallback) : first
        if value.isEmpty { return "Review Clip" }
        if value.count <= 100 { return value }
        return String(value.prefix(99)) + "…"
    }

    public static func clip(
        from moment: ReviewReplayMoment,
        track: AudioTrack,
        options: ReviewReplayOptions
    ) throws -> ReviewReplayClip {
        try options.validate()
        try moment.source.validate()
        guard track.id == moment.source.trackID else {
            throw ReviewReplayError.invalid("This moment belongs to another episode")
        }
        var start = max(0, moment.source.timestamp - options.before)
        var end = min(1_000_000, moment.source.timestamp + options.after)
        if track.duration > 0 {
            guard moment.source.timestamp <= track.duration else {
                throw ReviewReplayError.invalid("This moment is beyond the end of the episode")
            }
            end = min(end, track.duration)
            if start >= end {
                start = max(0, end - max(1, options.before + options.after))
            }
        }
        let clip = ReviewReplayClip(
            title: title(from: moment.title, fallback: track.title),
            source: moment.source,
            notes: String(moment.notes.prefix(10_000)),
            origin: String(moment.origin.prefix(300)),
            impact: moment.impact,
            start: start,
            end: end
        )
        try clip.validate()
        return clip
    }

    public static func build(
        moments: [ReviewReplayMoment],
        tracks: [AudioTrack],
        options: ReviewReplayOptions
    ) throws -> ReviewReplayBuild {
        try options.validate()
        var library: [UUID: AudioTrack] = [:]
        for track in tracks where library[track.id] == nil { library[track.id] = track }
        var result = ReviewReplayBuild()
        var clips: [ReviewReplayClip] = []
        for moment in moments {
            if moment.isAction {
                guard options.includeActions else { continue }
            } else {
                guard (moment.impact ?? 0) >= options.minimumImpact else { continue }
            }
            guard let track = library[moment.source.trackID],
                  let value = try? clip(from: moment, track: track, options: options) else {
                result.unavailable += 1
                continue
            }
            clips.append(value)
        }
        clips = sorted(clips, by: options.order)
        if options.mergeOverlapping {
            var merged: [ReviewReplayClip] = []
            for clip in clips {
                if let index = merged.firstIndex(where: {
                    $0.source.trackID == clip.source.trackID &&
                    $0.start <= clip.end && clip.start <= $0.end
                }) {
                    merged[index].start = min(merged[index].start, clip.start)
                    merged[index].end = max(merged[index].end, clip.end)
                    merged[index].position = merged[index].start
                    if !clip.notes.isEmpty && !merged[index].notes.components(separatedBy: "\n\n").contains(clip.notes) {
                        let separator = merged[index].notes.isEmpty ? "" : "\n\n"
                        merged[index].notes = String((merged[index].notes + separator + clip.notes).prefix(10_000))
                    }
                    if let impact = clip.impact, impact > (merged[index].impact ?? 0) {
                        merged[index].impact = impact
                        merged[index].title = clip.title
                        merged[index].source = clip.source
                    }
                    result.merged += 1
                } else {
                    merged.append(clip)
                }
            }
            clips = merged
        }
        var total: TimeInterval = 0
        for clip in clips {
            let exceedsTime = options.maximumMinutes > 0 && total + clip.duration > Double(options.maximumMinutes * 60)
            if exceedsTime || result.clips.count >= 500 {
                result.excludedByLimit += 1
                continue
            }
            result.clips.append(clip)
            total += clip.duration
        }
        return result
    }

    public static func sorted(_ clips: [ReviewReplayClip], by order: ReviewReplayOrder) -> [ReviewReplayClip] {
        guard order != .original else { return clips }
        return clips.enumerated().sorted { left, right in
            let a = left.element
            let b = right.element
            switch order {
            case .impact:
                if (a.impact ?? 0) != (b.impact ?? 0) { return (a.impact ?? 0) > (b.impact ?? 0) }
            case .episode:
                if a.source.trackID != b.source.trackID {
                    let comparison = a.source.episodeTitle.localizedCaseInsensitiveCompare(b.source.episodeTitle)
                    if comparison != .orderedSame { return comparison == .orderedAscending }
                    return a.source.trackID.uuidString < b.source.trackID.uuidString
                }
                if a.start != b.start { return a.start < b.start }
            case .original:
                break
            }
            return left.offset < right.offset
        }.map(\.element)
    }
}

public struct ReviewReplayState: StudyPersistedState {
    public var playlists: [ReviewReplayPlaylist] = []
    public var selectedID: UUID?
    public var options = ReviewReplayOptions()
    public var recallRecords: [ReviewRecallRecord]?
    public var insights: ReviewInsightsState?
    public var memoryCues: ReviewMemoryCueState?
    public var smartCollections: [ReviewSmartCollection]?
    public var smartCollectionSnapshots: [ReviewSmartCollectionSnapshot]?
    public var studySessionPreferences: ReviewStudySessionPreferences?
    public var noteTemplates: [ReviewNoteTemplate]?
    public var auditPreferences: ReviewAuditPreferences?
    public var digestProfiles: [ReviewDigestProfile]?
    public var autoTagRules: [ReviewAutoTagRule]?

    public var segmentPresets: [ReviewSegmentPreset]?

    public var clipArchive: ReviewClipArchiveState?

    public var relinking: ReviewRelinkState?

    public init() {}

    public var selectedIndex: Int? {
        guard let selectedID else { return nil }
        return playlists.firstIndex(where: { $0.id == selectedID })
    }

    public var selected: ReviewReplayPlaylist? {
        selectedIndex.map { playlists[$0] }
    }

    public func validate() throws {
        try options.validate()
        try validateRecall()
        try insights?.validate()
        try memoryCues?.validate()
        try validateSmartCollections()
        try validateSmartCollectionSnapshots()
        try studySessionPreferences?.validate()
        try validateNoteTemplates()
        try auditPreferences?.validate()
        try validateDigestProfiles()
        try validateAutoTagRules()
        try validateSegmentPresets()
        try validateClipArchive()
        try validateRelinking()
        guard playlists.count <= 100, Set(playlists.map(\.id)).count == playlists.count else {
            throw ReviewReplayError.invalid("You can save up to 100 different review playlists")
        }
        for playlist in playlists { try playlist.validate() }
        if let selectedID {
            guard playlists.contains(where: { $0.id == selectedID }) else {
                throw ReviewReplayError.invalid("The selected review playlist is missing")
            }
        } else if !playlists.isEmpty {
            throw ReviewReplayError.invalid("The saved review playlists have no selection")
        }
    }
}
