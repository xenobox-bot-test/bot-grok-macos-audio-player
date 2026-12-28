import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastVideoShotsTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var tracks: [AudioTrack] = []
    private var model: PodcastVideoShotsModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-video-shots.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-video-shots-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tracks = [100.0, 30.0, 0.0].enumerated().map { index, duration in
            AudioTrack(url: directory.appendingPathComponent("\(index).mp3"),
                       title: "Episode \(index + 1)", duration: duration, kind: .podcast)
        }
        for track in tracks { try Data([1, 2, 3]).write(to: track.url) }
        player = PlayerViewModel(
            library: tracks,
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil),
                                           engine: StubAudioEngine())
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = PodcastVideoShotsModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastVideoShotsProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func project() throws -> PodcastVideoShotsProject {
        try XCTUnwrap(model.state.selected)
    }

    func testCameraAssignmentContinuityAndApproval() throws {
        var value = try PodcastVideoShotsProject(name: "Video", track: tracks[0])
        let a = PodcastVideoCamera(name: "Camera A")
        let b = PodcastVideoCamera(name: "Camera B", framings: [.wide, .medium])
        try value.saveCamera(a)
        try value.saveCamera(b)
        let first = PodcastVideoShot(title: "Opening", start: 0, end: 10)
        let second = PodcastVideoShot(title: "Middle", start: 10, end: 20)
        let third = PodcastVideoShot(title: "Close", start: 20, end: 30, framing: .closeUp)
        try value.save(third)
        try value.save(first)
        try value.save(second)
        XCTAssertEqual(value.shots.map { $0.id }, [first.id, second.id, third.id])
        XCTAssertEqual(try value.autoAssign(), 3)
        XCTAssertEqual(value.shots.map { $0.cameraID }, [a.id, b.id, a.id])
        XCTAssertTrue(value.shots.allSatisfy { value.issues(for: $0).isEmpty })

        var repeated = value.shots[1]
        repeated.cameraID = a.id
        try value.save(repeated)
        XCTAssertEqual(value.issues(for: value.shots[1]), ["Jump cut from the previous shot"])
        repeated.transition = .dissolve
        try value.save(repeated)
        XCTAssertTrue(value.issues(for: value.shots[1]).isEmpty)

        XCTAssertThrowsError(try value.setStatus(first.id, status: .approved))
        try value.setStatus(first.id, status: .filmed)
        try value.setStatus(first.id, status: .approved)
        XCTAssertThrowsError(try value.remove(first.id))
        XCTAssertThrowsError(try value.save(value.shots[0]))
        XCTAssertThrowsError(try value.removeCamera(a.id))
        var disabled = a
        disabled.enabled = false
        XCTAssertThrowsError(try value.saveCamera(disabled))

        try value.setFilter(.approved)
        XCTAssertEqual(value.visibleShots.map { $0.id }, [first.id])
        XCTAssertThrowsError(try value.select(second.id))
        try value.setStatus(first.id, status: .filmed)
        try value.saveCamera(disabled)
        XCTAssertEqual(value.issues(for: value.shots[0]), ["Camera A is unavailable"])
        XCTAssertEqual(try value.autoAssign(), 2)
        XCTAssertEqual(value.shots[0].cameraID, b.id)
        XCTAssertEqual(value.shots[1].cameraID, b.id)
        XCTAssertEqual(value.shots[2].cameraID, a.id)
    }

    func testGapsSplittingAndCameraRemoval() throws {
        var value = try PodcastVideoShotsProject(name: "Coverage", track: tracks[0])
        let camera = PodcastVideoCamera(name: "Main")
        try value.saveCamera(camera)
        let shot = PodcastVideoShot(title: "Interview", start: 20, end: 60, cameraID: camera.id)
        try value.save(shot)
        XCTAssertEqual(value.gaps, [ListenerTimeRange(0, 20), ListenerTimeRange(60, 100)])
        XCTAssertEqual(value.issues(for: shot), ["Longer than the maximum shot length"])

        let secondID = try value.split(shot.id, at: 40)
        XCTAssertEqual(value.shots.map { $0.start }, [20.0, 40.0])
        XCTAssertEqual(value.shots[1].id, secondID)
        XCTAssertNil(value.shots[1].cameraID)
        XCTAssertEqual(try value.fillGaps(), 2)
        XCTAssertTrue(value.gaps.isEmpty)
        XCTAssertThrowsError(try value.fillGaps())
        XCTAssertThrowsError(try value.split(shot.id, at: 10))
        XCTAssertThrowsError(try value.split(shot.id, at: 40))

        XCTAssertEqual(value.usage(of: camera.id), 20)
        try value.setStatus(shot.id, status: .filmed)
        try value.removeCamera(camera.id)
        let updated = try XCTUnwrap(value.shots.first { $0.id == shot.id })
        XCTAssertNil(updated.cameraID)
        XCTAssertEqual(updated.status, .planned)
        XCTAssertThrowsError(try value.setStatus(shot.id, status: .filmed))
        XCTAssertThrowsError(try value.autoAssign())
    }

    func testValidationAndImportMapping() throws {
        var value = try PodcastVideoShotsProject(name: "Import", track: tracks[0])
        let camera = PodcastVideoCamera(name: "Main", framings: [.wide])
        try value.saveCamera(camera)
        let shot = PodcastVideoShot(title: "Opening", start: 0, end: 10, cameraID: camera.id)
        try value.save(shot)
        try value.setStatus(shot.id, status: .filmed)
        try value.setStatus(shot.id, status: .approved)

        let before = value
        XCTAssertThrowsError(try value.saveCamera(PodcastVideoCamera(name: "main")))
        XCTAssertThrowsError(try value.saveCamera(PodcastVideoCamera(name: "Empty", framings: [])))
        XCTAssertThrowsError(try value.save(PodcastVideoShot(title: "Overlap", start: 5, end: 15)))
        XCTAssertThrowsError(try value.save(PodcastVideoShot(title: "Close", start: 20, end: 25,
                                                            cameraID: camera.id, framing: .closeUp)))
        XCTAssertThrowsError(try value.save(PodcastVideoShot(title: "Missing", start: 20, end: 25,
                                                            cameraID: UUID())))
        XCTAssertThrowsError(try value.setMaximumShotLength(5))
        XCTAssertThrowsError(try value.setMaximumShotLength(.nan))
        XCTAssertEqual(value, before)

        let data = try value.documentData()
        XCTAssertThrowsError(try value.importDocument(data, replacing: true))

        var target = try PodcastVideoShotsProject(name: "Target", track: tracks[0])
        let existing = PodcastVideoCamera(name: "main", framings: [.wide])
        try target.saveCamera(existing)
        try target.importDocument(data, replacing: false)
        XCTAssertEqual(target.cameras.map { $0.id }, [existing.id])
        XCTAssertEqual(target.shots.first?.cameraID, existing.id)
        XCTAssertEqual(target.shots.first?.status, .approved)
        XCTAssertNotEqual(target.shots.first?.id, shot.id)

        var fresh = try PodcastVideoShotsProject(name: "Fresh", track: tracks[0])
        try fresh.importDocument(data, replacing: true)
        XCTAssertNotEqual(fresh.cameras.first?.id, camera.id)
        XCTAssertEqual(fresh.shots.first?.cameraID, fresh.cameras.first?.id)
        XCTAssertTrue(String(decoding: fresh.csvData(), as: UTF8.self).contains("\"Approved\""))

        var incompatible = try PodcastVideoShotsProject(name: "Other", track: tracks[0])
        try incompatible.saveCamera(PodcastVideoCamera(name: "Main", framings: [.medium]))
        let unchanged = incompatible
        XCTAssertThrowsError(try incompatible.importDocument(data, replacing: false))
        XCTAssertEqual(incompatible, unchanged)
    }

    func testDocumentTransferPlaybackAndReplacement() throws {
        let early = PodcastVideoShot(title: "Early", start: 5, end: 10)
        let late = PodcastVideoShot(title: "Late", start: 50, end: 60)
        let id = try XCTUnwrap(model.add(try PodcastVideoShotsProject(name: "Transfer", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        XCTAssertTrue(model.edit(id) { try $0.save(late) })
        XCTAssertTrue(model.edit(id) { try $0.save(early) })
        let data = try project().documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().shots.count, 2)
        XCTAssertEqual(try project().shots.map { $0.start }, [5.0, 50.0])
        XCTAssertNotEqual(try project().shots.first?.id, early.id)

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data(), replacing: true) })
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["version"] = 2
        let unsupported = try JSONSerialization.data(withJSONObject: object)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[2], removeOutOfRange: true) })
        XCTAssertEqual(model.state, before)

        var value = try project()
        try value.preparePlayback()
        XCTAssertEqual(try value.playbackCursor().segment.start, 5)
        value.recordPlayback(10)
        XCTAssertEqual(try value.advancePlayback(), .continuePlaying)
        XCTAssertEqual(try value.playbackCursor().segment.start, 50)
        value.recordPlayback(60)
        _ = try value.advancePlayback()
        XCTAssertTrue(value.timeline.finished)
        try value.preparePlayback()
        XCTAssertEqual(value.position, 5)
        XCTAssertThrowsError(try value.seekPlayback(to: -1))
        XCTAssertThrowsError(try value.seekPlayback(to: .nan))

        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().shots.count, 1)
        XCTAssertEqual(try project().audio.trackID, tracks[1].id)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertTrue(model.play(id))
        model.stop()
        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))
        XCTAssertThrowsError(try PodcastVideoShotsProject(name: "Empty", track: tracks[2]))
        XCTAssertThrowsError(try PodcastVideoShotsProject(name: " ", track: tracks[0]))
    }

    func testPersistenceUndoAndCorruptedStoreRecovery() throws {
        let early = PodcastVideoShot(title: "Early", start: 5, end: 10)
        let late = PodcastVideoShot(title: "Late", start: 50, end: 60)
        let id = try XCTUnwrap(model.add(try PodcastVideoShotsProject(name: "Saved", track: tracks[0])))
        XCTAssertTrue(model.edit(id) { try $0.save(early) })
        let savedState = model.state
        XCTAssertTrue(model.edit(id) { try $0.save(late) })
        model.undo()
        XCTAssertEqual(model.state, savedState)

        let reloaded = PodcastVideoShotsModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastVideoShotsProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)
        let encoded = try JSONEncoder().encode(try project())
        XCTAssertEqual(try JSONDecoder().decode(PodcastVideoShotsProject.self, from: encoded), try project())

        var damaged = try project()
        damaged.id = UUID()
        damaged.shots[0].end = 1000
        let readableObject = try JSONSerialization.jsonObject(with: encoded)
        let damagedObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(damaged))
        let mixed = try JSONSerialization.data(withJSONObject: [
            "projects": [readableObject, damagedObject],
            "selectedID": damaged.id.uuidString
        ] as [String: Any])
        try mixed.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.save(late) })
        XCTAssertEqual(try Data(contentsOf: storeURL), mixed)
        XCTAssertTrue(model.salvageUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertEqual(model.state.projects.map { $0.id }, [id])

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertTrue(model.state.projects.isEmpty)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        var attachedProject = try PodcastVideoShotsProject(name: "Attached", track: tracks[0])
        try attachedProject.save(early)
        let attached = try XCTUnwrap(player.podcastVideoShots.add(attachedProject))
        let saved = try StudyFileStore<AudioProjectState<PodcastVideoShotsProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-video-shots.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
        XCTAssertEqual(saved?.projects.first, attachedProject)
    }
}
