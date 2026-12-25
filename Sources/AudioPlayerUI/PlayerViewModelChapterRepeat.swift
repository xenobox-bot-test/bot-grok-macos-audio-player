import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    private var chapterRepeatDuration: TimeInterval {
        guard let current = controller.currentTrack else { return 0 }
        return controller.duration > 0 ? controller.duration : current.duration
    }

    private var currentChapterRepeatRange: ChapterRepeatRange? {
        guard let track = currentTrack else { return nil }
        return ChapterRepeatPlanner.range(
            chapters: allKnownChapters,
            trackID: track.id,
            at: controller.currentTime,
            duration: chapterRepeatDuration
        )
    }

    public var isChapterRepeatActive: Bool { controller.chapterRepeat.isActive }

    public var chapterRepeatRange: ChapterRepeatRange? { controller.chapterRepeat.range }

    public var chapterRepeatLoopCount: Int { controller.chapterRepeat.completedLoopCount }

    public var canToggleChapterRepeat: Bool {
        if isChapterRepeatActive { return true }
        guard let track = currentTrack, !isFailedTrack(track.id) else { return false }
        switch state {
        case .playing, .paused, .stopped: break
        case .idle, .loading, .failed: return false
        }
        return currentChapterRepeatRange != nil
    }

    public var chapterRepeatButtonTitle: String {
        isChapterRepeatActive ? "Repeat Chapter On" : "Repeat Chapter"
    }

    public var chapterRepeatButtonHelp: String {
        if let text = chapterRepeatStatusText { return text }
        if currentTrackChapters.isEmpty { return "Add chapters to repeat one of them" }
        return "Repeat the current chapter until turned off"
    }

    public var chapterRepeatStatusText: String? {
        guard let range = controller.chapterRepeat.range else { return nil }
        let span = "\(TimeFormatting.clock(range.chapterStart)) to \(TimeFormatting.clock(range.chapterEnd))"
        let loops = controller.chapterRepeat.completedLoopCount
        let base = "Repeating \(range.displayTitle) (\(span))"
        if loops == 0 { return base }
        return loops == 1 ? "\(base), looped once" : "\(base), looped \(loops) times"
    }

    public var chapterRepeatStartProgress: Double? {
        guard controller.duration > 0, let range = controller.chapterRepeat.range else { return nil }
        return min(max(range.chapterStart / controller.duration, 0), 1)
    }

    public var chapterRepeatEndProgress: Double? {
        guard controller.duration > 0, let range = controller.chapterRepeat.range else { return nil }
        return min(max(range.chapterEnd / controller.duration, 0), 1)
    }

    @discardableResult
    public func toggleChapterRepeat() -> Bool {
        if isChapterRepeatActive {
            stopChapterRepeat()
            return true
        }
        guard canToggleChapterRepeat, let range = currentChapterRepeatRange else { return false }
        guard controller.startChapterRepeat(range) else { return false }
        observedChapterRepeatSeekCount = controller.userSeekCount
        chapterRepeatChangeStatus = "Repeating \(range.displayTitle)"
        touch()
        return true
    }

    public func stopChapterRepeat() {
        guard isChapterRepeatActive else { return }
        let title = controller.chapterRepeat.range?.displayTitle
        controller.clearChapterRepeat()
        chapterRepeatChangeStatus = title.map { "Stopped repeating \($0)" } ?? "Chapter repeat off"
        touch()
    }

    public func canRepeatChapter(_ chapter: Chapter) -> Bool {
        guard let track = currentTrack, chapter.trackID == track.id, !isFailedTrack(track.id) else { return false }
        switch state {
        case .playing, .paused, .stopped: break
        case .idle, .loading, .failed: return false
        }
        return currentTrackChapters.contains { $0.id == chapter.id }
    }

    public func isChapterBeingRepeated(_ chapter: Chapter) -> Bool {
        guard let range = controller.chapterRepeat.range, range.trackID == chapter.trackID else { return false }
        return abs(range.chapterStart - chapter.startTime) <= ChapterRepeat.boundaryTolerance
    }

    public func chapterRepeatMenuTitle(_ chapter: Chapter) -> String {
        isChapterBeingRepeated(chapter) ? "Stop Repeating This Chapter" : "Repeat This Chapter"
    }

    @discardableResult
    public func toggleChapterRepeat(for chapter: Chapter) -> Bool {
        guard canRepeatChapter(chapter) else { return false }
        if isChapterBeingRepeated(chapter) {
            stopChapterRepeat()
            return true
        }
        guard let range = ChapterRepeatPlanner.range(of: chapter, chapters: allKnownChapters, duration: chapterRepeatDuration) else { return false }
        if !range.contains(controller.currentTime) {
            guard seek(to: range.chapterStart) else { return false }
        }
        guard controller.startChapterRepeat(range) else { return false }
        observedChapterRepeatSeekCount = controller.userSeekCount
        chapterRepeatChangeStatus = "Repeating \(range.displayTitle)"
        touch()
        return true
    }

    private func followChapterRepeatAfterSeekOrEdit() {
        guard let range = controller.chapterRepeat.range else { return }
        guard let track = currentTrack, track.id == range.trackID else {
            controller.clearChapterRepeat()
            chapterRepeatChangeStatus = nil
            return
        }
        let seeked = controller.userSeekCount != observedChapterRepeatSeekCount
        observedChapterRepeatSeekCount = controller.userSeekCount
        if seeked, !range.contains(controller.currentTime) {
            if let moved = currentChapterRepeatRange, controller.startChapterRepeat(moved) {
                chapterRepeatChangeStatus = "Repeating \(moved.displayTitle)"
            } else {
                controller.clearChapterRepeat()
                chapterRepeatChangeStatus = "Chapter repeat off"
            }
            return
        }
        let kept = ChapterRepeatPlanner.range(
            chapters: allKnownChapters,
            keepingChapterStartingAt: range.chapterStart,
            trackID: range.trackID,
            duration: chapterRepeatDuration
        )
        if let kept {
            if kept != range {
                controller.updateChapterRepeatBounds(kept)
            }
        } else if let moved = currentChapterRepeatRange {
            controller.updateChapterRepeatBounds(moved)
        } else {
            controller.clearChapterRepeat()
            chapterRepeatChangeStatus = "Chapter repeat off"
        }
    }

    @discardableResult
    func repeatChapterIfNeeded() -> Bool {
        guard isChapterRepeatActive else { return false }
        followChapterRepeatAfterSeekOrEdit()
        guard isChapterRepeatActive else { return false }
        let returned = controller.returnPlayheadToChapterRepeatStartIfBehind()
        guard controller.isPlaying else { return returned }
        if controller.segmentLoop.isActive {
            controller.clearChapterRepeat()
            return false
        }
        let before = controller.chapterRepeat.completedLoopCount
        let looped = controller.enforceChapterRepeat()
        if looped, let range = controller.chapterRepeat.range, controller.chapterRepeat.completedLoopCount != before {
            chapterRepeatChangeStatus = "Repeated \(range.displayTitle)"
        }
        return looped || returned
    }
}
