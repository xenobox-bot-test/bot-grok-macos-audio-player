import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelEdgeCaseTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var song: AudioTrack!
    private var episode: AudioTrack!
    private var news: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", duration: 300, kind: .music)
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/ep.m4a"), title: "Episode", duration: 300, kind: .podcast)
        news = AudioTrack(url: URL(fileURLWithPath: "/lib/news.m4a"), title: "News", duration: 300, kind: .podcast)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [song, episode, news], currentTrackID: song.id),
            engine: engine
        )
        model = PlayerViewModel(
            library: [song, episode, news],
            controller: controller,
            chapters: [
                Chapter(trackID: song.id, title: "Song Intro", startTime: 0),
                Chapter(trackID: song.id, title: "Song Main", startTime: 100),
                Chapter(trackID: episode.id, title: "Episode Intro", startTime: 0),
                Chapter(trackID: episode.id, title: "Episode Main", startTime: 50)
            ],
            bookmarks: [
                Bookmark(trackID: song.id, title: "Song mark", time: 20),
                Bookmark(trackID: episode.id, title: "Episode mark", time: 30)
            ]
        )
    }

    func testSwitchingTracksUpdatesChaptersAndBookmarks() {
        model.selectQueueTrack(id: song.id)
        XCTAssertEqual(model.currentTrackChapters.map(\.title), ["Song Intro", "Song Main"])
        XCTAssertEqual(model.currentTrackBookmarks.map(\.title), ["Song mark"])
        model.next()
        XCTAssertEqual(model.currentTrack, episode)
        XCTAssertEqual(model.currentTrackChapters.map(\.title), ["Episode Intro", "Episode Main"])
        XCTAssertEqual(model.currentTrackBookmarks.map(\.title), ["Episode mark"])
        XCTAssertEqual(model.activeChapter?.title, "Episode Intro")
    }

    func testTrackWithoutChaptersShowsEmptyChapterList() {
        model.selectQueueTrack(id: news.id)
        XCTAssertTrue(model.currentTrackChapters.isEmpty)
        XCTAssertNil(model.activeChapter)
        XCTAssertFalse(model.jumpToNextChapter())
    }

    func testReorderingQueueKeepsCurrentTrackAndPlayback() {
        model.selectQueueTrack(id: episode.id)
        model.togglePlayPause()
        XCTAssertTrue(model.moveInQueue(from: 1, to: 0))
        XCTAssertEqual(model.queue.map(\.title), ["Episode", "Song", "News"])
        XCTAssertEqual(model.currentTrack, episode)
        XCTAssertTrue(model.isPlaying)
    }

    func testRemovingCurrentPausedTrackSelectsFollowingTrackAndResetsState() {
        model.selectQueueTrack(id: episode.id)
        XCTAssertTrue(model.removeFromQueue(trackID: episode.id))
        XCTAssertEqual(model.currentTrack, news)
        XCTAssertEqual(model.state, .idle)
    }

    func testRemovingCurrentLastTrackWhilePlayingContinuesWithPreviousTrack() {
        model.selectQueueTrack(id: news.id)
        model.togglePlayPause()
        XCTAssertTrue(model.removeFromQueue(trackID: news.id))
        XCTAssertEqual(model.currentTrack, episode)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.state, .playing)
    }

    func testRemovingEveryTrackClearsChapterAndBookmarkViews() {
        model.selectQueueTrack(id: song.id)
        for track in [song!, episode!, news!] {
            model.removeFromQueue(trackID: track.id)
        }
        XCTAssertTrue(model.queue.isEmpty)
        XCTAssertNil(model.currentTrack)
        XCTAssertTrue(model.currentTrackChapters.isEmpty)
        XCTAssertTrue(model.currentTrackBookmarks.isEmpty)
    }

    func testDeletedBookmarkDoesNotReappearAfterTrackSwitch() {
        model.selectQueueTrack(id: song.id)
        let mark = model.currentTrackBookmarks[0]
        XCTAssertTrue(model.removeBookmark(id: mark.id))
        model.next()
        model.previous()
        XCTAssertTrue(model.currentTrackBookmarks.isEmpty)
    }

    func testBookmarkAddedOnOneTrackIsNotVisibleOnAnother() {
        model.selectQueueTrack(id: news.id)
        model.seek(to: 10)
        XCTAssertNotNil(model.addBookmarkAtCurrentTime())
        XCTAssertEqual(model.currentTrackBookmarks.count, 1)
        model.seek(to: 0)
        model.previous()
        XCTAssertEqual(model.currentTrackBookmarks.map(\.title), ["Episode mark"])
    }

    func testJumpToChapterKeepsPlayingState() {
        model.selectQueueTrack(id: song.id)
        model.togglePlayPause()
        XCTAssertTrue(model.jump(toChapter: model.currentTrackChapters[1]))
        XCTAssertEqual(model.currentTime, 100)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.activeChapter?.title, "Song Main")
    }

    func testSeekToProgressClampsNegativeFractionToStart() {
        model.selectQueueTrack(id: song.id)
        model.seek(to: 120)
        XCTAssertTrue(model.seek(toProgress: -1))
        XCTAssertEqual(model.currentTime, 0)
    }

    func testSeekToProgressBeforeLoadIsRejected() {
        XCTAssertFalse(model.seek(toProgress: 0.5))
    }

    func testQueueSectionReflectsQueueEdits() {
        model.select(section: .queue)
        model.removeFromQueue(trackID: song.id)
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Episode", "News"])
        model.searchText = "news"
        XCTAssertEqual(model.visibleTracks.map(\.title), ["News"])
    }

    func testEnqueueTrackNotInLibrary() {
        let extra = AudioTrack(url: URL(fileURLWithPath: "/lib/extra.mp3"), title: "Extra")
        XCTAssertTrue(model.enqueue(extra))
        XCTAssertEqual(model.queue.last, extra)
        XCTAssertFalse(model.library.contains(extra))
    }

    func testRefreshIncrementsRevision() {
        let before = model.revision
        model.refresh()
        XCTAssertEqual(model.revision, before + 1)
    }

    private func layout<V: View>(_ view: V, size: NSSize) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.size, size)
    }

    func testViewsLayoutAtSmallAndLargeSizes() {
        model.selectQueueTrack(id: song.id)
        for size in [NSSize(width: 320, height: 240), NSSize(width: 1600, height: 1000)] {
            layout(AudioPlayerRootView(model: model), size: size)
            layout(PlaybackQueueView(model: model), size: size)
            layout(ChaptersAndBookmarksView(model: model), size: size)
            layout(PlayerControlBar(model: model), size: size)
        }
    }

    func testViewsLayoutInPlayingPausedFailedAndEmptyStates() {
        model.selectQueueTrack(id: song.id)
        model.togglePlayPause()
        layout(AudioPlayerRootView(model: model), size: NSSize(width: 900, height: 600))
        model.togglePlayPause()
        layout(AudioPlayerRootView(model: model), size: NSSize(width: 900, height: 600))

        engine.missingURLs = [episode.url]
        model.selectQueueTrack(id: episode.id)
        XCTAssertEqual(model.state, .failed(.fileNotFound))
        layout(AudioPlayerRootView(model: model), size: NSSize(width: 900, height: 600))
        layout(PlayerControlBar(model: model), size: NSSize(width: 900, height: 80))

        let empty = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        layout(AudioPlayerRootView(model: empty), size: NSSize(width: 900, height: 600))
        layout(LibrarySidebarView(model: empty), size: NSSize(width: 220, height: 600))
    }

    func testViewsLayoutWhileSearchingAndAcrossSections() {
        model.searchText = "zzz"
        for section in LibrarySection.allCases {
            model.select(section: section)
            layout(LibraryTrackListView(model: model), size: NSSize(width: 400, height: 500))
        }
    }
}
