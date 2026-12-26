import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public var miniPlayerChapterRows: [MiniPlayerChapterRow] {
        guard let track = currentTrack else { return [] }
        let skipped = Set(currentTrackChapters.filter { isChapterSkipped($0) }.map(\.id))
        let engineDuration = controller.duration
        let trackDuration = engineDuration > 0 ? engineDuration : track.duration
        return MiniPlayerChapterPicker.rows(
            chapters: allKnownChapters,
            trackID: track.id,
            position: controller.currentTime,
            duration: trackDuration,
            skippedIDs: skipped
        )
    }

    public var miniPlayerHasChapters: Bool {
        !miniPlayerChapterRows.isEmpty
    }

    public var miniPlayerChapterEmptyText: String? {
        if currentTrack == nil { return MiniPlayerChapterText.noTrack }
        if miniPlayerChapterRows.isEmpty { return MiniPlayerChapterText.noChapters }
        return nil
    }

    public var miniPlayerCurrentChapterRow: MiniPlayerChapterRow? {
        miniPlayerChapterRows.first { $0.isCurrent }
    }

    public var miniPlayerChapterPositionText: String? {
        let rows = miniPlayerChapterRows
        guard !rows.isEmpty else { return nil }
        let index = rows.firstIndex { $0.isCurrent }
        return MiniPlayerChapterText.positionText(currentIndex: index, count: rows.count)
    }

    public var miniPlayerChapterHeadlineText: String? {
        guard !miniPlayerChapterRows.isEmpty else { return nil }
        return miniPlayerCurrentChapterRow?.title ?? MiniPlayerChapterText.beforeFirstChapter
    }

    public var miniPlayerChapterButtonHelp: String {
        MiniPlayerChapterText.buttonHelp(
            currentTitle: miniPlayerCurrentChapterRow?.title,
            hasTrack: currentTrack != nil,
            hasChapters: miniPlayerHasChapters
        )
    }

    public var canJumpToPreviousChapterFromMiniPlayer: Bool {
        miniPlayerHasChapters && canJumpToPreviousChapter && miniPlayerCanSeek
    }

    public var canJumpToNextChapterFromMiniPlayer: Bool {
        miniPlayerHasChapters && canJumpToNextChapter && miniPlayerCanSeek
    }

    public func canJumpToMiniPlayerChapter(_ chapterID: UUID) -> Bool {
        miniPlayerCanSeek && miniPlayerChapterRows.contains { $0.id == chapterID }
    }

    @discardableResult
    public func jumpToMiniPlayerChapter(_ chapterID: UUID) -> Bool {
        guard currentTrack != nil else {
            miniPlayerChapterStatusText = MiniPlayerChapterText.needsTrackToJump
            touch()
            return false
        }
        guard let track = currentTrack,
              let chapter = ChapterIndex.chapters(allKnownChapters, for: track.id).first(where: { $0.id == chapterID }) else {
            miniPlayerChapterStatusText = MiniPlayerChapterText.missingChapter
            touch()
            return false
        }
        let wasCurrent = activeChapter?.id == chapter.id
        guard jump(toChapter: chapter) else {
            miniPlayerChapterStatusText = MiniPlayerChapterText.jumpFailed
            touch()
            return false
        }
        miniPlayerChapterStatusText = wasCurrent
            ? MiniPlayerChapterText.restartedStatus(title: chapter.title)
            : MiniPlayerChapterText.jumpedStatus(title: chapter.title)
        touch()
        return true
    }

    @discardableResult
    public func jumpToPreviousChapterFromMiniPlayer() -> Bool {
        guard currentTrack != nil else {
            miniPlayerChapterStatusText = MiniPlayerChapterText.needsTrackToJump
            touch()
            return false
        }
        guard let track = currentTrack,
              let destination = ChapterIndex.previousChapter(
                in: allKnownChapters,
                trackID: track.id,
                before: controller.currentTime
              ) else {
            miniPlayerChapterStatusText = miniPlayerHasChapters
                ? MiniPlayerChapterText.noEarlierChapter
                : MiniPlayerChapterText.noChapters
            touch()
            return false
        }
        let restartsCurrent = destination.id == activeChapter?.id
        guard miniPlayerCanSeek, jumpToPreviousChapter() else {
            miniPlayerChapterStatusText = MiniPlayerChapterText.jumpFailed
            touch()
            return false
        }
        miniPlayerChapterStatusText = restartsCurrent
            ? MiniPlayerChapterText.restartedStatus(title: destination.title)
            : MiniPlayerChapterText.jumpedStatus(title: destination.title)
        touch()
        return true
    }

    @discardableResult
    public func jumpToNextChapterFromMiniPlayer() -> Bool {
        guard currentTrack != nil else {
            miniPlayerChapterStatusText = MiniPlayerChapterText.needsTrackToJump
            touch()
            return false
        }
        guard let track = currentTrack,
              let destination = ChapterIndex.nextChapter(
                in: allKnownChapters,
                trackID: track.id,
                after: controller.currentTime
              ) else {
            miniPlayerChapterStatusText = miniPlayerHasChapters
                ? MiniPlayerChapterText.noLaterChapter
                : MiniPlayerChapterText.noChapters
            touch()
            return false
        }
        guard miniPlayerCanSeek, jumpToNextChapter() else {
            miniPlayerChapterStatusText = MiniPlayerChapterText.jumpFailed
            touch()
            return false
        }
        miniPlayerChapterStatusText = MiniPlayerChapterText.jumpedStatus(title: destination.title)
        touch()
        return true
    }

    public func dismissMiniPlayerChapterStatus() {
        guard miniPlayerChapterStatusText != nil else { return }
        miniPlayerChapterStatusText = nil
        touch()
    }
}
