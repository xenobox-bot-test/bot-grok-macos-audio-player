import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ReviewStudyDigestModelTests: XCTestCase {
    private var directory: URL!
    private var track: AudioTrack!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var library: ReviewNotesLibraryModel!
    private var model: ReviewStudyDigestModel!

    private var replay: ReviewReplayModel { player.reviewReplay }

    private func store() -> StudyFileStore<ReviewReplayState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("replay.json"))
    }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("review-digest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        track = AudioTrack(url: directory.appendingPathComponent("pod.mp3"), title: "Compilers", duration: 1_200, kind: .podcast)
        player = PlayerViewModel(
            library: [track],
            controller: PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: StubAudioEngine())
        )
        player.currentDate = { Date(timeIntervalSince1970: 1_800_000_000) }
        engine = StubAudioEngine()
        replay.configureEngine(engine, automaticTimer: false)
        replay.attach(store())
        replay.open(player: player)

        XCTAssertTrue(replay.createPlaylist(title: "Review"))
        XCTAssertTrue(replay.addClip(trackID: track.id, title: "SSA Form", start: "0:20", end: "1:05", notes: "Each variable assigned once."))
        library = ReviewNotesLibraryModel(replay: replay)
        model = ReviewStudyDigestModel(replay: replay, library: library)
    }

    override func tearDown() async throws {
        replay.pause()
        model = nil
        library = nil
        try? FileManager.default.removeItem(at: directory)
    }

    func testProfilesPreviewExportPersistenceAndUndo() throws {
        XCTAssertEqual(model.installPresets(), 3)
        XCTAssertEqual(model.profiles.count, 3)

        model.startNewProfile()
        model.draftName = "Team Notes"
        model.draftFormat = .html
        model.draftGrouping = .episode
        XCTAssertTrue(model.saveDraft())
        XCTAssertEqual(model.profiles.count, 4)
        XCTAssertEqual(try store().load()?.savedDigestProfiles.count, 4)

        let preview = try XCTUnwrap(model.previewDocument)
        XCTAssertEqual(preview.format, .html)
        XCTAssertTrue(preview.content.contains("SSA Form"))

        let exportURL = directory.appendingPathComponent(preview.suggestedFilename)
        XCTAssertTrue(model.export(to: exportURL))
        let written = try String(contentsOf: exportURL, encoding: .utf8)
        XCTAssertEqual(written, preview.content)

        XCTAssertTrue(replay.undo())
        XCTAssertEqual(model.profiles.count, 3)

        let view = ReviewStudyDigestView(replay: replay, library: library, onClose: {})
        _ = view.body
    }
}
