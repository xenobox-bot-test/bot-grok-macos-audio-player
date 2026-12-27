import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    func loadSkippedChaptersFromStore() {
        guard let libraryStore else { return }
        skippedChapters = SkippedChapterLog.normalized(libraryStore.loadSkippedChapters())
    }

    private func persistSkippedChapters() {
        libraryStore?.saveSkippedChapters(skippedChapters)
    }

    func dropSkippedChaptersForTracksNoLongerPresent() {
        let present = Set(library.map(\.id) + controller.queue.map(\.id))
        let kept = SkippedChapterLog.droppingMarks(notIn: present, from: skippedChapters)
        guard kept != skippedChapters else { return }
        skippedChapters = kept
        persistSkippedChapters()
    }

    public func isChapterSkipped(_ chapter: Chapter) -> Bool {
        SkippedChapterLog.contains(chapter, in: skippedChapters)
    }

    public func chapterSkipMenuTitle(_ chapter: Chapter) -> String {
        isChapterSkipped(chapter) ? "Stop Skipping This Chapter" : "Skip This Chapter"
    }

    public func chapterSkipButtonHelp(_ chapter: Chapter) -> String {
        isChapterSkipped(chapter) ? "Stop skipping \(chapter.title)" : "Skip \(chapter.title) during playback"
    }

    @discardableResult
    public func toggleChapterSkip(_ chapter: Chapter) -> Bool {
        guard currentTrackChapters.contains(where: { $0.id == chapter.id }) else { return false }
        let wasSkipped = isChapterSkipped(chapter)
        skippedChapters = SkippedChapterLog.toggling(chapter, in: skippedChapters)
        persistSkippedChapters()
        chapterSkipStatus = wasSkipped ? "Will play \(chapter.title)" : "Will skip \(chapter.title)"
        heldSkippedChapterRun = nil
        touch()
        return true
    }

    public var currentTrackSkippedChapterCount: Int {
        currentTrackChapters.filter { isChapterSkipped($0) }.count
    }

    public var skippedChapterCountText: String? {
        let count = currentTrackSkippedChapterCount
        guard count > 0 else { return nil }
        return count == 1 ? "1 skipped chapter" : "\(count) skipped chapters"
    }

    private var chapterSkipDuration: TimeInterval {
        guard let current = controller.currentTrack else { return 0 }
        return controller.duration > 0 ? controller.duration : current.duration
    }

    private func plannedChapterSkip(at time: TimeInterval) -> ChapterSkipTarget? {
        guard let track = currentTrack else { return nil }
        return ChapterSkipPlanner.target(
            at: time,
            chapters: allKnownChapters,
            trackID: track.id,
            marks: skippedChapters,
            duration: chapterSkipDuration
        )
    }

    @discardableResult
    func skipMarkedChapterIfNeeded() -> Bool {
        if controller.chapterPlaylistFinishHandler != nil { return false }
        let seeked = controller.userSeekCount != observedChapterSkipSeekCount
        observedChapterSkipSeekCount = controller.userSeekCount
        guard let track = currentTrack else {
            heldSkippedChapterRun = nil
            return false
        }
        if let held = heldSkippedChapterRun, held.trackID != track.id {
            heldSkippedChapterRun = nil
        }
        let planned = plannedChapterSkip(at: controller.currentTime)
        if seeked {
            heldSkippedChapterRun = planned.map { HeldSkippedChapterRun(trackID: track.id, runStart: $0.runStart) }
            return false
        }
        guard let target = planned else {
            heldSkippedChapterRun = nil
            return false
        }
        if let held = heldSkippedChapterRun {
            if abs(held.runStart - target.runStart) < SkippedChapterLog.matchTolerance {
                return false
            }
            heldSkippedChapterRun = nil
        }
        guard controller.isPlaying, !controller.segmentLoop.isActive, !controller.chapterRepeat.isActive else { return false }
        guard controller.movePlayheadForAutomaticSkip(to: target.destination) else { return false }
        chapterSkipStatus = target.statusText
        chapterSkipCount += 1
        return true
    }
}

struct HeldSkippedChapterRun: Equatable {
    var trackID: UUID
    var runStart: TimeInterval
}
