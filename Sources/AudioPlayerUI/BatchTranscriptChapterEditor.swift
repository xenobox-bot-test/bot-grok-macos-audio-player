import AppKit
import Foundation
import AudioPlayerCore

public struct BatchTranscriptChapterCandidate: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let show: String
    public let lineCount: Int
    public let existingChapterCount: Int
    public let unavailableReason: String?

    public var isAvailable: Bool { unavailableReason == nil }
}

public struct BatchTranscriptChapterEntry: Identifiable, Equatable {
    public let id: UUID
    public let title: String
    public internal(set) var draft: TranscriptChapterDraft
    public internal(set) var mode: TranscriptChapterSaveMode
    public internal(set) var isIncluded: Bool
    public internal(set) var saveID: UUID?
    public internal(set) var generationProblem: String?

    var track: AudioTrack
    var transcript: TranscriptDocument
    var offset: TimeInterval
    var existing: [Chapter]
    var existingUser: [Chapter]

    public var isSaved: Bool { saveID != nil }
    public var userChapterIDs: Set<UUID> { Set(existingUser.map { $0.id }) }

    public var retainedChapters: [Chapter] {
        draft.retainedChapters(existing: existing, userChapterIDs: userChapterIDs, mode: mode)
    }

    public var validationProblem: String? {
        if let generationProblem { return generationProblem }
        return draft.problem(existing: existing, userChapterIDs: userChapterIDs, mode: mode)
    }
}

public struct BatchTranscriptChapterSave: Identifiable, Equatable, Sendable {
    public let id: UUID
    public internal(set) var changes: [TranscriptChapterUndo]
    public let titles: [UUID: String]
}

private struct BatchTranscriptChapterEditState: Equatable {
    var draft: TranscriptChapterDraft
    var mode: TranscriptChapterSaveMode
    var isIncluded: Bool

    init(_ entry: BatchTranscriptChapterEntry) {
        draft = entry.draft
        mode = entry.mode
        isIncluded = entry.isIncluded
    }
}

@MainActor
extension PlayerViewModel {
    var batchTranscriptChapterTracks: [AudioTrack] {
        var seen = Set<UUID>()
        var result: [AudioTrack] = []
        var tracks = library + controller.queue
        if let currentTrack { tracks.append(currentTrack) }
        for track in tracks where seen.insert(track.id).inserted {
            result.append(track)
        }
        return result
    }

    func batchTranscriptChapterTrack(_ id: UUID) -> AudioTrack? {
        if let track = library.first(where: { $0.id == id }) { return track }
        if let track = controller.queue.first(where: { $0.id == id }) { return track }
        if let currentTrack, currentTrack.id == id { return currentTrack }
        return nil
    }

    func batchTranscript(for track: AudioTrack, refreshMissing: Bool = false) -> TranscriptDocument {
        if let cached = transcriptsByTrackID[track.id] {
            if refreshMissing && cached.cues.isEmpty {
                let fresh = TranscriptSidecarLoader.load(beside: track.url)
                transcriptsByTrackID[track.id] = fresh
                return fresh
            }
            return cached
        }
        let loaded = TranscriptSidecarLoader.load(beside: track.url)
        transcriptsByTrackID[track.id] = loaded
        return loaded
    }

    func batchTranscriptChapters(for id: UUID) -> [Chapter] {
        if let edited = chapterTimelineOverrides[id] { return edited }
        let injected = ChapterIndex.chapters(chapters, for: id)
        let base = injected.isEmpty ? (embeddedChaptersByTrackID[id] ?? []) : injected
        return UserChapterLog.merged(base: base, user: userChapters, trackID: id)
    }

    public func canUndoBatchTranscriptChapterSave(_ change: TranscriptChapterUndo) -> Bool {
        batchTranscriptChapterTrack(change.trackID) != nil &&
            ChapterIndex.chapters(userChapters, for: change.trackID) == change.after &&
            skippedChapters.filter { $0.trackID == change.trackID } == change.skippedAfter
    }

    @discardableResult
    public func undoBatchTranscriptChapterSave(id: UUID, trackID: UUID? = nil) -> [UUID] {
        guard let index = batchTranscriptChapterSaves.firstIndex(where: { $0.id == id }) else { return [] }
        let record = batchTranscriptChapterSaves[index]
        let requested = record.changes.filter { trackID == nil || $0.trackID == trackID }
        let restorable = requested.filter { canUndoBatchTranscriptChapterSave($0) }
        guard !restorable.isEmpty else {
            chapterEditStatus = "The saved chapters were changed later or the episodes were removed, so they could not be restored"
            touch()
            return []
        }
        let ids = Set(restorable.map { $0.trackID })
        var next = userChapters.filter { !ids.contains($0.trackID) }
        var nextSkipped = skippedChapters.filter { !ids.contains($0.trackID) }
        for change in restorable {
            next.append(contentsOf: change.before)
            nextSkipped.append(contentsOf: change.skippedBefore)
        }
        guard writeTranscriptChapterChange(
            chapters: UserChapterLog.normalized(next),
            skipped: SkippedChapterLog.normalized(nextSkipped)
        ) else {
            chapterEditStatus = "Could not restore the previous chapters. Your saved chapters are unchanged"
            touch()
            return []
        }
        batchTranscriptChapterSaves[index].changes.removeAll { ids.contains($0.trackID) }
        if batchTranscriptChapterSaves[index].changes.isEmpty {
            batchTranscriptChapterSaves.remove(at: index)
        }
        let blocked = requested.filter { !ids.contains($0.trackID) }
        var status = restorable.count == 1
            ? "Restored the previous chapters of 1 episode"
            : "Restored the previous chapters of \(restorable.count) episodes"
        if !blocked.isEmpty {
            let names = blocked.map { record.titles[$0.trackID] ?? "Removed episode" }.joined(separator: ", ")
            status += ". Kept later changes in: " + names
        }
        chapterEditStatus = status
        touch()
        return restorable.map { $0.trackID }
    }
}

@MainActor
public final class BatchTranscriptChapterEditor: ObservableObject {
    @Published public private(set) var candidates: [BatchTranscriptChapterCandidate] = []
    @Published public private(set) var selectedIDs: Set<UUID> = []
    @Published public private(set) var entries: [BatchTranscriptChapterEntry] = []
    @Published public private(set) var isReviewing = false
    @Published public private(set) var isLoading = false
    @Published public private(set) var message: String?
    @Published public private(set) var error: String?
    @Published public var focusedID: UUID?
    @Published public var search = ""
    @Published public var onlyEpisodesWithoutChapters = false
    @Published public var showUnavailable = false
    @Published public var detail: TranscriptChapterDetail = .balanced
    @Published public var mode: TranscriptChapterSaveMode = .keepExisting

    private var history: [[UUID: BatchTranscriptChapterEditState]] = []
    private var initialized = false
    private var loadingToken = UUID()

    public init() {}

    public var focusedEntry: BatchTranscriptChapterEntry? {
        entries.first { $0.id == focusedID }
    }

    public var visibleCandidates: [BatchTranscriptChapterCandidate] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return candidates.filter { candidate in
            if !candidate.isAvailable && !showUnavailable { return false }
            if onlyEpisodesWithoutChapters && candidate.existingChapterCount > 0 { return false }
            if query.isEmpty { return true }
            return candidate.title.localizedCaseInsensitiveContains(query) ||
                candidate.show.localizedCaseInsensitiveContains(query)
        }
    }

    public var canUndoEdit: Bool { !history.isEmpty }

    public var hasUnsavedReview: Bool {
        isReviewing && entries.contains { !$0.isSaved && $0.isIncluded }
    }

    public var pendingEntries: [BatchTranscriptChapterEntry] {
        entries.filter { !$0.isSaved && $0.isIncluded }
    }

    public func start(player: PlayerViewModel) {
        guard !initialized else { return }
        initialized = true
        scan(player: player)
        if let current = player.currentTrack?.id,
           candidates.contains(where: { $0.id == current && $0.isAvailable }) {
            selectedIDs = [current]
        }
    }

    public func scan(player: PlayerViewModel, refreshMissing: Bool = false) {
        candidates = player.batchTranscriptChapterTracks.map { track in
            let transcript = player.batchTranscript(for: track, refreshMissing: refreshMissing)
            var reason: String?
            if player.isFailedTrack(track.id) {
                reason = "This episode cannot be played"
            } else if transcript.cues.isEmpty {
                switch transcript.status {
                case .unreadable: reason = "The transcript cannot be read"
                case .empty, .loaded: reason = "The transcript is empty"
                case .missing: reason = "No transcript"
                }
            }
            let show = [track.album, track.artist]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
                .joined(separator: ", ")
            return BatchTranscriptChapterCandidate(
                id: track.id,
                title: player.displayTitle(for: track),
                show: show,
                lineCount: transcript.cues.count,
                existingChapterCount: player.batchTranscriptChapters(for: track.id).count,
                unavailableReason: reason
            )
        }
        let available = Set(candidates.filter { $0.isAvailable }.map { $0.id })
        selectedIDs.formIntersection(available)
    }

    public func setSelected(_ selected: Bool, id: UUID) {
        guard !isLoading else { return }
        if selected {
            guard candidates.contains(where: { $0.id == id && $0.isAvailable }) else { return }
            selectedIDs.insert(id)
        } else {
            selectedIDs.remove(id)
        }
    }

    public func selectVisible(onlyWithoutChapters: Bool = false) {
        guard !isLoading else { return }
        for candidate in visibleCandidates where candidate.isAvailable {
            if !onlyWithoutChapters || candidate.existingChapterCount == 0 {
                selectedIDs.insert(candidate.id)
            }
        }
    }

    public func selectQueued(player: PlayerViewModel) {
        guard !isLoading else { return }
        let queued = Set(player.controller.queue.map { $0.id })
        for candidate in candidates where candidate.isAvailable && queued.contains(candidate.id) {
            selectedIDs.insert(candidate.id)
        }
    }

    public func clearSelection() {
        guard !isLoading else { return }
        selectedIDs = []
    }

    public func generateAfterLoadingEmbeddedChapters(player: PlayerViewModel) async {
        guard !isLoading, !isReviewing, !selectedIDs.isEmpty else { return }
        let token = UUID()
        loadingToken = token
        isLoading = true
        error = nil
        let ids = candidates.filter { selectedIDs.contains($0.id) }.map { $0.id }
        for id in ids {
            guard let track = player.batchTranscriptChapterTrack(id) else { continue }
            if player.embeddedChaptersByTrackID[id] == nil &&
                ChapterIndex.chapters(player.chapters, for: id).isEmpty {
                let loaded = await EmbeddedChapterReader.loadChapters(
                    from: track.url,
                    trackID: id,
                    duration: track.duration
                )
                guard loadingToken == token else { return }
                if let current = player.batchTranscriptChapterTrack(id),
                   current.url == track.url,
                   current.duration == track.duration,
                   player.embeddedChaptersByTrackID[id] == nil {
                    player.embeddedChaptersByTrackID[id] = loaded
                }
            }
            await Task.yield()
            guard loadingToken == token else { return }
        }
        isLoading = false
        generate(player: player)
    }

    public func cancelLoading() {
        guard isLoading else { return }
        loadingToken = UUID()
        isLoading = false
    }

    @discardableResult
    public func generate(player: PlayerViewModel) -> Bool {
        guard !selectedIDs.isEmpty else {
            error = "Select at least one episode with a transcript"
            return false
        }
        var generated: [BatchTranscriptChapterEntry] = []
        var skipped: [String] = []
        for candidate in candidates where selectedIDs.contains(candidate.id) {
            guard let track = player.batchTranscriptChapterTrack(candidate.id) else {
                skipped.append(candidate.title)
                continue
            }
            let transcript = player.batchTranscript(for: track)
            guard !transcript.cues.isEmpty, !player.isFailedTrack(track.id) else {
                skipped.append(candidate.title)
                continue
            }
            generated.append(makeEntry(track: track, player: player, detail: detail, mode: mode))
        }
        guard !generated.isEmpty else {
            error = "None of the selected episodes has a usable transcript"
            scan(player: player)
            return false
        }
        entries = generated
        focusedID = generated.first(where: { $0.isIncluded })?.id ?? generated.first?.id
        isReviewing = true
        history = []
        error = nil
        message = skipped.isEmpty ? nil : "Skipped unavailable episodes: " + skipped.joined(separator: ", ")
        return true
    }

    private func makeEntry(
        track: AudioTrack,
        player: PlayerViewModel,
        detail: TranscriptChapterDetail,
        mode: TranscriptChapterSaveMode
    ) -> BatchTranscriptChapterEntry {
        let transcript = player.batchTranscript(for: track)
        let offset = TranscriptTimingOffset.offset(for: track.url, in: player.transcriptTimingOffsetSettings)
        let existing = player.batchTranscriptChapters(for: track.id)
        let user = ChapterIndex.chapters(player.userChapters, for: track.id)
        var draft = TranscriptChapterGenerator.generate(
            cues: transcript.cues,
            trackID: track.id,
            duration: track.duration,
            offset: offset,
            detail: detail
        )
        draft.updateConflicts(existing: existing, userChapterIDs: Set(user.map { $0.id }), mode: mode)
        return BatchTranscriptChapterEntry(
            id: track.id,
            title: player.displayTitle(for: track),
            draft: draft,
            mode: mode,
            isIncluded: draft.selectedCount > 0,
            saveID: nil,
            generationProblem: draft.chapters.isEmpty ? "The transcript has no usable lines within this episode" : nil,
            track: track,
            transcript: transcript,
            offset: offset,
            existing: existing,
            existingUser: user
        )
    }

    public func returnToSelection(player: PlayerViewModel) {
        cancelLoading()
        isReviewing = false
        entries = []
        focusedID = nil
        history = []
        error = nil
        message = nil
        scan(player: player)
    }

    public func staleReason(for id: UUID, player: PlayerViewModel) -> String? {
        guard let entry = entries.first(where: { $0.id == id }), !entry.isSaved else { return nil }
        guard let track = player.batchTranscriptChapterTrack(id) else {
            return "This episode was removed from the library"
        }
        if player.isFailedTrack(id) {
            return "This episode cannot be played"
        }
        if track.url != entry.track.url || track.duration != entry.track.duration {
            return "The episode's audio changed. Generate its chapters again before saving"
        }
        let transcript = player.batchTranscript(for: track)
        let offset = TranscriptTimingOffset.offset(for: track.url, in: player.transcriptTimingOffsetSettings)
        if transcript != entry.transcript || offset != entry.offset {
            return "The transcript or its timing changed. Generate this episode's chapters again before saving"
        }
        if player.batchTranscriptChapters(for: id) != entry.existing ||
            ChapterIndex.chapters(player.userChapters, for: id) != entry.existingUser {
            return "The episode's chapters changed. Generate its chapters again before saving"
        }
        return nil
    }

    public func problem(for id: UUID, player: PlayerViewModel) -> String? {
        guard let entry = entries.first(where: { $0.id == id }) else { return "Episode not found" }
        if entry.isSaved { return nil }
        if player.chapterTimelineOverrides[id] != nil {
            return "This episode uses an edited chapter timeline. Edit it in Chapter Timeline or restore its original chapters first"
        }
        return staleReason(for: id, player: player) ?? entry.validationProblem
    }

    public func regenerate(id: UUID, player: PlayerViewModel, detail requested: TranscriptChapterDetail? = nil) {
        guard let index = entries.firstIndex(where: { $0.id == id }), !entries[index].isSaved else { return }
        guard let track = player.batchTranscriptChapterTrack(id), !player.isFailedTrack(id) else {
            error = "This episode is no longer available"
            return
        }
        let previous = entries[index]
        entries[index] = makeEntry(
            track: track,
            player: player,
            detail: requested ?? previous.draft.detail,
            mode: previous.mode
        )
        removeHistory(for: [id])
        error = nil
        message = nil
    }

    private func removeHistory(for ids: Set<UUID>) {
        history = history.compactMap { snapshot in
            let remaining = snapshot.filter { !ids.contains($0.key) }
            return remaining.isEmpty ? nil : remaining
        }
    }

    private func performEdit(_ ids: [UUID], _ change: (inout BatchTranscriptChapterEntry) -> Void) {
        var snapshot: [UUID: BatchTranscriptChapterEditState] = [:]
        var updated = entries
        for index in updated.indices where ids.contains(updated[index].id) && !updated[index].isSaved {
            let before = updated[index]
            change(&updated[index])
            if updated[index] != before {
                snapshot[before.id] = BatchTranscriptChapterEditState(before)
            }
        }
        guard !snapshot.isEmpty else { return }
        history.append(snapshot)
        if history.count > 50 { history.removeFirst() }
        entries = updated
        error = nil
        message = nil
    }

    public func edit(id: UUID, _ change: (inout TranscriptChapterDraft) -> Void) {
        performEdit([id]) { entry in
            change(&entry.draft)
        }
    }

    public func setIncluded(_ included: Bool, id: UUID) {
        guard let entry = entries.first(where: { $0.id == id }) else { return }
        if included && entry.generationProblem != nil { return }
        performEdit([id]) { $0.isIncluded = included }
    }

    public func setMode(_ newMode: TranscriptChapterSaveMode, ids: [UUID]) {
        performEdit(ids) { entry in
            guard entry.mode != newMode else { return }
            entry.mode = newMode
            let existing = entry.existing
            let userIDs = entry.userChapterIDs
            entry.draft.updateConflicts(existing: existing, userChapterIDs: userIDs, mode: newMode)
        }
    }

    public func split(id: UUID, chapterID: UUID) {
        guard let entry = entries.first(where: { $0.id == id }), !entry.isSaved else { return }
        guard let time = entry.draft.splitTime(for: chapterID) else {
            error = "There is no transcript line inside this chapter where it can be split"
            return
        }
        add(id: id, at: time)
    }

    public func add(id: UUID, at time: TimeInterval) {
        guard let entry = entries.first(where: { $0.id == id }), !entry.isSaved else { return }
        var value = entry.draft
        guard value.addChapter(at: time) else {
            error = "Cannot add a chapter here. Check for an existing chapter or an invalid start time"
            return
        }
        edit(id: id) { $0 = value }
    }

    public func mergeWithNext(id: UUID, chapterID: UUID) {
        edit(id: id) { draft in
            guard let entry = entries.first(where: { $0.id == id }) else { return }
            _ = draft.mergeWithNext(id: chapterID, retained: entry.retainedChapters)
        }
    }

    @discardableResult
    public func replaceInTitles(find: String, replacement: String) -> Int {
        guard !find.isEmpty else {
            error = "Enter the text to find in chapter titles"
            return 0
        }
        var count = 0
        var tooLong = false
        let ids = pendingEntries.map { $0.id }
        for entry in pendingEntries {
            for chapter in entry.draft.chapters where chapter.isIncluded {
                let title = chapter.title.replacingOccurrences(of: find, with: replacement, options: [.caseInsensitive])
                if title != chapter.title {
                    count += 1
                    if title.trimmingCharacters(in: .whitespacesAndNewlines).count > 120 { tooLong = true }
                }
            }
        }
        guard !tooLong else {
            error = "Some chapter titles would be longer than 120 characters. No titles were changed"
            return 0
        }
        guard count > 0 else {
            error = "No selected chapter titles contain that text"
            return 0
        }
        performEdit(ids) { entry in
            for index in entry.draft.chapters.indices where entry.draft.chapters[index].isIncluded {
                let title = entry.draft.chapters[index].title
                entry.draft.chapters[index].title = title.replacingOccurrences(
                    of: find,
                    with: replacement,
                    options: [.caseInsensitive]
                )
            }
        }
        message = count == 1 ? "Changed 1 chapter title" : "Changed \(count) chapter titles"
        return count
    }

    @discardableResult
    public func numberChapterTitles() -> Int {
        var count = 0
        for entry in pendingEntries {
            var number = 0
            for chapter in entry.draft.chapters where chapter.isIncluded {
                number += 1
                if "\(number). \(chapter.title)".count > 120 {
                    error = "Some chapter titles would be longer than 120 characters. No titles were changed"
                    return 0
                }
                count += 1
            }
        }
        guard count > 0 else { return 0 }
        performEdit(pendingEntries.map { $0.id }) { entry in
            var number = 0
            for index in entry.draft.chapters.indices where entry.draft.chapters[index].isIncluded {
                number += 1
                entry.draft.chapters[index].title = "\(number). \(entry.draft.chapters[index].title)"
            }
        }
        message = "Numbered the selected chapters in each included episode"
        return count
    }

    public func undoEdit() {
        guard let snapshot = history.popLast() else { return }
        for index in entries.indices where !entries[index].isSaved {
            if let previous = snapshot[entries[index].id] {
                entries[index].draft = previous.draft
                entries[index].mode = previous.mode
                entries[index].isIncluded = previous.isIncluded
            }
        }
        if snapshot.count == 1, let id = snapshot.keys.first {
            focusedID = id
        }
        error = nil
        message = nil
    }

    @discardableResult
    public func preview(id: UUID, chapterID: UUID, player: PlayerViewModel, play: Bool = true) -> Bool {
        guard let entry = entries.first(where: { $0.id == id }),
              let track = player.batchTranscriptChapterTrack(id),
              !player.isFailedTrack(id),
              let chapter = entry.draft.chapters.first(where: { $0.id == chapterID }),
              let time = chapter.startTime,
              time.isFinite, time >= 0 else {
            error = "This chapter cannot be played"
            return false
        }
        if track.duration > 0 && time >= track.duration {
            error = "This chapter starts at or beyond the end of the episode"
            return false
        }
        if player.currentTrack?.id != id {
            if !player.controller.queue.contains(where: { $0.id == id }) {
                _ = player.controller.enqueue(track)
            }
            guard player.selectQueueTrack(id: id), player.currentTrack?.id == id else {
                error = "Could not open this episode"
                return false
            }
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
    public func save(player: PlayerViewModel, only id: UUID? = nil) -> Bool {
        let targets = pendingEntries.filter { id == nil || $0.id == id }
        guard !targets.isEmpty else {
            error = "Include at least one unsaved episode to save"
            return false
        }
        for entry in targets {
            if let issue = problem(for: entry.id, player: player) {
                focusedID = entry.id
                error = "\(entry.title): \(issue)"
                return false
            }
        }

        let before = player.userChapters
        let skippedBefore = player.skippedChapters
        var next = before
        var nextSkipped = skippedBefore
        var addedCount = 0

        for entry in targets {
            let added = entry.draft.makeChapters()
            let previous = next
            let retainedUser = previous.filter {
                entry.mode == .keepExisting || $0.trackID != entry.id
            }
            next = UserChapterLog.normalized(retainedUser + added)
            guard added.allSatisfy({ next.contains($0) }) else {
                focusedID = entry.id
                error = "\(entry.title): Some generated chapters conflict with existing chapters"
                return false
            }
            let removed = previous.filter { $0.trackID == entry.id && !next.contains($0) }
            let retained = entry.retainedChapters
            nextSkipped = nextSkipped.filter { mark in
                guard mark.trackID == entry.id else { return true }
                let belongedToRemoved = removed.contains { mark.matches($0) }
                let isRetained = retained.contains { mark.matches($0) }
                if belongedToRemoved && !isRetained { return false }
                if added.contains(where: { mark.matches($0) }) {
                    return isRetained
                }
                return true
            }
            addedCount += added.count
        }

        guard player.writeTranscriptChapterChange(chapters: next, skipped: nextSkipped) else {
            error = "Could not save the chapters. Your previous chapters are unchanged"
            return false
        }

        let saveID = UUID()
        var changes: [TranscriptChapterUndo] = []
        var titles: [UUID: String] = [:]
        for entry in targets {
            changes.append(TranscriptChapterUndo(
                trackID: entry.id,
                before: ChapterIndex.chapters(before, for: entry.id),
                after: ChapterIndex.chapters(next, for: entry.id),
                skippedBefore: skippedBefore.filter { $0.trackID == entry.id },
                skippedAfter: nextSkipped.filter { $0.trackID == entry.id }
            ))
            titles[entry.id] = entry.title
        }
        player.batchTranscriptChapterSaves.append(BatchTranscriptChapterSave(
            id: saveID,
            changes: changes,
            titles: titles
        ))
        let savedIDs = Set(targets.map { $0.id })
        for index in entries.indices where savedIDs.contains(entries[index].id) {
            entries[index].saveID = saveID
        }
        removeHistory(for: savedIDs)
        player.showsTranscriptChapterHeaders = true
        let episodeText = targets.count == 1 ? "1 episode" : "\(targets.count) episodes"
        let chapterText = addedCount == 1 ? "1 chapter" : "\(addedCount) chapters"
        player.chapterEditStatus = "Added \(chapterText) from transcripts to \(episodeText)"
        message = player.chapterEditStatus
        error = nil
        player.touch()
        return true
    }

    @discardableResult
    public func undoSave(saveID: UUID, trackID: UUID? = nil, player: PlayerViewModel) -> Bool {
        let restored = player.undoBatchTranscriptChapterSave(id: saveID, trackID: trackID)
        let ids = Set(restored)
        for index in entries.indices where entries[index].saveID == saveID && ids.contains(entries[index].id) {
            let id = entries[index].id
            guard player.batchTranscriptChapterTrack(id) != nil else { continue }
            entries[index].saveID = nil
            entries[index].existing = player.batchTranscriptChapters(for: id)
            entries[index].existingUser = ChapterIndex.chapters(player.userChapters, for: id)
            entries[index].isIncluded = true
        }
        if restored.isEmpty {
            error = player.chapterEditStatus ?? "There are no saved chapters to restore"
            return false
        }
        error = nil
        message = player.chapterEditStatus
        return true
    }

    @discardableResult
    public func copyChapters(player: PlayerViewModel) -> String? {
        let targets = entries.filter { $0.isSaved || $0.isIncluded }
        guard !targets.isEmpty else {
            error = "Include at least one episode to copy its chapters"
            return nil
        }
        var sections: [String] = []
        for entry in targets {
            if let problem = problem(for: entry.id, player: player) {
                focusedID = entry.id
                error = "\(entry.title): \(problem)"
                return nil
            }
            let text = entry.draft.timestampText(
                existing: entry.existing,
                userChapterIDs: entry.userChapterIDs,
                mode: entry.mode
            )
            sections.append(entry.title + "\n" + text)
        }
        let result = sections.joined(separator: "\n\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(result, forType: .string)
        message = "Copied chapter lists"
        error = nil
        return result
    }
}
