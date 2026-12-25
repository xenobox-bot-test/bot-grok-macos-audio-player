import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class UpNextLabelStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        isPlaying = false
        duration = 600
        currentTime = 0
    }

    func play() -> Bool {
        guard isLoaded else { return false }
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }

    func stop() {
        isPlaying = false
        currentTime = 0
    }
}

@MainActor
final class UpNextPositionLabelLayoutTests: XCTestCase {
    private func fittingWidth<V: View>(of view: V) -> CGFloat {
        let hosting = NSHostingView(rootView: view)
        hosting.layoutSubtreeIfNeeded()
        return hosting.fittingSize.width
    }

    private let track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", album: "Daily Tech", duration: 600, kind: .podcast)

    func testUpNextPositionLabelTakesItsOwnWidthBesideTheDuration() {
        let withoutLabel = fittingWidth(of: TrackRowView(track: track, isCurrent: false))
        let withLabel = fittingWidth(of: TrackRowView(track: track, isCurrent: false, upNextPositionText: "Up Next 2 of 4"))
        XCTAssertGreaterThan(withLabel, withoutLabel + 30)
    }

    func testUpNextPositionLabelWidthGrowsWithLongerPositionText() {
        let shortLabel = fittingWidth(of: TrackRowView(track: track, isCurrent: false, upNextPositionText: "Up Next 1 of 2"))
        let longLabel = fittingWidth(of: TrackRowView(track: track, isCurrent: false, upNextPositionText: "Up Next 12 of 120"))
        XCTAssertGreaterThan(longLabel, shortLabel)
    }

    func testRowWithoutUpNextPositionKeepsItsOriginalWidth() {
        let plain = fittingWidth(of: TrackRowView(track: track, isCurrent: false))
        let explicitNil = fittingWidth(of: TrackRowView(track: track, isCurrent: false, upNextPositionText: nil))
        XCTAssertEqual(plain, explicitNil)
    }

    func testQueueViewLaysOutUpNextLabelsAfterReorderAndUndo() {
        let tracks = ["a", "b", "c", "d"].map { AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).m4a"), title: $0.uppercased(), duration: 600, kind: .podcast) }
        let controller = PlaybackController(playlist: Playlist(tracks: tracks, currentTrackID: tracks[0].id), engine: UpNextLabelStubEngine())
        let model = PlayerViewModel(library: tracks, controller: controller)
        XCTAssertTrue(model.moveInUpNext(trackID: tracks[3].id, .top))
        XCTAssertEqual(model.upNextPositionText(for: tracks[3].id), "Up Next 1 of 3")
        let hosting = NSHostingView(rootView: PlaybackQueueView(model: model))
        hosting.frame = NSRect(x: 0, y: 0, width: 320, height: 300)
        hosting.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(hosting.fittingSize.height, 0)
        XCTAssertTrue(model.undoUpNextMove())
        XCTAssertEqual(model.upNextPositionText(for: tracks[3].id), "Up Next 3 of 3")
        hosting.layoutSubtreeIfNeeded()
        XCTAssertEqual(hosting.frame.width, 320)
    }
}
