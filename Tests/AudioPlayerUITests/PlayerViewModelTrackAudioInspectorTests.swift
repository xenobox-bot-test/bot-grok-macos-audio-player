import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelTrackAudioInspectorTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("inspector-vm-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeModel() throws -> (PlayerViewModel, AudioTrack, AudioTrack) {
        let firstURL = directory.appendingPathComponent("First.wav")
        try SilentWAV.data(duration: 2, sampleRate: 44_100, channels: 2).write(to: firstURL)
        let first = AudioTrack(url: firstURL, title: "First", artist: "Host", duration: 2)
        let second = AudioTrack(url: directory.appendingPathComponent("Missing.mp3"), title: "Missing", duration: 60)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [first, second], currentTrackID: first.id),
            engine: StubAudioEngine()
        )
        let model = PlayerViewModel(library: [first, second], controller: controller)
        model.selectQueueTrack(id: first.id)
        return (model, first, second)
    }

    private func pasteboard() -> NSPasteboard {
        NSPasteboard(name: NSPasteboard.Name("inspector-\(UUID().uuidString)"))
    }

    func testAudioInfoButtonOpensInspectorForCurrentTrack() throws {
        let (model, first, _) = try makeModel()
        XCTAssertTrue(model.canInspectCurrentTrackAudio)
        XCTAssertFalse(model.isTrackAudioInspectorPresented)

        XCTAssertTrue(model.presentCurrentTrackAudioInspector())

        XCTAssertTrue(model.isTrackAudioInspectorPresented)
        XCTAssertEqual(model.trackAudioInspectorTrackID, first.id)
        let details = try XCTUnwrap(model.trackAudioInspectorDetails)
        XCTAssertEqual(details.title, "First")
        XCTAssertEqual(details.channelLayoutText, "Stereo")
        XCTAssertEqual(details.sampleRateText, "44.1 kHz")
        XCTAssertNil(model.trackAudioInspectorAvailabilityMessage)
        XCTAssertTrue(model.canRevealTrackAudioInspectorFile)
        XCTAssertNotNil(model.trackAudioInspectorModifiedText)
    }

    func testLibraryContextMenuOpensInspectorForTrackThatIsNotPlaying() throws {
        let (model, first, second) = try makeModel()

        XCTAssertTrue(model.presentTrackAudioInspector(for: second.id))

        XCTAssertEqual(model.trackAudioInspectorTrackID, second.id)
        XCTAssertEqual(model.currentTrack?.id, first.id)
        let details = try XCTUnwrap(model.trackAudioInspectorDetails)
        XCTAssertEqual(details.availability, .missing)
        XCTAssertEqual(model.trackAudioInspectorAvailabilityMessage, "The file is missing from its original location")
        XCTAssertFalse(model.canRevealTrackAudioInspectorFile)
        XCTAssertNil(model.trackAudioInspectorModifiedText)
    }

    func testInspectorRefusesUnknownTrack() throws {
        let (model, _, _) = try makeModel()
        XCTAssertFalse(model.presentTrackAudioInspector(for: UUID()))
        XCTAssertFalse(model.isTrackAudioInspectorPresented)
        XCTAssertNil(model.trackAudioInspectorDetails)
    }

    func testCopyPathAndCopyAudioInfoPutDetailsOnPasteboard() throws {
        let (model, first, _) = try makeModel()
        model.presentTrackAudioInspector(for: first.id)
        let board = pasteboard()

        XCTAssertTrue(model.copyTrackAudioInspectorPath(to: board))
        XCTAssertEqual(board.string(forType: .string), first.url.path)
        XCTAssertEqual(model.trackAudioInspectorStatusText, "Copied file path")

        XCTAssertTrue(model.copyTrackAudioInspectorSummary(to: board))
        let summary = try XCTUnwrap(board.string(forType: .string))
        XCTAssertTrue(summary.contains("Format: WAV (Linear PCM)"))
        XCTAssertTrue(summary.contains("Channels: Stereo"))
        XCTAssertTrue(summary.contains("Path: \(first.url.path)"))
        XCTAssertEqual(model.trackAudioInspectorStatusText, "Copied audio info")
    }

    func testRevealInFinderFailsWhenFileIsMissing() throws {
        let (model, _, second) = try makeModel()
        model.presentTrackAudioInspector(for: second.id)

        XCTAssertFalse(model.revealTrackAudioInspectorFileInFinder())
        XCTAssertEqual(model.trackAudioInspectorStatusText, "File does not exist on disk")
    }

    func testRefreshRereadsFileAfterItChanges() throws {
        let (model, first, _) = try makeModel()
        model.presentTrackAudioInspector(for: first.id)
        XCTAssertEqual(model.trackAudioInspectorDetails?.channelLayoutText, "Stereo")

        try SilentWAV.data(duration: 2, sampleRate: 8_000, channels: 1).write(to: first.url)
        XCTAssertTrue(model.refreshTrackAudioInspector())

        XCTAssertEqual(model.trackAudioInspectorDetails?.channelLayoutText, "Mono")
        XCTAssertEqual(model.trackAudioInspectorDetails?.sampleRateText, "8 kHz")
        XCTAssertEqual(model.trackAudioInspectorStatusText, "Refreshed audio info")
    }

    func testClosingInspectorClearsStatus() throws {
        let (model, first, _) = try makeModel()
        model.presentTrackAudioInspector(for: first.id)
        model.copyTrackAudioInspectorPath(to: pasteboard())
        XCTAssertNotNil(model.trackAudioInspectorStatusText)

        model.closeTrackAudioInspector()

        XCTAssertFalse(model.isTrackAudioInspectorPresented)
        XCTAssertNil(model.trackAudioInspectorStatusText)
    }

    func testInspectorViewRendersForReadableAndMissingTracks() throws {
        let (model, first, second) = try makeModel()
        model.presentTrackAudioInspector(for: first.id)
        let readable = NSHostingView(rootView: TrackAudioInspectorView(model: model) {})
        readable.frame = NSRect(x: 0, y: 0, width: 520, height: 420)
        readable.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(readable.fittingSize.height, 0)

        model.presentTrackAudioInspector(for: second.id)
        let missing = NSHostingView(rootView: TrackAudioInspectorView(model: model) {})
        missing.frame = NSRect(x: 0, y: 0, width: 520, height: 420)
        missing.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(missing.fittingSize.height, 0)
    }
}
