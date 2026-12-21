import XCTest
@testable import AudioPlayerCore

@MainActor
final class ResumePositionStoreTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("resume-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testInMemoryStoreSavesAndRestoresPosition() {
        let store = InMemoryResumePositionStore()
        let id = UUID()
        store.save(position: 42, duration: 300, for: id)
        XCTAssertEqual(store.position(for: id), 42)
        XCTAssertEqual(store.savedTrackIDs, [id])
    }

    func testPositionsNearStartAreNotStored() {
        let store = InMemoryResumePositionStore(minimumPosition: 5)
        let id = UUID()
        store.save(position: 3, duration: 300, for: id)
        XCTAssertNil(store.position(for: id))
        store.save(position: 5, duration: 300, for: id)
        XCTAssertEqual(store.position(for: id), 5)
    }

    func testPositionWithinCompletionThresholdClearsSavedPosition() {
        let store = InMemoryResumePositionStore(completionThreshold: 10)
        let id = UUID()
        store.save(position: 100, duration: 300, for: id)
        store.save(position: 291, duration: 300, for: id)
        XCTAssertNil(store.position(for: id))
    }

    func testPositionJustBeforeCompletionThresholdIsKept() {
        let store = InMemoryResumePositionStore(completionThreshold: 10)
        let id = UUID()
        store.save(position: 289, duration: 300, for: id)
        XCTAssertEqual(store.position(for: id), 289)
    }

    func testInvalidPositionsAreNotStored() {
        let store = InMemoryResumePositionStore()
        let id = UUID()
        store.save(position: .nan, duration: 300, for: id)
        XCTAssertNil(store.position(for: id))
        store.save(position: -20, duration: 300, for: id)
        XCTAssertNil(store.position(for: id))
    }

    func testUnknownDurationStillStoresPosition() {
        let store = InMemoryResumePositionStore()
        let id = UUID()
        store.save(position: 50, duration: 0, for: id)
        XCTAssertEqual(store.position(for: id), 50)
    }

    func testRemoveAndRemoveAll() {
        let store = InMemoryResumePositionStore()
        let a = UUID(), b = UUID()
        store.save(position: 20, duration: 300, for: a)
        store.save(position: 30, duration: 300, for: b)
        store.remove(trackID: a)
        XCTAssertNil(store.position(for: a))
        XCTAssertEqual(store.position(for: b), 30)
        store.removeAll()
        XCTAssertTrue(store.savedTrackIDs.isEmpty)
    }

    func testFileStorePersistsAcrossInstances() {
        let url = directory.appendingPathComponent("resume.json")
        let a = UUID(), b = UUID()
        let store = FileResumePositionStore(fileURL: url)
        store.save(position: 61.5, duration: 300, for: a)
        store.save(position: 12, duration: 300, for: b)
        XCTAssertNil(store.lastError)

        let reloaded = FileResumePositionStore(fileURL: url)
        XCTAssertEqual(reloaded.position(for: a), 61.5)
        XCTAssertEqual(reloaded.position(for: b), 12)
    }

    func testFileStorePersistsRemoval() {
        let url = directory.appendingPathComponent("nested/resume.json")
        let id = UUID()
        let store = FileResumePositionStore(fileURL: url)
        store.save(position: 40, duration: 300, for: id)
        store.remove(trackID: id)
        XCTAssertNil(FileResumePositionStore(fileURL: url).position(for: id))
    }

    func testFileStoreIgnoresCorruptFile() throws {
        let url = directory.appendingPathComponent("broken.json")
        try Data("not json".utf8).write(to: url)
        let store = FileResumePositionStore(fileURL: url)
        XCTAssertTrue(store.savedTrackIDs.isEmpty)
        let id = UUID()
        store.save(position: 33, duration: 300, for: id)
        XCTAssertEqual(FileResumePositionStore(fileURL: url).position(for: id), 33)
    }

    func testFileStoreWithMissingFileStartsEmpty() {
        let store = FileResumePositionStore(fileURL: directory.appendingPathComponent("missing.json"))
        XCTAssertTrue(store.savedTrackIDs.isEmpty)
    }

    private func makeTracks() -> [AudioTrack] {
        ["a", "b"].map { AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).mp3"), duration: 100) }
    }

    func testControllerSavesPositionOnPauseAndRestoresOnReload() {
        let store = InMemoryResumePositionStore()
        let tracks = makeTracks()
        let engine = MockAudioEngine()
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks[0].id),
            engine: engine,
            resumeStore: store
        )
        controller.play()
        engine.currentTime = 40
        controller.pause()
        XCTAssertEqual(store.position(for: tracks[0].id), 40)

        controller.load(trackID: tracks[1].id)
        XCTAssertEqual(controller.currentTime, 0)
        controller.load(trackID: tracks[0].id)
        XCTAssertEqual(controller.currentTime, 40)
    }

    func testControllerSavesPositionBeforeSwitchingTracksWithNext() {
        let store = InMemoryResumePositionStore()
        let tracks = makeTracks()
        let engine = MockAudioEngine()
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks[0].id),
            engine: engine,
            resumeStore: store
        )
        controller.play()
        engine.currentTime = 55
        XCTAssertEqual(controller.next(), .moved(tracks[1]))
        XCTAssertEqual(store.position(for: tracks[0].id), 55)
        XCTAssertEqual(controller.previous(), .moved(tracks[0]))
        XCTAssertEqual(controller.currentTime, 55)
    }

    func testControllerSavesPositionOnStopBeforeRewind() {
        let store = InMemoryResumePositionStore()
        let tracks = makeTracks()
        let engine = MockAudioEngine()
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks[0].id),
            engine: engine,
            resumeStore: store
        )
        controller.play()
        engine.currentTime = 70
        controller.stop()
        XCTAssertEqual(store.position(for: tracks[0].id), 70)
        XCTAssertEqual(controller.currentTime, 0)
    }

    func testControllerSavesPositionOnSeek() {
        let store = InMemoryResumePositionStore()
        let tracks = makeTracks()
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks[0].id),
            engine: MockAudioEngine(),
            resumeStore: store
        )
        controller.loadCurrentTrack()
        controller.seek(to: 25)
        XCTAssertEqual(store.position(for: tracks[0].id), 25)
    }

    func testControllerClearsSavedPositionWhenTrackFinishes() {
        let store = InMemoryResumePositionStore()
        let tracks = makeTracks()
        let engine = MockAudioEngine()
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks[0].id),
            engine: engine,
            resumeStore: store
        )
        controller.play()
        engine.currentTime = 50
        controller.pause()
        XCTAssertEqual(store.position(for: tracks[0].id), 50)
        controller.play()
        controller.trackDidFinish()
        XCTAssertNil(store.position(for: tracks[0].id))
        controller.loadCurrentTrack()
        XCTAssertEqual(controller.currentTime, 0)
    }

    func testControllerRestoresPositionFromFileStoreAfterRestart() {
        let url = directory.appendingPathComponent("resume.json")
        let tracks = makeTracks()
        let first = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks[0].id),
            engine: MockAudioEngine(),
            resumeStore: FileResumePositionStore(fileURL: url)
        )
        first.play()
        first.seek(to: 33)
        first.pause()

        let engine = MockAudioEngine()
        let second = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks[0].id),
            engine: engine,
            resumeStore: FileResumePositionStore(fileURL: url)
        )
        XCTAssertTrue(second.loadCurrentTrack())
        XCTAssertEqual(second.currentTime, 33)
    }

    func testControllerWithoutStoreDoesNotRestore() {
        let tracks = makeTracks()
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks[0].id),
            engine: MockAudioEngine()
        )
        controller.play()
        controller.seek(to: 30)
        controller.loadCurrentTrack()
        XCTAssertEqual(controller.currentTime, 0)
    }
}
