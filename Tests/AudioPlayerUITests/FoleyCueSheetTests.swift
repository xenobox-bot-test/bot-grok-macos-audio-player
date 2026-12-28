import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class FoleyCueSheetTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: FoleyModel!

    private var storeURL: URL { directory.appendingPathComponent("foley-cue-sheet.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("foley-cue-sheet-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tracks = [100.0, 30.0, 0.0].enumerated().map { index, duration in
            AudioTrack(url: directory.appendingPathComponent("\(index).mp3"),
                       title: "Episode \(index + 1)", duration: duration, kind: .podcast)
        }
        for track in tracks { try Data([1, 2, 3]).write(to: track.url) }
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: tracks,
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine)
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = FoleyModel()
        model.attach(StudyFileStore<AudioProjectState<FoleyProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }


    private func project() throws -> FoleyProject {
        try XCTUnwrap(model.state.selected)
    }

    func testTakesApprovalAndEditing() throws {
        var value = try FoleyProject(name: "Scene", track: tracks[0])
        let door = FoleyCue(title: "  Door slam  ", start: 20, end: 25,
                            category: .impact, props: [" Wood ", "wood", ""], notes: " Close mic ")
        let steps = FoleyCue(title: "Gravel steps", start: 5, end: 10,
                             category: .footsteps, performer: "Mina", props: ["Gravel"])
        try value.save(door)
        try value.save(steps)
        XCTAssertEqual(value.cues.map { $0.id }, [steps.id, door.id])
        XCTAssertEqual(value.cues[1].title, "Door slam")
        XCTAssertEqual(value.cues[1].props, ["Wood"])
        XCTAssertThrowsError(try value.recordTake(door.id, rating: 3))

        try value.assignUnassigned(to: ["Jun", "Mina"])
        XCTAssertEqual(value.cues[1].performer, "Jun")
        XCTAssertThrowsError(try value.assignUnassigned(to: ["Jun"]))

        try value.recordTake(steps.id, rating: 2, note: "Too fast")
        try value.recordTake(steps.id, rating: 5, note: "Good")
        let takes = value.cues[0].takes
        XCTAssertEqual(takes.count, 2)
        try value.approve(takes[1].id, for: steps.id)
        XCTAssertEqual(value.approvedCount, 1)
        XCTAssertEqual(value.performers.first(where: { $0.performer == "Mina" })?.approved, 1)

        var edited = value.cues[0]
        edited.notes = "Use stereo"
        try value.save(edited)
        XCTAssertEqual(value.cues[0].approvedTakeID, takes[1].id)

        edited.performer = "Jun"
        try value.save(edited)
        XCTAssertNil(value.cues[0].approvedTakeID)
        XCTAssertEqual(value.cues[0].takes.count, 2)
        XCTAssertThrowsError(try value.approve(takes[1].id, for: steps.id))

        edited.performer = "Mina"
        try value.save(edited)
        try value.approve(takes[0].id, for: steps.id)
        try value.removeTake(takes[0].id, from: steps.id)
        XCTAssertNil(value.cues[0].approvedTakeID)
        XCTAssertThrowsError(try value.removeTake(takes[0].id, from: steps.id))
    }

    func testConflictsAssignmentAndTiming() throws {
        var value = try FoleyProject(name: "Scene", track: tracks[0])
        let first = FoleyCue(title: "Coat", start: 10, end: 20, category: .cloth,
                             performer: "Mina", props: ["Jacket"])
        let second = FoleyCue(title: "Zipper", start: 21, end: 25, category: .cloth,
                              performer: "mina", props: ["jacket"])
        let third = FoleyCue(title: "Glass", start: 12, end: 15, category: .impact)
        let fourth = FoleyCue(title: "Rain", start: 13, end: 16, category: .ambience)
        for cue in [first, second, third, fourth] { try value.save(cue) }

        XCTAssertFalse(value.hasConflict(first))
        try value.recordTake(first.id, rating: 4)
        let take = try XCTUnwrap(value.cues[0].takes.first)
        try value.approve(take.id, for: first.id)

        try value.configure(mode: .conflicts, category: nil, resetSeconds: 2)
        XCTAssertEqual(Set(value.visibleCues.map { $0.id }), Set([first.id, second.id]))
        XCTAssertEqual(value.conflicts(for: first).map { $0.id }, [second.id])
        XCTAssertEqual(value.sharedProps(for: first), ["Jacket"])
        XCTAssertEqual(value.approvedCount, 0)
        XCTAssertThrowsError(try value.approve(take.id, for: first.id))

        try value.assignUnassigned(to: ["Mina", "Jun"])
        XCTAssertEqual(value.cues.first(where: { $0.id == third.id })?.performer, "Jun")
        XCTAssertEqual(value.cues.first(where: { $0.id == fourth.id })?.performer, "")
        XCTAssertEqual(value.propList.first(where: { $0.id == "jacket" })?.cues, 2)

        try value.duplicate(first.id, at: 50)
        XCTAssertEqual(value.cues.last?.start, 50)
        XCTAssertEqual(value.cues.last?.end, 60)
        XCTAssertEqual(value.cues.last?.takes.count, 0)

        let before = value
        XCTAssertThrowsError(try value.shift(from: first.id, by: 50))
        XCTAssertThrowsError(try value.shift(from: first.id, by: -11))
        XCTAssertThrowsError(try value.shift(from: first.id, by: 0))
        XCTAssertEqual(value, before)

        try value.shift(from: first.id, by: 2)
        XCTAssertEqual(value.cues.first?.start, 12)
        XCTAssertEqual(value.approvedCount, 0)
    }

    func testFilteredPlaybackAndValidation() throws {
        let id = try XCTUnwrap(model.add(try FoleyProject(name: "Scene", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        let first = FoleyCue(title: "Door", start: 10, end: 20, category: .impact, performer: "Mina")
        let second = FoleyCue(title: "Wind", start: 40, end: 50, category: .ambience)
        XCTAssertTrue(model.edit(id) {
            try $0.save(first)
            try $0.save(second)
            try $0.recordTake(first.id, rating: 5)
            let take = try XCTUnwrap($0.cues[0].takes.first)
            try $0.approve(take.id, for: first.id)
            try $0.configure(mode: .approved, category: nil, resetSeconds: 0)
        })
        XCTAssertEqual(try project().playbackSegments.map { $0.start }, [10])
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        model.stop()
        XCTAssertFalse(model.edit(id) { try $0.select(second.id) })

        XCTAssertTrue(model.edit(id) {
            try $0.configure(mode: .pending, category: .ambience, resetSeconds: 0)
        })
        XCTAssertEqual(try project().visibleCues.map { $0.id }, [second.id])

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.save(FoleyCue(title: "", start: 0, end: 5)) })
        XCTAssertFalse(model.edit(id) { try $0.save(FoleyCue(title: "Bad", start: 99, end: 101)) })
        XCTAssertFalse(model.edit(id) { try $0.recordTake(first.id, rating: 6) })
        XCTAssertFalse(model.edit(id) { try $0.assignUnassigned(to: [" ", ""]) })
        XCTAssertFalse(model.edit(id) { try $0.duplicate(first.id, at: 95) })
        XCTAssertFalse(model.edit(id) {
            try $0.configure(mode: .all, category: nil, resetSeconds: 31)
        })
        XCTAssertEqual(model.state, before)
    }

    func testTransferReplacementPersistenceAndRecovery() throws {
        let id = try XCTUnwrap(model.add(try FoleyProject(name: "Scene", track: tracks[0])))
        let early = FoleyCue(title: "Keys, dropping", start: 5, end: 10,
                             performer: "Mina", props: ["Keys"])
        let late = FoleyCue(title: "Thunder", start: 50, end: 60, category: .ambience)
        XCTAssertTrue(model.edit(id) {
            try $0.save(early)
            try $0.save(late)
            try $0.recordTake(early.id, rating: 4)
            let take = try XCTUnwrap($0.cues[0].takes.first)
            try $0.approve(take.id, for: early.id)
            try $0.configure(mode: .all, category: nil, resetSeconds: 1)
        })
        let data = try project().documentData()
        let csv = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"Keys, dropping\""))
        XCTAssertTrue(csv.contains("\"Approved\""))

        var additional = try JSONDecoder().decode(FoleyDocument.self, from: data)
        for index in additional.cues.indices {
            additional.cues[index].start += 10
            additional.cues[index].end += 10
        }
        let additionalData = try JSONEncoder().encode(additional)
        XCTAssertTrue(model.edit(id) { try $0.importDocument(additionalData, replacing: false) })
        XCTAssertEqual(try project().cues.count, 4)
        XCTAssertEqual(Set(try project().cues.map { $0.id }).count, 4)
        XCTAssertEqual(try project().approvedCount, 2)
        XCTAssertEqual(Set(try project().cues.flatMap { $0.takes.map { $0.id } }).count, 2)

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        var document = try JSONDecoder().decode(FoleyDocument.self, from: data)
        document.version = 2
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        document.version = 1
        var brokenCue = document
        brokenCue.cues[0].approvedTakeID = UUID()
        let brokenData = try JSONEncoder().encode(brokenCue)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(brokenData, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertEqual(model.state, before)

        let reloaded = FoleyModel()
        reloaded.attach(StudyFileStore<AudioProjectState<FoleyProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().cues.count, 2)
        XCTAssertEqual(try project().approvedCount, 0)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })

        document.cues = [early]
        document.resetSeconds = 3
        let replacement = try JSONEncoder().encode(document)
        XCTAssertTrue(model.edit(id) { try $0.importDocument(replacement, replacing: true) })
        XCTAssertEqual(try project().cues.count, 1)
        XCTAssertEqual(try project().resetSeconds, 3)

        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.remove(early.id) })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.foleyCueSheets.add(
            try FoleyProject(name: "Attached", track: tracks[0])
        ))
        let saved = try StudyFileStore<AudioProjectState<FoleyProject>>(
            fileURL: directory.appendingPathComponent("chapters-foley-cue-sheet.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
    }
}
