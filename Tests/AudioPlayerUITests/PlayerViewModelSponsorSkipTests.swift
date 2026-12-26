import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelSponsorSkipTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() async throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    private func makeModel(
        tracks: [AudioTrack],
        chapters: [Chapter] = [],
        store: (any LibraryStore)? = nil
    ) -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(
            library: tracks,
            controller: controller,
            chapters: chapters,
            libraryStore: store ?? InMemoryLibraryStore(tracks: tracks)
        )
    }

    func testAddDetectAutoSkipUndoAndCopyWorkEndToEnd() throws {
        let url = tempDir.appendingPathComponent("ep1.mp3")
        try Data(repeating: 1, count: 64).write(to: url)
        let track = AudioTrack(url: url, title: "Swift Podcast Ep 1", album: "Swift Talk", duration: 300, kind: .podcast)
        let chapters = [
            Chapter(trackID: track.id, title: "Opening", startTime: 0),
            Chapter(trackID: track.id, title: "Sponsor: FastBuild", startTime: 180),
            Chapter(trackID: track.id, title: "Wrap Up", startTime: 240)
        ]

        let store = InMemoryLibraryStore(tracks: [track])
        let model = makeModel(tracks: [track], chapters: chapters, store: store)
        model.presentSponsorSkip()
        XCTAssertTrue(model.isSponsorSkipPresented)

        XCTAssertNil(model.addSponsorSegmentForCurrentTrack(startText: "1:00", endText: "2:00", category: .sponsor, label: "Ad"))
        XCTAssertNotNil(model.sponsorSkipErrorText)

        XCTAssertTrue(model.playFromLibrary(trackID: track.id))

        let added = try XCTUnwrap(
            model.addSponsorSegmentForCurrentTrack(startText: "1:00", endText: "2:00", category: .sponsor, label: "Early Ad")
        )
        XCTAssertEqual(model.currentTrackSponsorSegments.count, 1)
        XCTAssertEqual(model.sponsorSkipButtonTitle, "Ad Skip (1)")

        let detectedCount = model.detectSponsorSegmentsFromCurrentTrackChapters()
        XCTAssertEqual(detectedCount, 1)
        XCTAssertEqual(model.currentTrackSponsorSegments.count, 2)
        XCTAssertEqual(model.currentTrackEffectiveDuration, 180, accuracy: 0.1)

        let skipped = model.evaluateSponsorAutoSkip(at: 70)
        XCTAssertEqual(skipped?.id, added.id)
        XCTAssertEqual(model.currentTime, 120, accuracy: 0.5)
        XCTAssertEqual(model.sponsorSkipPreferences.totalSkipCount, 1)
        XCTAssertEqual(model.lastAutoSkippedSponsorSegment?.id, added.id)

        XCTAssertTrue(model.undoLastSponsorAutoSkip())
        XCTAssertEqual(model.currentTime, 60, accuracy: 0.5)
        XCTAssertNil(model.lastAutoSkippedSponsorSegment)
        XCTAssertEqual(model.currentTrackSponsorSegments.first(where: { $0.id == added.id })?.isEnabled, false)

        let markdown = model.copySponsorSegmentsMarkdown()
        XCTAssertTrue(markdown.contains("Swift Podcast Ep 1"))
        XCTAssertTrue(markdown.contains("Early Ad"))

        XCTAssertEqual(store.loadSponsorSkipPreferences().segments.count, 2)
    }

    func testFileLibraryStorePersistenceAndCorruptStoreGuard() throws {
        let storeURL = tempDir.appendingPathComponent("library.json")
        let trackURL = tempDir.appendingPathComponent("ep2.mp3")
        try Data(repeating: 2, count: 64).write(to: trackURL)
        let track = AudioTrack(url: trackURL, title: "Ep 2", duration: 300, kind: .podcast)

        let fileStore = FileLibraryStore(fileURL: storeURL)
        let model = makeModel(tracks: [track], store: fileStore)
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        XCTAssertTrue(model.addSponsorChapterKeyword("mid-roll"))
        XCTAssertNotNil(model.addSponsorSegmentForCurrentTrack(startText: "30", endText: "90", category: .intro, label: "Intro"))

        let reloadedStore = FileLibraryStore(fileURL: storeURL)
        let reloadedPrefs = reloadedStore.loadSponsorSkipPreferences()
        XCTAssertEqual(reloadedPrefs.segments.count, 1)
        XCTAssertTrue(reloadedPrefs.chapterTitleKeywords.contains("mid-roll"))

        let corruptURL = tempDir.appendingPathComponent("corrupt.json")
        try Data("not-valid-json".utf8).write(to: corruptURL)
        let corruptStore = FileLibraryStore(fileURL: corruptURL)
        _ = corruptStore.loadLibrary()
        XCTAssertNotNil(corruptStore.corruptionBackupURL)

        let corruptModel = makeModel(tracks: [track], store: corruptStore)
        corruptModel.setSponsorAutoSkipEnabled(false)
        XCTAssertEqual(corruptStore.loadSponsorSkipPreferences(), SponsorSkipPreferences.standard)
    }
}
