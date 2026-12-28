import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastRankedVotingTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var tracks: [AudioTrack] = []
    private var model: PodcastRankedVotingModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-ranked-voting.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-ranked-voting-\(UUID().uuidString)", isDirectory: true)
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
        model = PodcastRankedVotingModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastRankedVotingProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func project() throws -> PodcastRankedVotingProject {
        try XCTUnwrap(model.state.selected)
    }

    private func election() throws -> PodcastRankedVotingProject {
        var value = try PodcastRankedVotingProject(name: "Election", track: tracks[0])
        try value.saveCandidate(PodcastRankedCandidate(title: "Opening", start: 0, end: 10))
        try value.saveCandidate(PodcastRankedCandidate(title: "Interview", start: 20, end: 30))
        try value.saveCandidate(PodcastRankedCandidate(title: "Ending", start: 40, end: 50))
        return value
    }

    func testInstantRunoffTransfersVotesAndCloses() throws {
        var value = try election()
        let ids = value.candidates.map { $0.id }
        try value.saveBallot(voter: "A", choices: [ids[0], ids[2]])
        try value.saveBallot(voter: "B", choices: [ids[0], ids[2]])
        try value.saveBallot(voter: "C", choices: [ids[1], ids[2]])
        try value.saveBallot(voter: "D", choices: [ids[1], ids[2]])
        try value.saveBallot(voter: "E", choices: [ids[2]])
        XCTAssertEqual(value.rounds.count, 2)
        XCTAssertEqual(value.rounds[0].tallies.map { $0.votes }, [2, 2, 1])
        XCTAssertEqual(value.rounds[0].eliminated, ids[2])
        XCTAssertEqual(value.rounds[1].exhausted, 1)

        var runoff = try election()
        let r = runoff.candidates.map { $0.id }
        try runoff.saveBallot(voter: "A", choices: [r[0], r[1]])
        try runoff.saveBallot(voter: "B", choices: [r[0], r[1]])
        try runoff.saveBallot(voter: "C", choices: [r[1], r[0]])
        try runoff.saveBallot(voter: "D", choices: [r[2], r[1]])
        try runoff.saveBallot(voter: "E", choices: [r[1]])
        XCTAssertEqual(runoff.rounds.count, 2)
        XCTAssertEqual(runoff.rounds[0].eliminated, r[2])
        XCTAssertEqual(runoff.winner, r[1])
        XCTAssertEqual(runoff.rounds[1].tallies.first?.votes, 3)

        try runoff.closeVoting()
        XCTAssertTrue(runoff.closed)
        XCTAssertEqual(runoff.playbackSegments.map { $0.start }, [20.0])
        try runoff.select(r[1])
        XCTAssertEqual(runoff.position, 20)
        XCTAssertThrowsError(try runoff.select(r[0]))
        XCTAssertThrowsError(try runoff.saveBallot(voter: "F", choices: [r[0]]))
        XCTAssertThrowsError(try runoff.removeCandidate(r[0], removeBallots: true))
        try runoff.reopenVoting()
        XCTAssertFalse(runoff.closed)
        XCTAssertEqual(runoff.playbackSegments.count, 3)
        XCTAssertThrowsError(try runoff.reopenVoting())
    }

    func testBallotUpdatesRulesAndCandidateRemoval() throws {
        var value = try election()
        let ids = value.candidates.map { $0.id }
        try value.saveBallot(voter: " Mina ", choices: [ids[0]])
        let ballotID = value.ballots[0].id
        let before = value
        XCTAssertThrowsError(try value.setPartialBallots(false))
        XCTAssertThrowsError(try value.removeCandidate(ids[0]))
        XCTAssertThrowsError(try value.saveBallot(voter: "Leo", choices: []))
        XCTAssertThrowsError(try value.saveBallot(voter: "Leo", choices: [ids[0], ids[0]]))
        XCTAssertThrowsError(try value.saveBallot(voter: "Leo", choices: [UUID()]))
        XCTAssertThrowsError(try value.saveBallot(voter: " ", choices: [ids[0]]))
        XCTAssertThrowsError(try value.saveCandidate(PodcastRankedCandidate(title: "opening", start: 60, end: 70)))
        var changed = value.candidates[0]
        changed.end = 12
        XCTAssertThrowsError(try value.saveCandidate(changed))
        XCTAssertEqual(value, before)

        try value.saveBallot(voter: "MINA", choices: [ids[1], ids[0], ids[2]])
        XCTAssertEqual(value.ballots.count, 1)
        XCTAssertEqual(value.ballots[0].id, ballotID)
        try value.setPartialBallots(false)
        XCTAssertThrowsError(try value.saveCandidate(PodcastRankedCandidate(title: "Extra", start: 60, end: 70)))
        try value.setPartialBallots(true)
        try value.removeCandidate(ids[2], removeBallots: true)
        XCTAssertEqual(value.candidates.count, 2)
        XCTAssertTrue(value.ballots.isEmpty)
        XCTAssertThrowsError(try value.closeVoting())

        try value.saveBallot(voter: "Leo", choices: [ids[0]])
        try value.removeBallot(value.ballots[0].id)
        XCTAssertTrue(value.rounds.isEmpty)
        try value.saveBallot(voter: "Leo", choices: [ids[1]])
        try value.clearBallots()
        XCTAssertTrue(value.ballots.isEmpty)
    }

    func testTieBreakingAndExhaustedBallots() throws {
        var value = try election()
        let ids = value.candidates.map { $0.id }
        try value.saveBallot(voter: "A", choices: [ids[0]])
        try value.saveBallot(voter: "B", choices: [ids[1]])
        try value.saveBallot(voter: "C", choices: [ids[2]])
        XCTAssertEqual(value.rounds.count, 3)
        XCTAssertEqual(value.rounds[0].eliminated, ids[2])
        XCTAssertEqual(value.rounds[1].eliminated, ids[1])
        XCTAssertEqual(value.winner, ids[0])
        XCTAssertEqual(value.rounds[2].exhausted, 2)
    }

    func testDocumentTransferPlaybackAndReplacement() throws {
        var source = try election()
        let ids = source.candidates.map { $0.id }
        try source.saveBallot(voter: "Mina", choices: [ids[1], ids[0]])
        try source.closeVoting()
        let data = try source.documentData()
        let id = try XCTUnwrap(model.add(try PodcastRankedVotingProject(name: "Imported", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        let imported = try project()
        XCTAssertTrue(imported.closed)
        XCTAssertEqual(imported.ballots[0].choices.compactMap { imported.candidate($0)?.title }, ["Interview", "Opening"])
        XCTAssertTrue(Set(imported.candidates.map { $0.id }).isDisjoint(with: Set(ids)))
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertTrue(model.edit(id) { try $0.reopenVoting() })

        var extra = source
        try extra.reopenVoting()
        try extra.removeBallot(extra.ballots[0].id)
        try extra.saveBallot(voter: "Leo", choices: [ids[0]])
        let extraData = try extra.documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(extraData, replacing: false) })
        XCTAssertEqual(try project().candidates.count, 3)
        XCTAssertEqual(try project().ballots.map { $0.voter }, ["Mina", "Leo"])
        let csv = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"Mina\",\"1\",\"Interview\""))

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(extraData, replacing: false) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data(), replacing: true) })
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["version"] = 2
        let unsupported = try JSONSerialization.data(withJSONObject: object)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        var invalid = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        invalid["candidates"] = [] as [Any]
        let invalidData = try JSONSerialization.data(withJSONObject: invalid)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(invalidData, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[2], removeOutOfRange: true) })
        XCTAssertEqual(model.state, before)

        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().candidates.map { $0.title }, ["Opening", "Interview"])
        XCTAssertEqual(try project().ballots.count, 2)
        XCTAssertTrue(model.play(id))
        model.stop()
        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))
        XCTAssertThrowsError(try PodcastRankedVotingProject(name: "Empty", track: tracks[2]))
        XCTAssertThrowsError(try PodcastRankedVotingProject(name: " ", track: tracks[0]))
    }

    func testPersistenceUndoAndCorruptedStoreRecovery() throws {
        let id = try XCTUnwrap(model.add(try PodcastRankedVotingProject(name: "Saved", track: tracks[0])))
        XCTAssertTrue(model.edit(id) { try $0.saveCandidate(PodcastRankedCandidate(title: "Early", start: 5, end: 10)) })
        let savedState = model.state
        XCTAssertTrue(model.edit(id) { try $0.saveCandidate(PodcastRankedCandidate(title: "Late", start: 50, end: 60)) })
        model.undo()
        XCTAssertEqual(model.state, savedState)

        let reloaded = PodcastRankedVotingModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastRankedVotingProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)
        let encoded = try JSONEncoder().encode(try project())
        XCTAssertEqual(try JSONDecoder().decode(PodcastRankedVotingProject.self, from: encoded), try project())

        var damaged = try project()
        damaged.id = UUID()
        damaged.candidates[0].end = 1000
        let readableObject = try JSONSerialization.jsonObject(with: encoded)
        let damagedObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(damaged))
        let mixed = try JSONSerialization.data(withJSONObject: [
            "projects": [readableObject, damagedObject],
            "selectedID": damaged.id.uuidString
        ] as [String: Any])
        try mixed.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.saveCandidate(PodcastRankedCandidate(title: "Late", start: 50, end: 60)) })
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
        var attachedProject = try PodcastRankedVotingProject(name: "Attached", track: tracks[0])
        try attachedProject.saveCandidate(PodcastRankedCandidate(title: "Early", start: 5, end: 10))
        let attached = try XCTUnwrap(player.podcastRankedVotings.add(attachedProject))
        let saved = try StudyFileStore<AudioProjectState<PodcastRankedVotingProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-ranked-voting.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
        XCTAssertEqual(saved?.projects.first, attachedProject)
    }
}
