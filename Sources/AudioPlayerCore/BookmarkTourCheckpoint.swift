import Foundation

public enum BookmarkTourCheckpointPhase: String, Codable, Sendable {
    case playing
    case paused
    case resting
    case restPaused
}

public struct BookmarkTourCheckpointNoteDraft: Codable, Equatable, Sendable {
    public var stopID: UUID
    public var bookmarkID: UUID
    public var text: String
    public var originalTourNote: String
    public var originalBookmarkNote: String?

    public init(
        stopID: UUID,
        bookmarkID: UUID,
        text: String,
        originalTourNote: String,
        originalBookmarkNote: String? = nil
    ) {
        self.stopID = stopID
        self.bookmarkID = bookmarkID
        self.text = text
        self.originalTourNote = originalTourNote
        self.originalBookmarkNote = originalBookmarkNote
    }
}

public struct BookmarkTourRecoveredDraftContext: Codable, Equatable, Sendable {
    public var currentStopID: UUID
    public var audioPosition: TimeInterval
    public var remainingSeconds: TimeInterval
    public var wasOnBreak: Bool
    public var breakRemaining: TimeInterval

    public init(checkpoint: BookmarkTourCheckpoint) {
        currentStopID = checkpoint.currentStopID
        audioPosition = checkpoint.audioPosition
        remainingSeconds = checkpoint.remainingSeconds
        wasOnBreak = checkpoint.isOnBreak
        breakRemaining = max(0, checkpoint.breakLimit - checkpoint.breakElapsed)
    }

    public init(session: BookmarkTourRecoveredSession) {
        currentStopID = session.currentStopID
        audioPosition = session.audioPosition
        remainingSeconds = session.remainingSeconds
        wasOnBreak = session.wasOnBreak
        breakRemaining = session.breakRemaining
    }
}

public struct BookmarkTourCheckpoint: Codable, Equatable, Sendable {
    public var version: Int = 1
    public var tourID: UUID
    public var tourName: String
    public var savedAt: Date
    public var phase: BookmarkTourCheckpointPhase
    public var stopIDs: [UUID]
    public var index: Int
    public var currentStopID: UUID
    public var audioPosition: TimeInterval
    public var remainingSeconds: TimeInterval
    public var elapsed: TimeInterval
    public var limit: TimeInterval
    public var isOnBreak: Bool
    public var breakElapsed: TimeInterval
    public var breakLimit: TimeInterval
    public var breakNote: String
    public var breakStatus: BookmarkTourItemStatus?
    public var breakListenAgain: Bool
    public var settings: BookmarkTourAutoplaySettings
    public var noteChanges: [BookmarkTourRecapStop]
    public var recap: BookmarkTourSessionRecap
    public var noteDraft: BookmarkTourCheckpointNoteDraft? = nil

    public init(
        savedAt: Date,
        phase: BookmarkTourCheckpointPhase,
        stopIDs: [UUID],
        index: Int,
        currentStopID: UUID,
        audioPosition: TimeInterval,
        remainingSeconds: TimeInterval,
        elapsed: TimeInterval,
        limit: TimeInterval,
        breakElapsed: TimeInterval,
        breakLimit: TimeInterval,
        breakNote: String,
        breakStatus: BookmarkTourItemStatus?,
        breakListenAgain: Bool,
        settings: BookmarkTourAutoplaySettings,
        recap: BookmarkTourSessionRecap
    ) {
        self.tourID = recap.tourID
        self.tourName = recap.tourName
        self.savedAt = savedAt
        self.phase = phase
        self.stopIDs = stopIDs
        self.index = index
        self.currentStopID = currentStopID
        self.audioPosition = audioPosition
        self.remainingSeconds = remainingSeconds
        self.elapsed = elapsed
        self.limit = limit
        self.isOnBreak = phase == .resting || phase == .restPaused
        self.breakElapsed = breakElapsed
        self.breakLimit = breakLimit
        self.breakNote = breakNote
        self.breakStatus = breakStatus
        self.breakListenAgain = breakListenAgain
        self.settings = settings
        self.noteChanges = recap.noteChanges
        self.recap = recap
    }

    public func hasSameProgress(as other: BookmarkTourCheckpoint) -> Bool {
        var value = other
        value.savedAt = savedAt
        value.recap.endedAt = recap.endedAt
        return value == self
    }

    public func validate() throws {
        func validTime(_ value: TimeInterval) -> Bool {
            value.isFinite && value >= 0 && value <= 1_000_000_000
        }
        try recap.validate()
        try settings.validate()
        try recap.autoplay?.validate()
        let recorded = Set(recap.stops.map { $0.id })
        let planned = Set(recap.stops.filter { $0.planned }.map { $0.id })
        guard version == 1,
              !tourName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              tourID == recap.tourID,
              tourName == recap.tourName,
              recap.outcome == .interrupted,
              savedAt.timeIntervalSinceReferenceDate.isFinite,
              savedAt >= recap.startedAt,
              !stopIDs.isEmpty,
              Set(stopIDs).count == stopIDs.count,
              Set(stopIDs) == planned,
              stopIDs.indices.contains(index),
              stopIDs[index] == currentStopID,
              isOnBreak == (phase == .resting || phase == .restPaused),
              !isOnBreak || stopIDs.indices.contains(index + 1),
              breakElapsed <= breakLimit,
              [audioPosition, remainingSeconds, elapsed, limit, breakElapsed, breakLimit].allSatisfy(validTime),
              noteChanges == recap.noteChanges,
              (0...30).contains(recap.leadIn),
              validTime(recap.totalListeningSeconds),
              recap.stops.allSatisfy({ stop in
                  validTime(stop.listeningSeconds) && validTime(stop.bookmarkTime)
                      && [stop.pausedAtTime, stop.remainingSeconds, stop.playbackStartTime].allSatisfy {
                          $0.map(validTime) ?? true
                      }
              }) else {
            throw BookmarkTourError.invalid("The saved autoplay checkpoint contains invalid data")
        }
        if let note = recap.unsavedNote, !recorded.contains(note.bookmarkID) {
            throw BookmarkTourError.invalid("The saved autoplay checkpoint contains a note for an unknown stop")
        }
        if let draft = noteDraft {
            guard let stop = recap.stops.first(where: { $0.id == draft.stopID }),
                  stop.bookmarkID == draft.bookmarkID else {
                throw BookmarkTourError.invalid("The saved autoplay checkpoint contains a note draft for an unknown stop")
            }
        }
        if !isOnBreak {
            guard let stop = recap.stops.first(where: { $0.id == currentStopID }),
                  stop.playback == .interrupted,
                  stop.pausedAtTime == audioPosition,
                  stop.remainingSeconds == remainingSeconds else {
                throw BookmarkTourError.invalid("The saved autoplay checkpoint contains an invalid playback position")
            }
        }
    }
}

public struct BookmarkTourRecoveredSession: Equatable, Identifiable, Sendable {
    public var id: UUID { recap.id }
    public var recap: BookmarkTourSessionRecap
    public var currentStopID: UUID
    public var audioPosition: TimeInterval
    public var remainingSeconds: TimeInterval
    public var wasOnBreak: Bool
    public var breakRemaining: TimeInterval
    public var noteDraft: BookmarkTourCheckpointNoteDraft?

    public init(checkpoint: BookmarkTourCheckpoint, recap: BookmarkTourSessionRecap) {
        self.recap = recap
        currentStopID = checkpoint.currentStopID
        audioPosition = checkpoint.audioPosition
        remainingSeconds = checkpoint.remainingSeconds
        wasOnBreak = checkpoint.isOnBreak
        breakRemaining = max(0, checkpoint.breakLimit - checkpoint.breakElapsed)
        noteDraft = recap.recoveredNoteDraft
    }

    public init?(pendingRecap recap: BookmarkTourSessionRecap) {
        guard let draft = recap.recoveredNoteDraft,
              let context = recap.recoveredDraftContext else { return nil }
        self.recap = recap
        currentStopID = context.currentStopID
        audioPosition = context.audioPosition
        remainingSeconds = context.remainingSeconds
        wasOnBreak = context.wasOnBreak
        breakRemaining = context.breakRemaining
        noteDraft = draft
    }

    public var currentStop: BookmarkTourRecapStop? {
        recap.stops.first { $0.id == currentStopID }
    }
}
