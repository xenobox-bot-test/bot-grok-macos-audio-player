import AppKit
import Foundation
import AudioPlayerCore

public struct TranscriptChapterUndo: Equatable, Sendable {
    public let trackID: UUID
    public let before: [Chapter]
    public let after: [Chapter]
    public let skippedBefore: [SkippedChapterMark]
    public let skippedAfter: [SkippedChapterMark]
}

@MainActor
public final class TranscriptChapterEditor: ObservableObject {
    @Published public var draft: TranscriptChapterDraft?
    @Published public private(set) var detail: TranscriptChapterDetail = .balanced
    @Published public private(set) var mode: TranscriptChapterSaveMode = .keepExisting
    @Published public private(set) var message: String?
    @Published public private(set) var error: String?
    @Published public private(set) var saved = false
    @Published public private(set) var trackID: UUID?
    @Published public private(set) var episodeTitle = ""

    private var transcript: TranscriptDocument = .missing
    private var offset: TimeInterval = 0
    private var existing: [Chapter] = []
    private var existingUser: [Chapter] = []
    private var history: [TranscriptChapterDraft] = []

    public init() {}

    public var canUndoEdit: Bool { !history.isEmpty && !saved }
    public var existingChapters: [Chapter] { existing }
    public var userChapterIDs: Set<UUID> { Set(existingUser.map { $0.id }) }

    public var retainedChapters: [Chapter] {
        draft?.retainedChapters(existing: existing, userChapterIDs: userChapterIDs, mode: mode) ?? []
    }

    public var validationProblem: String? {
        draft?.problem(existing: existing, userChapterIDs: userChapterIDs, mode: mode)
    }

    public func load(player: PlayerViewModel, detail requested: TranscriptChapterDetail? = nil) {
        message = nil
        error = nil
        saved = false
        history = []
        guard let track = player.currentTrack, player.hasTranscriptForCurrentTrack else {
            draft = nil
            trackID = player.currentTrack?.id
            error = "Open an episode with a transcript to generate chapters"
            return
        }
        if let requested { detail = requested }
        trackID = track.id
        episodeTitle = player.displayTitle(for: track)
        transcript = player.currentTrackTranscript
        offset = player.currentTranscriptTimingOffset
        existing = player.currentTrackChapters
        existingUser = ChapterIndex.chapters(player.userChapters, for: track.id)
        var generated = TranscriptChapterGenerator.generate(
            cues: transcript.cues,
            trackID: track.id,
            duration: track.duration,
            offset: offset,
            detail: detail
        )
        generated.updateConflicts(existing: existing, userChapterIDs: userChapterIDs, mode: mode)
        draft = generated
        if generated.chapters.isEmpty {
            error = "The transcript has no usable lines within this episode"
        }
    }

    public func staleReason(player: PlayerViewModel) -> String? {
        guard let trackID else { return nil }
        guard player.currentTrack?.id == trackID else {
            return "The current episode changed. Generate chapters again for the episode you are listening to"
        }
        if saved { return nil }
        if player.currentTrackTranscript != transcript || player.currentTranscriptTimingOffset != offset {
            return "The transcript or its timing changed. Generate chapters again before saving"
        }
        if player.currentTrackChapters != existing ||
            ChapterIndex.chapters(player.userChapters, for: trackID) != existingUser {
            return "The episode's chapters changed. Generate chapters again before saving"
        }
        return nil
    }

    public func setMode(_ newMode: TranscriptChapterSaveMode) {
        guard !saved, newMode != mode else { return }
        mode = newMode
        draft?.updateConflicts(existing: existing, userChapterIDs: userChapterIDs, mode: newMode)
        history = []
        message = nil
        error = nil
    }

    public func edit(_ change: (inout TranscriptChapterDraft) -> Void) {
        guard !saved, var value = draft else { return }
        let before = value
        change(&value)
        guard value != before else { return }
        history.append(before)
        if history.count > 50 { history.removeFirst() }
        draft = value
        message = nil
        error = nil
    }

    public func undoEdit() {
        guard !saved, let previous = history.popLast() else { return }
        draft = previous
        message = nil
        error = nil
    }

    public func mergeWithNext(id: UUID) {
        let retained = retainedChapters
        edit { draft in
            _ = draft.mergeWithNext(id: id, retained: retained)
        }
    }

    public func split(id: UUID) {
        guard let time = draft?.splitTime(for: id) else {
            error = "There is no transcript line inside this chapter where it can be split"
            return
        }
        add(at: time)
    }

    public func add(at time: TimeInterval) {
        guard !saved, var value = draft else { return }
        guard value.addChapter(at: time) else {
            error = "Cannot add a chapter here. Check for an existing chapter or an invalid start time"
            return
        }
        edit { $0 = value }
    }

    @discardableResult
    public func preview(id: UUID, player: PlayerViewModel, play: Bool = true) -> Bool {
        guard let trackID, player.currentTrack?.id == trackID,
              let chapter = draft?.chapters.first(where: { $0.id == id }),
              let time = chapter.startTime else {
            error = "This chapter cannot be played in the current episode"
            return false
        }
        if let duration = draft?.duration, duration > 0, time >= duration {
            error = "This chapter starts beyond the end of the episode"
            return false
        }
        guard player.seek(to: time) else {
            error = "Could not move playback to this chapter"
            return false
        }
        if play && player.state != .playing {
            _ = player.togglePlayPause()
        }
        error = nil
        return true
    }

    @discardableResult
    public func save(player: PlayerViewModel) -> Bool {
        guard !saved, let draft, let trackID else { return false }
        if let stale = staleReason(player: player) {
            error = stale
            return false
        }
        guard !player.isFailedTrack(trackID) else {
            error = "This episode cannot be played, so chapters were not saved"
            return false
        }
        if let problem = validationProblem {
            error = problem
            return false
        }

        let added = draft.makeChapters()
        let before = player.userChapters
        let skippedBefore = player.skippedChapters
        let retainedUser = before.filter {
            mode == .keepExisting || $0.trackID != trackID
        }
        let after = UserChapterLog.normalized(retainedUser + added)
        guard added.allSatisfy({ after.contains($0) }) else {
            error = "Some generated chapters conflict with existing chapters"
            return false
        }

        let removed = before.filter { !after.contains($0) }
        var skippedAfter = skippedBefore.filter { mark in
            guard mark.trackID == trackID else { return true }
            let belongedToRemoved = removed.contains { mark.matches($0) }
            let retained = retainedChapters.contains { mark.matches($0) }
            return !belongedToRemoved || retained
        }
        skippedAfter = skippedAfter.filter { mark in
            guard mark.trackID == trackID else { return true }
            if added.contains(where: { mark.matches($0) }) {
                return retainedChapters.contains { mark.matches($0) }
            }
            return true
        }

        guard player.writeTranscriptChapterChange(
            chapters: after,
            skipped: skippedAfter
        ) else {
            error = "Could not save the chapters. Your previous chapters are unchanged"
            return false
        }

        player.transcriptChapterUndo = TranscriptChapterUndo(
            trackID: trackID,
            before: ChapterIndex.chapters(before, for: trackID),
            after: ChapterIndex.chapters(after, for: trackID),
            skippedBefore: skippedBefore.filter { $0.trackID == trackID },
            skippedAfter: skippedAfter.filter { $0.trackID == trackID }
        )
        player.showsTranscriptChapterHeaders = true
        player.chapterEditStatus = added.count == 1
            ? "Added 1 chapter from transcript"
            : "Added \(added.count) chapters from transcript"
        saved = true
        history = []
        error = nil
        message = player.chapterEditStatus
        player.touch()
        return true
    }

    @discardableResult
    public func copyChapters() -> String? {
        guard let draft else { return nil }
        if !saved, let problem = validationProblem {
            error = problem
            return nil
        }
        let text = draft.timestampText(existing: existing, userChapterIDs: userChapterIDs, mode: mode)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        message = "Copied chapter list"
        error = nil
        return text
    }

    public func undoSave(player: PlayerViewModel) {
        guard saved else { return }
        if player.undoTranscriptChapterSave() {
            saved = false
            load(player: player)
            message = "Restored the previous chapters"
        } else {
            error = "The chapters were changed after saving or could not be restored"
        }
    }
}

@MainActor
extension PlayerViewModel {
    func writeTranscriptChapterChange(chapters next: [Chapter], skipped nextSkipped: [SkippedChapterMark]) -> Bool {
        let previous = userChapters
        let previousSkipped = skippedChapters
        if let libraryStore {
            libraryStore.saveUserChapters(next)
            guard Set(libraryStore.loadUserChapters()) == Set(next) else {
                libraryStore.saveUserChapters(previous)
                return false
            }
            if nextSkipped != previousSkipped {
                libraryStore.saveSkippedChapters(nextSkipped)
                guard Set(libraryStore.loadSkippedChapters()) == Set(nextSkipped) else {
                    libraryStore.saveUserChapters(previous)
                    libraryStore.saveSkippedChapters(previousSkipped)
                    return false
                }
            }
        }
        userChapters = next
        if nextSkipped != previousSkipped {
            skippedChapters = nextSkipped
            heldSkippedChapterRun = nil
        }
        touch()
        return true
    }

    public var canUndoTranscriptChapterSave: Bool {
        guard let undo = transcriptChapterUndo, currentTrack?.id == undo.trackID else { return false }
        return ChapterIndex.chapters(userChapters, for: undo.trackID) == undo.after &&
            skippedChapters.filter { $0.trackID == undo.trackID } == undo.skippedAfter
    }

    @discardableResult
    public func undoTranscriptChapterSave() -> Bool {
        guard canUndoTranscriptChapterSave, let undo = transcriptChapterUndo else { return false }
        let chapters = UserChapterLog.normalized(
            userChapters.filter { $0.trackID != undo.trackID } + undo.before
        )
        let skipped = SkippedChapterLog.normalized(
            skippedChapters.filter { $0.trackID != undo.trackID } + undo.skippedBefore
        )
        guard writeTranscriptChapterChange(chapters: chapters, skipped: skipped) else { return false }
        transcriptChapterUndo = nil
        chapterEditStatus = "Restored the previous chapters"
        touch()
        return true
    }
}
