import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class SwiftUIViewTests: XCTestCase {
    private func makeModel(loaded: Bool = true) -> PlayerViewModel {
        let song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", duration: 120)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [song], currentTrackID: song.id),
            engine: StubAudioEngine()
        )
        let model = PlayerViewModel(
            library: [song],
            controller: controller,
            chapters: [Chapter(trackID: song.id, title: "Intro", startTime: 0)]
        )
        if loaded {
            model.selectQueueTrack(id: song.id)
            model.addBookmarkAtCurrentTime()
        }
        return model
    }

    private func assertBuilds<V: View>(_ view: V, file: StaticString = #filePath, line: UInt = #line) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 1000, height: 700)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 1000, file: file, line: line)
        XCTAssertNotNil(host.rootView as V?, file: file, line: line)
    }

    func testLibrarySidebarViewBuilds() {
        assertBuilds(LibrarySidebarView(model: makeModel()))
    }

    func testLibraryTrackListViewBuildsWithAndWithoutTracks() {
        let model = makeModel()
        assertBuilds(LibraryTrackListView(model: model))
        model.searchText = "no such track"
        assertBuilds(LibraryTrackListView(model: model))
    }

    func testPlaybackQueueViewBuilds() {
        assertBuilds(PlaybackQueueView(model: makeModel()))
        assertBuilds(PlaybackQueueView(model: PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))))
    }

    func testChaptersAndBookmarksViewBuilds() {
        assertBuilds(ChaptersAndBookmarksView(model: makeModel()))
        assertBuilds(ChaptersAndBookmarksView(model: makeModel(loaded: false)))
    }

    func testControlBarBuilds() {
        assertBuilds(PlayerControlBar(model: makeModel()))
        XCTAssertEqual(PlayerControlBar.rateOptions.first, 0.5)
        XCTAssertEqual(PlayerControlBar.rateOptions.last, 2.0)
    }

    func testRootViewBuildsForEverySection() {
        let model = makeModel()
        for section in LibrarySection.allCases {
            model.select(section: section)
            assertBuilds(AudioPlayerRootView(model: model))
        }
    }
}
