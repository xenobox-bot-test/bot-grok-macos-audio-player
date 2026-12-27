import Combine
import Foundation
import AudioPlayerCore

public struct SharedChapterActivePreview: Equatable {
    public let pendingID: UUID
    public let chapter: Int
    public let trackID: UUID
    public let title: String
    public let start: TimeInterval
    public let end: TimeInterval
    public let chapterEnd: TimeInterval
    public var position: TimeInterval
    public var paused: Bool

    public var progress: Double {
        guard end > start else { return 0 }
        return min(1, max(0, (position - start) / (end - start)))
    }
}

@MainActor
public final class SharedChapterBannerModel: ObservableObject {
    @Published public private(set) var state = SharedChapterBannerState()
    @Published public private(set) var preview: SharedChapterActivePreview?
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var destinations: [UUID: SharedChapterBannerDestination] = [:]
    @Published private var undoRecord: UndoRecord?

    private struct UndoRecord {
        let before: ChapterPlaylistState
        let after: ChapterPlaylistState
        let choicesBefore: SharedChapterBannerState
        let choicesAfter: SharedChapterBannerState
    }

    private weak var alerts: PendingChapterAlertsModel?
    private var store: StudyFileStore<SharedChapterBannerState>?
    private var engine: AudioEngine?
    private var monitor: Task<Void, Never>?
    private var resumeTrackID: UUID?
    private var shouldResume = false
    private weak var previewPlayer: PlayerViewModel?
    public var automaticMonitoring = true
    public var makeEngine: () -> AudioEngine = { AVFoundationAudioEngine() }

    private var playlists: ChapterPlaylistModel? { alerts?.connectedPlaylists }
    private var player: PlayerViewModel? { alerts?.connectedPlayer }

    init(alerts: PendingChapterAlertsModel) {
        self.alerts = alerts
    }

    deinit {
        monitor?.cancel()
    }

    func attach(_ store: StudyFileStore<SharedChapterBannerState>) {
        stopPreview(resume: false)
        self.store = store
        undoRecord = nil
        destinations = [:]
        do {
            state = try store.load() ?? SharedChapterBannerState()
            loadFailed = false
            errorText = nil
        } catch {
            state = SharedChapterBannerState()
            loadFailed = true
            errorText = "Could not read saved shared chapter choices: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recoverUnreadableChoices() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let empty = SharedChapterBannerState()
            try store.save(empty)
            state = empty
            loadFailed = false
            errorText = nil
            statusText = "Shared chapter choices were reset and the unreadable file was backed up"
            return true
        } catch {
            errorText = "Could not recover shared chapter choices: \(error.localizedDescription)"
            return false
        }
    }

    func discardUndoAfterLibraryRestore() {
        undoRecord = nil
        destinations = [:]
    }

    public var canUndo: Bool {
        guard let undoRecord, let playlists, !playlists.loadFailed else { return false }
        return playlists.saved == undoRecord.after && state == undoRecord.choicesAfter
    }

    public var availablePlaylists: [ChapterPlaylist] {
        playlists?.saved.playlists ?? []
    }

    public func destination(for id: UUID) -> SharedChapterBannerDestination {
        destinations[id] ?? .original
    }

    public func setDestination(_ destination: SharedChapterBannerDestination, for id: UUID) {
        destinations[id] = destination
        errorText = nil
    }

    private func targetPlaylist(
        _ pending: PendingChapterPlaylistImport,
        playlists: ChapterPlaylistModel
    ) -> ChapterPlaylist? {
        switch destination(for: pending.id) {
        case .original:
            return playlists.saved.playlists.first { $0.id == pending.playlistID }
        case .existing(let id):
            return playlists.saved.playlists.first { $0.id == id }
        case .newPlaylist:
            return nil
        }
    }

    public func rows(for id: UUID) -> [SharedChapterBannerRow] {
        guard let playlists, !playlists.loadFailed, let player,
              let pending = playlists.pendingImport(id) else { return [] }
        return pending.bannerRows(
            library: playlists.sharedPlaylistLocalEpisodes(player: player),
            destination: targetPlaylist(pending, playlists: playlists),
            group: state.group(id)
        )
    }

    public func heldCount(for id: UUID) -> Int {
        guard let pending = playlists?.pendingImport(id) else { return 0 }
        return state.group(id).held.filter { pending.pendingChapters.contains($0) }.count
    }

    public var importsWithHeldChapters: [PendingChapterPlaylistImport] {
        guard let playlists, !playlists.loadFailed else { return [] }
        return playlists.pendingChapterImports.filter { heldCount(for: $0.id) > 0 }
    }

    @discardableResult
    public func setPreviewLength(_ length: SharedChapterPreviewLength) -> Bool {
        update { $0.previewLength = length }
    }

    @discardableResult
    public func setAddToEnd(_ value: Bool) -> Bool {
        update { $0.addToEnd = value }
    }

    @discardableResult
    public func setResumeMainPlayback(_ value: Bool) -> Bool {
        update { $0.resumeMainPlayback = value }
    }

    @discardableResult
    public func setSelected(_ selected: Bool, chapter: Int, in id: UUID) -> Bool {
        guard let row = rows(for: id).first(where: { $0.id == chapter }) else {
            return fail("This shared chapter is no longer waiting")
        }
        if selected {
            guard row.isReady else {
                return fail("This chapter is not ready. Review its episode match first")
            }
            guard !row.held else {
                return fail("Release this chapter from hold before selecting it")
            }
        }
        return update { next in
            var group = next.group(id)
            group.selected.removeAll { $0 == chapter }
            if selected { group.selected.append(chapter) }
            next.setGroup(group)
        }
    }

    @discardableResult
    public func selectReady(in id: UUID, onlyPreviewed: Bool = false) -> Bool {
        let chosen = rows(for: id).filter {
            $0.isReady && !$0.held && (!onlyPreviewed || $0.previewed)
        }.map { $0.id }
        guard !chosen.isEmpty else {
            return fail(onlyPreviewed ? "No previewed chapters are ready to select" : "No chapters are ready to select")
        }
        return update { next in
            var group = next.group(id)
            group.selected = chosen
            next.setGroup(group)
        }
    }

    @discardableResult
    public func clearSelection(in id: UUID) -> Bool {
        update { next in
            var group = next.group(id)
            group.selected = []
            next.setGroup(group)
        }
    }

    @discardableResult
    public func setHeld(_ held: Bool, chapters: Set<Int>, in id: UUID) -> Bool {
        guard let playlists, !playlists.loadFailed,
              let pending = playlists.pendingImport(id) else {
            return fail("This pending import is no longer available")
        }
        guard !chapters.isEmpty, chapters.isSubset(of: Set(pending.pendingChapters)) else {
            return fail("Choose chapters that are still waiting")
        }
        let saved = update { next in
            var group = next.group(id)
            group.held.removeAll { chapters.contains($0) }
            if held {
                group.held.append(contentsOf: chapters)
                group.selected.removeAll { chapters.contains($0) }
            }
            next.setGroup(group)
        }
        guard saved else { return false }
        if held, let preview, preview.pendingID == id, chapters.contains(preview.chapter) {
            stopPreview()
        }
        let count = chapters.count
        statusText = held
            ? "Kept \(count) \(count == 1 ? "chapter" : "chapters") for later"
            : "Released \(count) held \(count == 1 ? "chapter" : "chapters")"
        return true
    }

    @discardableResult
    public func addSelected(from id: UUID, displayed: [SharedChapterBannerRow]? = nil) -> Bool {
        guard let playlists, let player else {
            return fail("The player is not available")
        }
        guard !playlists.loadFailed else {
            return fail("Recover the saved chapter playlists before making changes")
        }
        guard !loadFailed else {
            return fail("Recover the saved shared chapter choices before making changes")
        }
        guard var pending = playlists.pendingImport(id) else {
            return fail("This pending import is no longer available")
        }
        let group = state.group(id)
        let selected = Set(group.selected).intersection(pending.pendingChapters).subtracting(group.held)
        guard !selected.isEmpty else {
            return fail("Select at least one chapter to add")
        }
        let library = playlists.sharedPlaylistLocalEpisodes(player: player)
        let matches = pending.automaticMatches(in: library)
        let current = pending.bannerPlan(library: library, chapters: selected)
        let resolved = current.resolutions.filter { selected.contains($0.id) && $0.entry != nil }
        guard resolved.count == selected.count else {
            return fail("Some selected chapters are no longer available. Check your selection")
        }
        if let displayed {
            for resolution in resolved {
                guard let shown = displayed.first(where: { $0.id == resolution.id }),
                      sharedChapterEntriesMatch(shown.entry, resolution.entry) else {
                    return fail("Your library changed. Check the updated chapters and add them again")
                }
            }
        }

        let choice = destination(for: id)
        let originalTarget = pending.playlistID
        var next = playlists.saved
        let targetIndex: Int
        switch choice {
        case .original:
            guard let index = next.playlists.firstIndex(where: { $0.id == originalTarget }) else {
                return fail("The destination playlist was deleted. Choose another destination")
            }
            targetIndex = index
        case .existing(let playlistID):
            guard let index = next.playlists.firstIndex(where: { $0.id == playlistID }) else {
                return fail("The destination playlist was deleted. Choose another destination")
            }
            targetIndex = index
        case .newPlaylist(let name):
            do {
                let valid = try playlists.validatedName(name)
                var created = ChapterPlaylist(name: valid)
                created.repeats = pending.shared.repeats
                created.pausesBetweenChapters = pending.shared.pausesBetweenChapters
                next.playlists.append(created)
                targetIndex = next.playlists.count - 1
            } catch {
                return fail(error.localizedDescription)
            }
        }

        let targetID = next.playlists[targetIndex].id
        let active = playlists.isActive && playlists.activePlaylistID == targetID
        if active {
            playlists.capturePosition()
            guard let refreshed = playlists.saved.playlists.first(where: { $0.id == targetID }) else {
                return fail("The destination playlist was deleted. Choose another destination")
            }
            next.playlists[targetIndex].checkpoint = refreshed.checkpoint
        }
        let before = playlists.saved

        for chapter in pending.shared.chapters where selected.contains(chapter.id) {
            if let match = matches[chapter.episode], let trackID = match.trackID {
                pending.episodeLinks.removeAll { $0.episode == chapter.episode }
                pending.episodeLinks.append(PendingEpisodeLink(
                    episode: chapter.episode, trackID: trackID, offset: match.offset
                ))
            }
        }

        let result: PendingChapterImportResult
        let placement: PendingChapterPlacement = state.addToEnd ? .end : .originalOrder
        if targetID == originalTarget {
            result = pending.apply(
                plan: current,
                to: &next.playlists[targetIndex],
                placement: placement,
                skipDuplicates: pending.skipDuplicates,
                preserveCheckpoint: active
            )
        } else {
            var alternate = pending
            alternate.playlistID = targetID
            alternate.anchors = []
            alternate.restorePosition = false
            result = alternate.apply(
                plan: current,
                to: &next.playlists[targetIndex],
                placement: placement,
                skipDuplicates: pending.skipDuplicates,
                preserveCheckpoint: true
            )
            pending.pendingChapters = alternate.pendingChapters
            if let checkpoint = pending.shared.checkpoint, selected.contains(checkpoint.chapter) {
                pending.restorePosition = false
            }
        }

        playlists.storePendingImports(
            playlists.pendingChapterImports.map { $0.id == id ? pending : $0 },
            in: &next
        )
        next.selectedID = targetID

        var message = "Added \(result.added.count) shared \(result.added.count == 1 ? "chapter" : "chapters") to \(next.playlists[targetIndex].name)"
        if result.duplicates > 0 {
            message += ". \(result.duplicates) already in the playlist"
        }
        if !pending.pendingChapters.isEmpty {
            message += ". \(pending.pendingChapters.count) still waiting"
        }
        return commitChange(
            next, before: before, id: id, removed: selected,
            message: message, playlists: playlists
        )
    }

    @discardableResult
    public func skip(_ chapters: Set<Int>, from id: UUID) -> Bool {
        guard let playlists, !playlists.loadFailed else {
            return fail("Recover the saved chapter playlists before making changes")
        }
        guard !loadFailed else {
            return fail("Recover the saved shared chapter choices before making changes")
        }
        guard var pending = playlists.pendingImport(id) else {
            return fail("This pending import is no longer available")
        }
        guard !chapters.isEmpty, chapters.isSubset(of: Set(pending.pendingChapters)) else {
            return fail("Choose chapters that are still waiting")
        }
        pending.discard(chapters)
        let before = playlists.saved
        var next = before
        playlists.storePendingImports(
            playlists.pendingChapterImports.map { $0.id == id ? pending : $0 },
            in: &next
        )
        let count = chapters.count
        return commitChange(
            next, before: before, id: id, removed: chapters,
            message: "Skipped \(count) shared \(count == 1 ? "chapter" : "chapters")",
            playlists: playlists
        )
    }

    private func commitChange(
        _ next: ChapterPlaylistState,
        before: ChapterPlaylistState,
        id: UUID,
        removed: Set<Int>,
        message: String,
        playlists: ChapterPlaylistModel
    ) -> Bool {
        let choicesBefore = state
        var choicesAfter = state
        choicesAfter.prune(using: next.pendingImports ?? [])
        do {
            try store?.save(choicesAfter)
        } catch {
            return fail("Could not save shared chapter choices: \(error.localizedDescription)")
        }
        guard playlists.commit(next) else {
            let reason = playlists.errorText ?? "Could not save the chapter playlist"
            do {
                try store?.save(choicesBefore)
            } catch {
                return fail(reason + ". Could not restore the previous chapter choices: \(error.localizedDescription)")
            }
            return fail(reason)
        }
        state = choicesAfter
        playlists.reconcilePlayback(before: before)
        if let preview, preview.pendingID == id, removed.contains(preview.chapter) {
            stopPreview()
        }
        undoRecord = UndoRecord(
            before: before,
            after: playlists.saved,
            choicesBefore: choicesBefore,
            choicesAfter: choicesAfter
        )
        if playlists.pendingImport(id) == nil {
            destinations[id] = nil
        }
        errorText = nil
        statusText = message
        playlists.statusText = message
        alerts?.refresh(force: true)
        return true
    }

    @discardableResult
    public func undo() -> Bool {
        guard let playlists, let record = undoRecord else {
            return fail("There is no shared chapter change to undo")
        }
        guard !playlists.loadFailed, playlists.saved == record.after,
              state == record.choicesAfter else {
            undoRecord = nil
            return fail("The playlists or chapter choices changed afterward. Use the chapter playlist undo instead")
        }
        do {
            try store?.save(record.choicesBefore)
        } catch {
            return fail("Could not restore shared chapter choices: \(error.localizedDescription)")
        }
        guard playlists.commit(record.before) else {
            let reason = playlists.errorText ?? "Could not undo the shared chapter change"
            do {
                try store?.save(record.choicesAfter)
            } catch {
                return fail(reason + ". Could not restore chapter choices: \(error.localizedDescription)")
            }
            return fail(reason)
        }
        state = record.choicesBefore
        undoRecord = nil
        playlists.reconcilePlayback(before: record.after)
        errorText = nil
        statusText = "Restored the shared chapters and your previous choices"
        alerts?.refresh(force: true)
        return true
    }

    @discardableResult
    public func startPreview(chapter: Int, in id: UUID) -> Bool {
        guard let player, let playlists, !playlists.loadFailed else {
            return fail("The player is not available")
        }
        guard let row = rows(for: id).first(where: { $0.id == chapter }),
              let entry = row.entry else {
            return fail("This chapter is not ready to preview")
        }
        guard let track = player.batchTranscriptChapterTrack(entry.trackID) else {
            return fail("This episode is no longer in your library")
        }
        if let reason = entry.unavailableReason(track: track) {
            return fail(reason)
        }

        let switching = preview != nil
        let previousResume = shouldResume
        let previousTrack = resumeTrackID
        if switching {
            finishPreview(resume: false)
        }

        let audio = makeEngine()
        engine = audio
        do {
            try audio.load(url: track.url)
        } catch {
            restoreAfterFailedPreview(switching: switching, resume: previousResume, trackID: previousTrack, player: player)
            return fail("Could not open \(track.title) for preview. Check that the audio file exists and can be played")
        }
        guard audio.duration.isFinite, audio.duration > entry.startTime else {
            audio.stop()
            restoreAfterFailedPreview(switching: switching, resume: previousResume, trackID: previousTrack, player: player)
            return fail("The audio file ends before this chapter starts")
        }

        let chapterEnd = min(entry.endTime, audio.duration)
        let end = state.previewLength.endTime(start: entry.startTime, chapterEnd: chapterEnd)
        audio.currentTime = entry.startTime
        audio.rate = entry.playbackRate ?? 1
        audio.volume = player.volume

        var resume = switching ? previousResume : false
        var mainTrack = switching ? previousTrack : player.currentTrack?.id
        if player.isPlaying {
            if playlists.isActive { playlists.capturePosition() }
            _ = player.controller.pause()
            player.refresh()
            resume = true
            mainTrack = player.currentTrack?.id
        }

        guard audio.play() else {
            audio.stop()
            restoreAfterFailedPreview(switching: true, resume: resume, trackID: mainTrack, player: player)
            return fail("Could not start the preview of \(row.title)")
        }

        shouldResume = resume
        resumeTrackID = mainTrack
        previewPlayer = player
        preview = SharedChapterActivePreview(
            pendingID: id,
            chapter: chapter,
            trackID: track.id,
            title: row.title,
            start: entry.startTime,
            end: end,
            chapterEnd: chapterEnd,
            position: entry.startTime,
            paused: false
        )
        errorText = nil
        let recorded = update { next in
            var group = next.group(id)
            if !group.previewed.contains(chapter) {
                group.previewed.append(chapter)
            }
            next.setGroup(group)
        }
        if !recorded {
            statusText = "Preview is playing, but the preview history could not be saved"
        }
        startMonitoring()
        return true
    }

    private func restoreAfterFailedPreview(
        switching: Bool,
        resume: Bool,
        trackID: UUID?,
        player: PlayerViewModel
    ) {
        shouldResume = false
        resumeTrackID = nil
        if switching && resume && state.resumeMainPlayback,
           !player.isPlaying, player.currentTrack?.id == trackID {
            _ = player.controller.play()
            player.refresh()
        }
    }

    public func togglePreviewPause() {
        guard var current = preview, let engine else { return }
        if current.paused {
            if let player = previewPlayer, player.isPlaying {
                finishPreview(resume: false)
                return
            }
            guard engine.play() else {
                finishPreview(resume: true)
                errorText = "Could not continue the preview"
                return
            }
            current.paused = false
        } else {
            engine.pause()
            if engine.currentTime.isFinite {
                current.position = min(current.end, max(current.start, engine.currentTime))
            }
            current.paused = true
        }
        preview = current
    }

    @discardableResult
    public func seekPreview(to position: TimeInterval) -> Bool {
        guard var current = preview, let engine else { return false }
        guard position.isFinite, position >= current.start, position < current.end else {
            return fail("Choose a position within the preview")
        }
        engine.currentTime = position
        current.position = position
        preview = current
        return true
    }

    public func checkPreview() {
        guard var current = preview, let engine else { return }
        guard let player = previewPlayer,
              player.batchTranscriptChapterTrack(current.trackID) != nil else {
            finishPreview(resume: false)
            errorText = "The preview stopped because the episode is no longer available"
            return
        }
        if player.isPlaying {
            finishPreview(resume: false)
            return
        }
        guard let playlists, playlists.pendingImport(current.pendingID)?.pendingChapters.contains(current.chapter) == true else {
            finishPreview(resume: true)
            return
        }
        if current.paused { return }
        let time = engine.currentTime
        if !time.isFinite || time >= current.end || !engine.isPlaying {
            finishPreview(resume: true)
            return
        }
        current.position = max(current.start, time)
        if preview != current { preview = current }
    }

    public func stopPreview(resume: Bool = true) {
        finishPreview(resume: resume)
    }

    private func startMonitoring() {
        monitor?.cancel()
        monitor = nil
        guard automaticMonitoring else { return }
        monitor = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: 100_000_000)
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                self.checkPreview()
                if self.preview == nil { return }
            }
        }
    }

    private func finishPreview(resume: Bool) {
        monitor?.cancel()
        monitor = nil
        guard preview != nil else { return }
        engine?.stop()
        preview = nil
        let owner = previewPlayer
        previewPlayer = nil
        let shouldContinue = shouldResume && resume && state.resumeMainPlayback
        let trackID = resumeTrackID
        shouldResume = false
        resumeTrackID = nil
        if shouldContinue, let owner, !owner.isPlaying, owner.currentTrack?.id == trackID {
            _ = owner.controller.play()
            owner.refresh()
        }
    }

    public func clearError() {
        if !loadFailed { errorText = nil }
    }

    public func dismissMessages() {
        statusText = nil
        if !loadFailed { errorText = nil }
        undoRecord = nil
    }

    private func update(_ change: (inout SharedChapterBannerState) -> Void) -> Bool {
        guard !loadFailed else {
            return fail("Recover the saved shared chapter choices before making changes")
        }
        var next = state
        if let playlists, !playlists.loadFailed {
            next.prune(using: playlists.pendingChapterImports)
        }
        change(&next)
        guard next != state else {
            errorText = nil
            return true
        }
        do {
            try store?.save(next)
            state = next
            errorText = nil
            return true
        } catch {
            return fail("Could not save shared chapter choices: \(error.localizedDescription)")
        }
    }

    @discardableResult
    private func fail(_ message: String) -> Bool {
        errorText = message
        return false
    }
}
