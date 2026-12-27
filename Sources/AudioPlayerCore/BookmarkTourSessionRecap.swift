import Foundation

public enum BookmarkTourRecapOutcome: String, Codable, Sendable {
    case completed
    case stopped
    case interrupted

    public var title: String {
        switch self {
        case .completed: return "Completed"
        case .stopped: return "Stopped"
        case .interrupted: return "Interrupted"
        }
    }
}

public enum BookmarkTourRecapPlayback: String, Codable, Sendable {
    case notPlayed
    case listening
    case played
    case skipped
    case interrupted

    public var title: String {
        switch self {
        case .notPlayed: return "Not played"
        case .listening: return "Listening"
        case .played: return "Played"
        case .skipped: return "Skipped"
        case .interrupted: return "Stopped early"
        }
    }
}

public struct BookmarkTourRecapStop: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID { bookmarkID }
    public var bookmarkID: UUID
    public var title: String
    public var episode: String
    public var bookmarkTime: TimeInterval
    public var planned: Bool
    public var playback: BookmarkTourRecapPlayback = .notPlayed
    public var listeningSeconds: TimeInterval = 0
    public var initialNote: String
    public var note: String
    public var initialBookmarkNote: String
    public var bookmarkNote: String
    public var initialStatus: BookmarkTourItemStatus
    public var status: BookmarkTourItemStatus
    public var initialListenAgain: Bool
    public var listenAgain: Bool
    public var autoplayStatus: BookmarkTourItemStatus? = nil
    public var autoplaySeconds: Int?
    public var pausedAtTime: TimeInterval? = nil
    public var remainingSeconds: TimeInterval? = nil
    public var playbackStartTime: TimeInterval? = nil
    public var trackID: UUID? = nil

    public var noteChanged: Bool { initialNote != note }
    public var bookmarkNoteChanged: Bool { initialBookmarkNote != bookmarkNote }
    public var hasNoteChanges: Bool { noteChanged || bookmarkNoteChanged }
}

public struct BookmarkTourUnsavedNote: Codable, Equatable, Sendable {
    public var bookmarkID: UUID
    public var text: String

    public init(bookmarkID: UUID, text: String) {
        self.bookmarkID = bookmarkID
        self.text = text
    }
}

public struct BookmarkTourSessionRecap: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var tourID: UUID
    public var tourName: String
    public var startedAt: Date
    public var endedAt: Date
    public var outcome: BookmarkTourRecapOutcome
    public var reason: String
    public var stops: [BookmarkTourRecapStop]
    public var unsavedNote: BookmarkTourUnsavedNote?
    public var leadIn: Int
    public var autoplay: BookmarkTourAutoplaySettings?
    public var resumedFromSessionID: UUID? = nil
    public var recoveredFromCheckpoint: Bool? = nil
    public var recoveredNoteDraft: BookmarkTourCheckpointNoteDraft? = nil
    public var recoveredDraftContext: BookmarkTourRecoveredDraftContext? = nil
    public var retainedNoteDraft: BookmarkTourCheckpointNoteDraft? = nil
    public var restoredBookmark: BookmarkTourRestoredBookmark? = nil

    public var recapNoteDraft: BookmarkTourCheckpointNoteDraft? {
        if let recoveredNoteDraft {
            return recoveredNoteDraft
        }
        guard let unsavedNote else { return nil }
        if let retainedNoteDraft, retainedNoteDraft.bookmarkID == unsavedNote.bookmarkID {
            return retainedNoteDraft
        }
        let stop = stops.first { $0.bookmarkID == unsavedNote.bookmarkID }
        return BookmarkTourCheckpointNoteDraft(
            stopID: stop?.id ?? unsavedNote.bookmarkID,
            bookmarkID: unsavedNote.bookmarkID,
            text: unsavedNote.text,
            originalTourNote: stop?.note ?? "",
            originalBookmarkNote: stop?.bookmarkNote
        )
    }

    public mutating func clearRecapNoteDraft() {
        unsavedNote = nil
        recoveredNoteDraft = nil
        recoveredDraftContext = nil
        retainedNoteDraft = nil
    }

    public var listenedStops: [BookmarkTourRecapStop] {
        stops.filter { $0.listeningSeconds > 0 }
    }

    public var totalListeningSeconds: TimeInterval {
        stops.reduce(0) { $0 + $1.listeningSeconds }
    }

    public var noteChanges: [BookmarkTourRecapStop] {
        stops.filter { $0.hasNoteChanges }
    }

    public var listenAgainStops: [BookmarkTourRecapStop] {
        stops.filter { $0.listenAgain && ($0.planned || !$0.initialListenAgain) }
    }

    public var reviewedStops: [BookmarkTourRecapStop] {
        stops.filter {
            $0.status == .reviewed && ($0.initialStatus != .reviewed || $0.autoplayStatus == .reviewed)
        }
    }

    public var skippedStops: [BookmarkTourRecapStop] {
        stops.filter {
            ($0.status == .skipped && ($0.initialStatus != .skipped || $0.autoplayStatus == .skipped))
                || ($0.playback == .skipped && $0.status != .reviewed)
        }
    }

    public func markdown(includeNotes: Bool = true) -> String {
        let formatter = ISO8601DateFormatter()
        var lines = [
            "# Session Recap: " + BookmarkTour.clean(tourName),
            "",
            "- Result: \(outcome.title)",
            "- Details: \(BookmarkTour.clean(reason))",
            "- Started: \(formatter.string(from: startedAt))",
            "- Ended: \(formatter.string(from: endedAt))",
            "- Total listening time: \(AllBookmarksLog.clock(totalListeningSeconds))",
            "",
            "## Listened stops",
            ""
        ]
        if resumedFromSessionID != nil {
            lines.insert("- Continued from an earlier session", at: 4)
        }
        if listenedStops.isEmpty {
            lines.append("No audio was played in this session.")
        } else {
            for stop in listenedStops {
                lines.append("- \(Self.location(stop)): \(AllBookmarksLog.clock(stop.listeningSeconds)) listened, \(stop.playback.title.lowercased())")
            }
        }
        lines.append("")
        let partial = stops.filter { $0.hasSavedPosition }
        if !partial.isEmpty {
            lines.append("## Stopped positions")
            lines.append("")
            for stop in partial {
                if let description = stop.savedPositionDescription {
                    lines.append("- \(Self.location(stop)): \(description)")
                }
            }
            lines.append("")
        }
        appendStops("Listen again", listenAgainStops, to: &lines)
        appendStops("Reviewed", reviewedStops, to: &lines)
        appendStops("Skipped", skippedStops, to: &lines)

        if includeNotes {
            lines.append("## Notes from this session")
            lines.append("")
            if noteChanges.isEmpty && unsavedNote == nil {
                lines.append("No notes were changed.")
                lines.append("")
            }
            for stop in noteChanges {
                lines.append("### \(BookmarkTour.clean(stop.title))")
                lines.append("")
                if stop.noteChanged {
                    lines.append(stop.note.isEmpty ? "Tour note deleted." : (stop.initialNote.isEmpty ? "Tour note added:" : "Tour note edited:"))
                    if !stop.note.isEmpty {
                        lines.append(contentsOf: Self.quote(stop.note))
                    }
                    if !stop.initialNote.isEmpty {
                        lines.append("")
                        lines.append("Previous tour note:")
                        lines.append(contentsOf: Self.quote(stop.initialNote))
                    }
                    lines.append("")
                }
                if stop.bookmarkNoteChanged {
                    lines.append(stop.bookmarkNote.isEmpty ? "Bookmark note deleted." : "Bookmark note changed:")
                    if !stop.bookmarkNote.isEmpty {
                        lines.append(contentsOf: Self.quote(stop.bookmarkNote))
                    }
                    if !stop.initialBookmarkNote.isEmpty {
                        lines.append("")
                        lines.append("Previous bookmark note:")
                        lines.append(contentsOf: Self.quote(stop.initialBookmarkNote))
                    }
                    lines.append("")
                }
            }
            if let unsavedNote {
                let title = stops.first { $0.id == unsavedNote.bookmarkID }?.title ?? "Bookmark"
                lines.append("### \(BookmarkTour.clean(title))")
                lines.append("")
                lines.append("Unsaved note:")
                lines.append(contentsOf: Self.quote(unsavedNote.text))
                lines.append("")
            }
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }

    private func appendStops(_ title: String, _ values: [BookmarkTourRecapStop], to lines: inout [String]) {
        lines.append("## \(title)")
        lines.append("")
        if values.isEmpty {
            lines.append("None.")
        } else {
            for stop in values {
                lines.append("- " + Self.location(stop))
            }
        }
        lines.append("")
    }

    private static func location(_ stop: BookmarkTourRecapStop) -> String {
        let title = BookmarkTour.clean(stop.title)
        let episode = BookmarkTour.clean(stop.episode)
        if episode.isEmpty { return title }
        return "\(title) (\(episode) at \(AllBookmarksLog.clock(stop.bookmarkTime)))"
    }

    private static func quote(_ text: String) -> [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.isEmpty ? ">" : "> " + $0 }
    }

    public func validate() throws {
        guard startedAt.timeIntervalSinceReferenceDate.isFinite,
              endedAt.timeIntervalSinceReferenceDate.isFinite,
              Set(stops.map { $0.id }).count == stops.count,
              stops.allSatisfy({
                  $0.listeningSeconds.isFinite && $0.listeningSeconds >= 0
                      && $0.bookmarkTime.isFinite && $0.bookmarkTime >= 0
                      && [$0.pausedAtTime, $0.remainingSeconds, $0.playbackStartTime].allSatisfy {
                          guard let value = $0 else { return true }
                          return value.isFinite && value >= 0
                      }
              }),
              totalListeningSeconds.isFinite else {
            throw BookmarkTourError.invalid("The saved session recap contains invalid data")
        }
    }
}

public struct BookmarkTourSessionRecorder: Sendable {
    private var recap: BookmarkTourSessionRecap
    public private(set) var currentDuration: TimeInterval = 0

    public init(tour: BookmarkTour, planned: [UUID], stops: [BookmarkTourStop], at date: Date) {
        let plannedSet = Set(planned)
        let byID = Dictionary(stops.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let items = Dictionary(tour.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = planned.compactMap { items[$0] } + tour.items.filter { !plannedSet.contains($0.id) }
        let recorded = ordered.map { item -> BookmarkTourRecapStop in
            let stop = byID[item.id]
            let entry = stop?.entry
            let bookmarkNote = entry?.bookmark.note ?? ""
            return BookmarkTourRecapStop(
                bookmarkID: item.id,
                title: stop?.title ?? item.savedTitle,
                episode: entry?.displayTrackTitle ?? "",
                bookmarkTime: entry?.bookmark.time ?? 0,
                planned: plannedSet.contains(item.id),
                initialNote: item.reflection,
                note: item.reflection,
                initialBookmarkNote: bookmarkNote,
                bookmarkNote: bookmarkNote,
                initialStatus: item.status,
                status: item.status,
                initialListenAgain: item.listenAgain == true,
                listenAgain: item.listenAgain == true,
                autoplaySeconds: item.autoplaySeconds,
                trackID: entry?.bookmark.trackID
            )
        }
        recap = BookmarkTourSessionRecap(
            id: UUID(),
            tourID: tour.id,
            tourName: tour.name,
            startedAt: date,
            endedAt: date,
            outcome: .stopped,
            reason: "",
            stops: recorded,
            unsavedNote: nil,
            leadIn: tour.leadIn,
            autoplay: tour.autoplay
        )
    }

    public var tourID: UUID { recap.tourID }

    public mutating func markResumed(from sessionID: UUID) {
        recap.resumedFromSessionID = sessionID
    }

    public mutating func preserveResumePositions(_ stops: [BookmarkTourRecapStop]) {
        for stop in stops where stop.hasSavedPosition {
            guard let index = recap.stops.firstIndex(where: { $0.id == stop.id }),
                  recap.stops[index].planned,
                  let position = stop.pausedAtTime, position.isFinite, position >= 0,
                  let remaining = stop.remainingSeconds, remaining.isFinite, remaining >= 0 else { continue }
            recap.stops[index].playback = .interrupted
            recap.stops[index].pausedAtTime = position
            recap.stops[index].remainingSeconds = remaining
            if let start = stop.playbackStartTime, start.isFinite, start >= 0 {
                recap.stops[index].playbackStartTime = start
            }
        }
    }

    public mutating func setResumePosition(
        _ id: UUID,
        position: TimeInterval,
        remaining: TimeInterval,
        start: TimeInterval
    ) {
        guard let index = recap.stops.firstIndex(where: { $0.id == id }),
              recap.stops[index].playback == .listening else { return }
        recap.stops[index].pausedAtTime = position.isFinite ? max(0, position) : 0
        recap.stops[index].remainingSeconds = remaining.isFinite ? max(0, remaining) : 0
        recap.stops[index].playbackStartTime = start.isFinite ? max(0, start) : 0
    }

    public func playback(of id: UUID) -> BookmarkTourRecapPlayback? {
        recap.stops.first { $0.id == id }?.playback
    }

    public mutating func begin(_ id: UUID, duration: TimeInterval) {
        guard let index = recap.stops.firstIndex(where: { $0.id == id }) else { return }
        recap.stops[index].playback = .listening
        clearResumePosition(at: index)
        currentDuration = duration.isFinite ? max(0, duration) : 0
    }

    public mutating func setListening(_ id: UUID, seconds: TimeInterval) {
        guard seconds.isFinite, seconds >= 0,
              let index = recap.stops.firstIndex(where: { $0.id == id }),
              recap.stops[index].playback == .listening else { return }
        recap.stops[index].listeningSeconds = seconds
    }

    public mutating func finishStop(_ id: UUID, skipped: Bool, updatedStatus: Bool) {
        guard let index = recap.stops.firstIndex(where: { $0.id == id }) else { return }
        recap.stops[index].playback = .played
        clearResumePosition(at: index)
        if skipped {
            recap.stops[index].playback = .skipped
        }
        if updatedStatus {
            recap.stops[index].autoplayStatus = skipped ? .skipped : .reviewed
        }
    }

    private mutating func clearResumePosition(at index: Int) {
        recap.stops[index].pausedAtTime = nil
        recap.stops[index].remainingSeconds = nil
        recap.stops[index].playbackStartTime = nil
    }

    public mutating func observe(_ tour: BookmarkTour) {
        guard tour.id == recap.tourID else { return }
        recap.tourName = tour.name
        for item in tour.items {
            if let index = recap.stops.firstIndex(where: { $0.id == item.id }) {
                recap.stops[index].note = item.reflection
                recap.stops[index].status = item.status
                recap.stops[index].listenAgain = item.listenAgain == true
            } else {
                recap.stops.append(BookmarkTourRecapStop(
                    bookmarkID: item.id,
                    title: item.savedTitle,
                    episode: "",
                    bookmarkTime: 0,
                    planned: false,
                    initialNote: "",
                    note: item.reflection,
                    initialBookmarkNote: "",
                    bookmarkNote: "",
                    initialStatus: .pending,
                    status: item.status,
                    initialListenAgain: false,
                    listenAgain: item.listenAgain == true,
                    autoplaySeconds: item.autoplaySeconds
                ))
            }
        }
    }

    public mutating func observeBookmarks(_ bookmark: (UUID) -> Bookmark?) {
        for index in recap.stops.indices {
            if let value = bookmark(recap.stops[index].id) {
                recap.stops[index].bookmarkNote = value.note ?? ""
                if recap.stops[index].trackID == nil {
                    if recap.stops[index].episode.isEmpty {
                        recap.stops[index].bookmarkTime = value.time
                    }
                    recap.stops[index].trackID = value.trackID
                }
            }
        }
    }

    public func finish(
        outcome: BookmarkTourRecapOutcome,
        reason: String,
        at date: Date,
        unsavedNote: BookmarkTourUnsavedNote? = nil
    ) -> BookmarkTourSessionRecap {
        var result = recap
        result.outcome = outcome
        result.reason = reason
        result.endedAt = max(date, recap.startedAt)
        result.unsavedNote = unsavedNote
        for index in result.stops.indices where result.stops[index].playback == .listening {
            result.stops[index].playback = .interrupted
        }
        return result
    }
}

public struct BookmarkTourRecapHistory: Codable, Equatable, Sendable {
    public static let retainedPerTour = 20
    public var sessions: [BookmarkTourSessionRecap] = []
    public var restorationHistory: [BookmarkTourRestorationEdge]? = nil

    public init() {}

    public mutating func append(_ recap: BookmarkTourSessionRecap) throws {
        try recap.validate()
        sessions.removeAll { $0.id == recap.id }
        sessions.insert(recap, at: 0)
        var count = 0
        sessions = sessions.filter { session in
            guard session.tourID == recap.tourID else { return true }
            count += 1
            return count <= Self.retainedPerTour
        }
    }

    public func validate() throws {
        guard Set(sessions.map { $0.id }).count == sessions.count else {
            throw BookmarkTourError.invalid("The saved session history contains duplicate sessions")
        }
        var counts: [UUID: Int] = [:]
        for session in sessions {
            try session.validate()
            counts[session.tourID, default: 0] += 1
            guard counts[session.tourID, default: 0] <= Self.retainedPerTour else {
                throw BookmarkTourError.invalid("The saved session history contains too many sessions")
            }
        }
    }
}
