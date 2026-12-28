import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ListeningScavengerHuntTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: ListeningScavengerHuntModel!

    private var storeURL: URL { directory.appendingPathComponent("listening-scavenger-hunt.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("listening-scavenger-hunt-\(UUID().uuidString)", isDirectory: true)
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
        model = ListeningScavengerHuntModel()
        model.attach(StudyFileStore<AudioProjectState<ListeningScavengerHuntProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func create() throws -> UUID {
        try XCTUnwrap(model.add(try ListeningScavengerHuntProject(name: "Hunt", track: tracks[0])))
    }


    private func project() throws -> ListeningScavengerHuntProject {
        try XCTUnwrap(model.state.selected)
    }

    func testDiscoveriesHintsAndSequentialOrder() throws {
        let id = try create()
        let first = ListeningHuntTarget(title: "  Laughter  ", hint: "After a joke", points: 20)
        let second = ListeningHuntTarget(title: "Music", category: .music, points: 30)
        let third = ListeningHuntTarget(title: "Guest", category: .person, points: 10)
        XCTAssertTrue(model.edit(id) {
            try $0.save(first)
            try $0.save(second)
            try $0.save(third)
            try $0.setSequential(true)
        })
        XCTAssertEqual(try project().targets.first?.title, "Laughter")
        XCTAssertFalse(model.edit(id) {
            try $0.discover(second.id, discovery: ListeningHuntDiscovery(start: 20, end: 25))
        })
        XCTAssertTrue(model.edit(id) {
            try $0.revealHint(first.id)
            try $0.discover(first.id, discovery: ListeningHuntDiscovery(start: 10, end: 15, note: " Joke "))
            try $0.discover(second.id, discovery: ListeningHuntDiscovery(start: 14, end: 25))
        })
        XCTAssertEqual(try project().score, 40)
        XCTAssertEqual(try project().maximumScore, 60)
        XCTAssertEqual(try project().targets[0].discovery?.note, "Joke")
        XCTAssertFalse(try project().isComplete)

        XCTAssertTrue(model.edit(id) { try $0.select(first.id) })
        XCTAssertEqual(try project().playbackSegments.map(\.start), [10])
        XCTAssertEqual(try project().playbackSegments.map(\.end), [25])
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        engine.currentTime = 25
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().timeline.finished)

        XCTAssertTrue(model.edit(id) { try $0.clearDiscovery(first.id) })
        XCTAssertEqual(try project().foundCount, 0)
        XCTAssertFalse(model.play(id))
    }

    func testCaptureCurrentPositionAndCompleteRounds() throws {
        let id = try create()
        let target = ListeningHuntTarget(title: "Birds", points: 15)
        XCTAssertTrue(model.edit(id) { try $0.save(target) })
        XCTAssertFalse(model.edit(id) { try $0.finishRound() })
        XCTAssertTrue(model.play(id))
        engine.currentTime = 40
        model.check()
        XCTAssertTrue(model.edit(id) { try $0.discoverAtCurrentPosition(target.id) })
        XCTAssertEqual(try project().targets[0].discovery?.start, 37)
        XCTAssertEqual(try project().targets[0].discovery?.end, 42)

        XCTAssertTrue(model.edit(id) { try $0.finishRound() })
        XCTAssertEqual(try project().rounds.count, 1)
        XCTAssertEqual(try project().rounds[0].score, 15)
        XCTAssertEqual(try project().bestScore, 15)
        XCTAssertEqual(try project().foundCount, 0)
        XCTAssertEqual(try project().position, 0)

        model.undo()
        XCTAssertEqual(try project().rounds.count, 0)
        XCTAssertEqual(try project().foundCount, 1)

        var value = try project()
        value.recordPlayback(0)
        XCTAssertEqual(value.discoveryAroundCurrentPosition().start, 0)
        value.recordPlayback(100)
        let ending = value.discoveryAroundCurrentPosition()
        XCTAssertEqual(ending.start, 97)
        XCTAssertEqual(ending.end, 100)
        try value.discoverAtCurrentPosition(target.id)

        var changed = value.targets[0]
        changed.title = "Seagulls"
        try value.save(changed)
        XCTAssertNil(value.targets[0].discovery)

        for _ in 0..<52 {
            try value.discover(target.id, discovery: ListeningHuntDiscovery(start: 1, end: 2))
            try value.finishRound()
        }
        XCTAssertEqual(value.rounds.count, 50)
    }

    func testValidationStartersAndReordering() throws {
        var value = try ListeningScavengerHuntProject(name: "Hunt", track: tracks[0])
        XCTAssertEqual(try value.addStarterTargets(), 5)
        XCTAssertEqual(try value.addStarterTargets(), 0)
        let before = value

        XCTAssertThrowsError(try value.save(ListeningHuntTarget(title: "LAUGHTER")))
        XCTAssertThrowsError(try value.save(ListeningHuntTarget(title: " ")))
        XCTAssertThrowsError(try value.save(ListeningHuntTarget(title: "Zero", points: 0)))
        XCTAssertThrowsError(try value.save(ListeningHuntTarget(title: "Many", points: 101)))
        let first = value.targets[0].id
        let second = value.targets[1].id
        XCTAssertThrowsError(try value.discover(first, discovery: ListeningHuntDiscovery(start: -1, end: 2)))
        XCTAssertThrowsError(try value.discover(first, discovery: ListeningHuntDiscovery(start: 2, end: .nan)))
        XCTAssertThrowsError(try value.discover(first, discovery: ListeningHuntDiscovery(start: 99, end: 101)))
        XCTAssertThrowsError(try value.move(first, by: -1))
        XCTAssertThrowsError(try value.remove(UUID()))
        XCTAssertEqual(value, before)

        try value.discover(second, discovery: ListeningHuntDiscovery(start: 5, end: 8))
        XCTAssertThrowsError(try value.setSequential(true))
        try value.move(second, by: -1)
        try value.setSequential(true)
        XCTAssertTrue(value.sequential)
        XCTAssertThrowsError(try value.move(second, by: 1))
        XCTAssertEqual(value.targets[0].id, second)

        XCTAssertThrowsError(try ListeningScavengerHuntProject(name: "", track: tracks[0]))
        XCTAssertThrowsError(try ListeningScavengerHuntProject(name: "Empty", track: tracks[2]))
    }

    func testTransferReplacementPersistenceAndRecovery() throws {
        let id = try create()
        let early = ListeningHuntTarget(title: "Rain, thunder", hint: "Weather", points: 10)
        let late = ListeningHuntTarget(title: "Bell", points: 20)
        XCTAssertTrue(model.edit(id) {
            try $0.save(early)
            try $0.save(late)
            try $0.discover(early.id, discovery: ListeningHuntDiscovery(start: 5, end: 10))
            try $0.discover(late.id, discovery: ListeningHuntDiscovery(start: 50, end: 55))
        })
        let data = try project().documentData()
        let document = try JSONDecoder().decode(ListeningHuntDocument.self, from: data)
        XCTAssertTrue(document.targets.allSatisfy { $0.discovery == nil })
        XCTAssertTrue(String(decoding: try project().csvData(), as: UTF8.self).contains("\"Rain, thunder\""))

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        var unsupported = document
        unsupported.version = 2
        let badVersion = try JSONEncoder().encode(unsupported)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(badVersion, replacing: true) })
        let shorter = tracks[1]
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: false) })
        XCTAssertEqual(model.state, before)

        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: true) })
        XCTAssertEqual(try project().foundCount, 1)
        XCTAssertNotNil(try project().targets[0].discovery)

        let reloaded = ListeningScavengerHuntModel()
        reloaded.attach(StudyFileStore<AudioProjectState<ListeningScavengerHuntProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().targets.count, 2)
        XCTAssertEqual(try project().foundCount, 0)

        try FileManager.default.removeItem(at: shorter.url)
        XCTAssertFalse(model.play(id))

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.remove(early.id) })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.listeningScavengerHunts.add(
            try ListeningScavengerHuntProject(name: "Attached", track: tracks[0])
        ))
        let saved = try StudyFileStore<AudioProjectState<ListeningScavengerHuntProject>>(
            fileURL: directory.appendingPathComponent("chapters-listening-scavenger-hunt.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
    }
}
