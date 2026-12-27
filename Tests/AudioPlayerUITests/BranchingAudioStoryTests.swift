import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class BranchingAudioStoryTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var a: AudioTrack!
    private var b: AudioTrack!
    private var c: AudioTrack!
    private var model: BranchingAudioStoryModel!

    private var storeURL: URL { directory.appendingPathComponent("stories.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("branching-stories-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        a = AudioTrack(url: directory.appendingPathComponent("a.mp3"), title: "Forest", duration: 120, kind: .podcast)
        b = AudioTrack(url: directory.appendingPathComponent("b.mp3"), title: "Castle", duration: 120, kind: .podcast)
        c = AudioTrack(url: directory.appendingPathComponent("c.mp3"), title: "River", duration: 60, kind: .podcast)
        for track in [a!, b!, c!] {
            try Data([1, 2, 3]).write(to: track.url)
        }
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: [a, b, c],
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine)
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = BranchingAudioStoryModel()
        model.attach(StudyFileStore<BranchingAudioStoryState>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private struct Fixture {
        let story: UUID
        let opening: UUID
        let castle: UUID
        let river: UUID
        let findKey: UUID
        let unlock: UUID
        let leave: UUID
    }

    private func fixture(early: Bool = false) throws -> Fixture {
        let id = try XCTUnwrap(model.create(name: "The Hidden Gate", openingTrackID: a.id))
        var opening = try XCTUnwrap(model.state.selected?.scenes.first)
        opening.audio = AudioToolSegment(track: a, start: 10, end: 30)
        opening.allowsEarlyChoice = early
        XCTAssertTrue(model.saveScene(opening, in: id))

        let castle = BranchingStoryScene(title: "Castle Gate", audio: AudioToolSegment(track: b, start: 0, end: 40), allowsEarlyChoice: true)
        let river = BranchingStoryScene(title: "River Home", audio: AudioToolSegment(track: c, start: 0, end: 20), isEnding: true)
        let treasure = BranchingStoryScene(title: "Treasure", audio: AudioToolSegment(track: b, start: 50, end: 70), isEnding: true)
        for scene in [castle, river, treasure] {
            XCTAssertTrue(model.saveScene(scene, in: id))
        }
        let findKey = BranchingStoryChoice(label: "Take the key", destination: castle.id, grantsItem: "Key")
        let leave = BranchingStoryChoice(label: "Follow the river", destination: river.id)
        let unlock = BranchingStoryChoice(label: "Unlock the gate", destination: treasure.id, requiredItem: "Key", consumesItem: true)
        XCTAssertTrue(model.saveChoice(findKey, sceneID: opening.id, in: id))
        XCTAssertTrue(model.saveChoice(leave, sceneID: opening.id, in: id))
        XCTAssertTrue(model.saveChoice(unlock, sceneID: castle.id, in: id))
        return Fixture(story: id, opening: opening.id, castle: castle.id, river: river.id,
                       findKey: findKey.id, unlock: unlock.id, leave: leave.id)
    }

    private func reach(_ time: TimeInterval) {
        engine.currentTime = time
        model.check()
    }

    func testCreationAndInvalidSegments() throws {
        XCTAssertNil(model.create(name: " ", openingTrackID: a.id))
        XCTAssertNil(model.create(name: "Missing", openingTrackID: UUID()))
        let unknown = AudioTrack(url: directory.appendingPathComponent("unknown.mp3"), duration: 0)
        player.addToLibrary(unknown)
        XCTAssertNil(model.create(name: "Unknown", openingTrackID: unknown.id))
        XCTAssertTrue(model.state.stories.isEmpty)

        let id = try XCTUnwrap(model.create(name: "  Story  ", openingTrackID: a.id))
        XCTAssertEqual(model.state.selected?.name, "Story")
        var scene = try XCTUnwrap(model.state.selected?.scenes.first)
        scene.audio.end = 121
        XCTAssertFalse(model.saveScene(scene, in: id))
        scene.audio = AudioToolSegment(track: a, start: 20, end: 20)
        XCTAssertFalse(model.saveScene(scene, in: id))
        scene.audio = AudioToolSegment(track: a, start: .nan, end: 20)
        XCTAssertFalse(model.saveScene(scene, in: id))
        scene.audio = AudioToolSegment(track: a, start: 0, end: 120)
        XCTAssertTrue(model.saveScene(scene, in: id))
        XCTAssertFalse(model.removeScene(scene.id, from: id))
    }

    func testChoicesRequireCompletionAndManageInventory() throws {
        let f = try fixture()
        XCTAssertFalse(model.choose(f.findKey, in: f.story))
        XCTAssertTrue(model.resume(f.story))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        reach(30)
        XCTAssertFalse(model.isActive)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(model.state.selected?.currentVisit?.completed, true)

        XCTAssertTrue(model.choose(f.findKey, in: f.story))
        XCTAssertEqual(player.currentTrack?.id, b.id)
        XCTAssertEqual(model.state.selected?.currentVisit?.inventory, ["Key"])
        XCTAssertTrue(model.choose(f.unlock, in: f.story))
        XCTAssertEqual(model.state.selected?.currentVisit?.inventory, [])
        XCTAssertEqual(player.currentTime, 50, accuracy: 0.001)
        reach(70)
        XCTAssertEqual(model.state.selected?.discoveredEndings.count, 1)
        XCTAssertFalse(model.resume(f.story))

        XCTAssertTrue(model.goBack(f.story))
        XCTAssertEqual(model.state.selected?.currentScene?.id, f.castle)
        XCTAssertEqual(model.state.selected?.currentVisit?.inventory, ["Key"])
        XCTAssertTrue(model.restart(f.story))
        XCTAssertEqual(model.state.selected?.currentScene?.id, f.opening)
        XCTAssertEqual(model.state.selected?.discoveredEndings.count, 1)
        XCTAssertFalse(model.goBack(f.story))
    }

    func testLockedChoiceAndEarlyChoice() throws {
        let f = try fixture(early: true)
        var story = try XCTUnwrap(model.state.selected)
        let castle = try XCTUnwrap(story.scene(f.castle))
        try story.setOpening(castle.id)
        XCTAssertThrowsError(try story.choose(f.unlock))
        XCTAssertEqual(story.path.count, 1)

        XCTAssertTrue(model.choose(f.leave, in: f.story, autoplay: false))
        XCTAssertEqual(model.state.selected?.currentScene?.id, f.river)
        XCTAssertFalse(model.isActive)
        XCTAssertFalse(model.choose(f.unlock, in: f.story))
    }

    func testPreviewDoesNotChangeProgressAndResumeRestoresPosition() throws {
        let f = try fixture()
        XCTAssertTrue(model.resume(f.story))
        XCTAssertTrue(model.seek(to: 18))
        XCTAssertFalse(model.seek(to: 5))
        XCTAssertFalse(model.seek(to: 30))
        model.togglePause()
        XCTAssertFalse(player.isPlaying)
        model.togglePause()
        XCTAssertTrue(player.isPlaying)
        model.stop()

        XCTAssertTrue(model.preview(f.river, in: f.story))
        XCTAssertTrue(model.isPreviewing)
        reach(20)
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(model.state.selected?.currentScene?.id, f.opening)
        XCTAssertEqual(model.state.selected?.currentVisit?.position ?? -1, 18, accuracy: 0.001)
        XCTAssertTrue(model.state.selected?.discoveredEndings.isEmpty == true)

        let restored = BranchingAudioStoryModel()
        restored.attach(StudyFileStore<BranchingAudioStoryState>(fileURL: storeURL))
        restored.connect(player: player)
        XCTAssertEqual(restored.state, model.state)
        XCTAssertTrue(restored.resume(f.story))
        XCTAssertEqual(player.currentTime, 18, accuracy: 0.001)
        restored.stop()
    }

    func testDiagnosticsDeletionAndUndo() throws {
        let id = try XCTUnwrap(model.create(name: "Draft", openingTrackID: a.id))
        let opening = try XCTUnwrap(model.state.selected?.startSceneID)
        let orphan = BranchingStoryScene(title: "Orphan", audio: AudioToolSegment(track: c), isEnding: true)
        XCTAssertTrue(model.saveScene(orphan, in: id))
        XCTAssertEqual(model.state.selected?.diagnostics.count, 2)

        let invalid = BranchingStoryChoice(label: "Nowhere", destination: UUID())
        XCTAssertFalse(model.saveChoice(invalid, sceneID: opening, in: id))
        let locked = BranchingStoryChoice(label: "Secret", destination: orphan.id, requiredItem: "Map")
        XCTAssertTrue(model.saveChoice(locked, sceneID: opening, in: id))
        XCTAssertEqual(model.state.selected?.diagnostics.count, 1)
        XCTAssertFalse(model.saveChoice(BranchingStoryChoice(label: "Back", destination: opening), sceneID: orphan.id, in: id))

        XCTAssertTrue(model.removeScene(orphan.id, from: id))
        XCTAssertTrue(model.state.selected?.scenes.first?.choices.isEmpty == true)
        model.undo()
        XCTAssertEqual(model.state.selected?.scenes.count, 2)
        XCTAssertEqual(model.state.selected?.scenes.first?.choices.count, 1)

        XCTAssertTrue(model.setOpening(orphan.id, in: id))
        XCTAssertEqual(model.state.selected?.currentScene?.id, orphan.id)
        XCTAssertTrue(model.delete(id))
        XCTAssertTrue(model.state.stories.isEmpty)
        model.undo()
        XCTAssertEqual(model.state.selected?.id, id)
    }

    func testImportExportDuplicationAndMissingAudioRepair() throws {
        let f = try fixture()
        let file = directory.appendingPathComponent("story.json")
        XCTAssertTrue(model.export(f.story, to: file, portable: true))
        let imported = try XCTUnwrap(model.importStory(from: file))
        XCTAssertNotEqual(imported, f.story)
        XCTAssertEqual(model.state.selected?.scenes.count, 4)
        XCTAssertNotEqual(model.state.selected?.startSceneID, f.opening)
        XCTAssertNoThrow(try model.state.selected?.validate())

        let report = directory.appendingPathComponent("report.md")
        XCTAssertTrue(model.export(f.story, to: report))
        XCTAssertTrue(try String(contentsOf: report, encoding: .utf8).contains("Take the key leads to Castle Gate"))
        XCTAssertFalse(model.export(f.story, to: a.url))
        XCTAssertFalse(model.export(f.story, to: storeURL, portable: true))

        let broken = directory.appendingPathComponent("broken.json")
        try Data("broken".utf8).write(to: broken)
        XCTAssertNil(model.importStory(from: broken))

        var foreign = try XCTUnwrap(model.state.stories.first(where: { $0.id == f.story }))
        let missingID = UUID()
        for index in foreign.scenes.indices where foreign.scenes[index].audio.trackID == c.id {
            foreign.scenes[index].audio.trackID = missingID
        }
        try JSONEncoder().encode(foreign).write(to: file)
        let matched = try XCTUnwrap(model.importStory(from: file))
        XCTAssertEqual(model.state.stories.first(where: { $0.id == matched })?.scene(
            try XCTUnwrap(model.state.selected?.scenes.first(where: { $0.title == "River Home" })?.id)
        )?.audio.trackID, c.id)

        for index in foreign.scenes.indices where foreign.scenes[index].audio.trackID == missingID {
            foreign.scenes[index].audio.sourceTitle = "Lost recording"
        }
        try JSONEncoder().encode(foreign).write(to: file)
        let unmatched = try XCTUnwrap(model.importStory(from: file))
        let river = try XCTUnwrap(model.state.selected?.scenes.first(where: { $0.title == "River Home" }))
        XCTAssertFalse(model.preview(river.id, in: unmatched))
        XCTAssertTrue(model.replaceMissingAudio(missingID, with: a.id, in: unmatched))
        XCTAssertTrue(model.preview(river.id, in: unmatched))

        let duplicate = try XCTUnwrap(model.duplicate(f.story))
        XCTAssertEqual(model.state.stories.first(where: { $0.id == duplicate })?.name, "The Hidden Gate (copy)")
    }

    func testMissingFilesNaturalFinishAndMutualExclusion() throws {
        let f = try fixture()
        try FileManager.default.removeItem(at: c.url)
        XCTAssertFalse(model.preview(f.river, in: f.story))
        XCTAssertFalse(model.isActive)

        XCTAssertTrue(model.resume(f.story))
        XCTAssertTrue(player.playFromLibrary(trackID: b.id))
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(player.isPlaying)

        let comparisons = player.chapterPlaylists.recordingComparisons
        comparisons.connect(player: player)
        let comparison = try XCTUnwrap(comparisons.create(name: "Compare", trackA: a.id, trackB: b.id))
        XCTAssertTrue(model.resume(f.story))
        XCTAssertTrue(comparisons.play(comparison, side: .b, at: 0))
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(comparisons.isActive)
        XCTAssertTrue(model.resume(f.story))
        XCTAssertFalse(comparisons.isActive)

        XCTAssertTrue(model.preview(f.opening, in: f.story))
        player.controller.trackDidFinish()
        XCTAssertFalse(model.isActive)
        XCTAssertNil(player.controller.chapterPlaylistFinishHandler)

        var whole = try XCTUnwrap(model.state.selected?.scene(f.river))
        whole.audio = AudioToolSegment(track: b)
        XCTAssertTrue(model.saveScene(whole, in: f.story))
        XCTAssertTrue(model.setOpening(f.river, in: f.story))
        XCTAssertTrue(model.resume(f.story))
        player.controller.trackDidFinish()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(model.state.selected?.discoveredEndings, [f.river])
    }

    func testStorageRecoveryFailedWritesAndAttachment() throws {
        let f = try fixture()
        let corrupt = Data("broken".utf8)
        try corrupt.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.updateDetails(f.story, name: "Blocked", summary: ""))
        XCTAssertFalse(model.resume(f.story))
        XCTAssertEqual(try Data(contentsOf: storeURL), corrupt)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), corrupt)

        let blocker = directory.appendingPathComponent("blocker")
        try Data([1]).write(to: blocker)
        let failing = BranchingAudioStoryModel()
        failing.connect(player: player)
        failing.attach(StudyFileStore<BranchingAudioStoryState>(fileURL: blocker.appendingPathComponent("data.json")))
        XCTAssertNil(failing.create(name: "Cannot Save", openingTrackID: a.id))
        XCTAssertTrue(failing.state.stories.isEmpty)
        XCTAssertNotNil(failing.errorText)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = player.chapterPlaylists.branchingStories
        attached.connect(player: player)
        let id = try XCTUnwrap(attached.create(name: "Attached", openingTrackID: a.id))
        let saved = try StudyFileStore<BranchingAudioStoryState>(
            fileURL: directory.appendingPathComponent("chapters-branching-stories.json")
        ).load()
        XCTAssertEqual(saved?.stories.first?.id, id)
    }

    func testTimeParsingBoundaries() throws {
        XCTAssertEqual(try AudioToolText.parse("12.5"), 12.5)
        XCTAssertEqual(try AudioToolText.parse("1:02:03.5"), 3723.5)
        XCTAssertEqual(AudioToolText.format(0), "0:00.0")
        for value in ["", "-1", "1:60", "1::2", "nan", "1.2:03", "10000001"] {
            XCTAssertThrowsError(try AudioToolText.parse(value), value)
        }
    }
}
