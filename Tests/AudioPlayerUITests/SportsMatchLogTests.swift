import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class SportsMatchLogTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: SportsMatchModel!

    private var storeURL: URL { directory.appendingPathComponent("sports-match-log.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("sports-match-log-\(UUID().uuidString)", isDirectory: true)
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
        model = SportsMatchModel()
        model.attach(StudyFileStore<AudioProjectState<SportsMatchProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }


    private func project() throws -> SportsMatchProject {
        try XCTUnwrap(model.state.selected)
    }
    func testScoringLeadChangesAndStatistics() throws {
        var value = try SportsMatchProject(name: "Final", track: tracks[0])
        try value.setTeams(home: " Hawks ", away: "Owls")
        let first = SportsMatchEvent(title: "Opening basket", start: 2, end: 8,
                                     side: .home, player: "Mina", points: 2)
        let second = SportsMatchEvent(title: "Three pointer", start: 20, end: 25,
                                      side: .away, player: "Jun", points: 3)
        let foul = SportsMatchEvent(title: "Reach in", start: 40, end: 45, period: 2,
                                    side: .home, kind: .foul, player: "mina")
        let third = SportsMatchEvent(title: "Free throws", start: 60, end: 65, period: 2,
                                     side: .home, player: "Mina", points: 2)
        for event in [third, first, foul, second] { try value.save(event) }

        XCTAssertEqual(value.events.map { $0.id }, [first.id, second.id, foul.id, third.id])
        XCTAssertEqual(value.homeTeam, "Hawks")
        XCTAssertEqual(value.homeScore, 4)
        XCTAssertEqual(value.awayScore, 3)
        XCTAssertEqual(value.resultText, "Leader: Hawks by 1")
        XCTAssertEqual(value.scoreLines.map { $0.leadChange }, [true, true, false, true])
        XCTAssertEqual(value.periods, [
            SportsPeriodScore(period: 1, home: 2, away: 3),
            SportsPeriodScore(period: 2, home: 2, away: 0)
        ])
        let mina = try XCTUnwrap(value.playerStats.first(where: { $0.side == .home }))
        XCTAssertEqual(mina.points, 4)
        XCTAssertEqual(mina.fouls, 1)

        try value.setOverturned(true, for: third.id)
        XCTAssertEqual(value.homeScore, 2)
        XCTAssertEqual(value.resultText, "Leader: Owls by 1")
        try value.markLeadChangesAsHighlights()
        XCTAssertEqual(value.events.filter { $0.highlight }.map { $0.id }, [first.id, second.id])

        try value.swapSides()
        XCTAssertEqual(value.homeTeam, "Owls")
        XCTAssertEqual(value.homeScore, 3)
        XCTAssertEqual(value.awayScore, 2)
        try value.setOverturned(false, for: third.id)
        XCTAssertEqual(value.awayScore, 4)
    }

    func testValidationSubstitutionsAndFinalization() throws {
        var value = try SportsMatchProject(name: "Final", track: tracks[0])
        XCTAssertThrowsError(try value.setFinalized(true))
        XCTAssertThrowsError(try value.setTeams(home: "Hawks", away: "hawks"))
        XCTAssertThrowsError(try value.markLeadChangesAsHighlights())

        let sub = SportsMatchEvent(title: "Change", start: 10, end: 15, period: 2,
                                   kind: .substitution, player: "Mina", replacement: "Lee")
        let comment = SportsMatchEvent(title: "Crowd reacts", start: 50, end: 55, period: 2,
                                       kind: .commentary, points: 9, replacement: "Ignored")
        try value.save(sub)
        try value.save(comment)
        XCTAssertEqual(value.events[1].points, 0)
        XCTAssertEqual(value.events[1].replacement, "")
        XCTAssertThrowsError(try value.setOverturned(true, for: comment.id))

        let before = value
        XCTAssertThrowsError(try value.save(SportsMatchEvent(
            title: "Late first period", start: 70, end: 75, period: 1)))
        XCTAssertThrowsError(try value.save(SportsMatchEvent(
            title: "Bad substitution", start: 70, end: 75, period: 2,
            kind: .substitution, player: "Mina", replacement: "MINA")))
        XCTAssertThrowsError(try value.save(SportsMatchEvent(
            title: "No points", start: 70, end: 75, period: 2, points: 0)))
        XCTAssertThrowsError(try value.save(SportsMatchEvent(
            title: "Bad period", start: 70, end: 75, period: 13)))
        XCTAssertEqual(value, before)

        try value.setFinalized(true)
        XCTAssertEqual(value.resultText, "Draw")
        XCTAssertThrowsError(try value.remove(sub.id))
        XCTAssertThrowsError(try value.save(sub))
        XCTAssertThrowsError(try value.swapSides())
        XCTAssertThrowsError(try value.replaceAudio(with: tracks[1], removeOutOfRange: true))
        let data = try value.documentData()
        XCTAssertThrowsError(try value.importDocument(data, replacing: true))
        try value.setHighlight(true, for: sub.id)
        XCTAssertTrue(value.events[0].highlight)

        try value.setFinalized(false)
        try value.remove(sub.id)
        XCTAssertEqual(value.events.map { $0.id }, [comment.id])
    }

    func testFilteredPlaybackWithContext() throws {
        let id = try XCTUnwrap(model.add(try SportsMatchProject(name: "Final", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        let first = SportsMatchEvent(title: "Home goal", start: 2, end: 8, side: .home)
        let second = SportsMatchEvent(title: "Away goal", start: 40, end: 50, period: 2,
                                      side: .away, points: 2)
        let foul = SportsMatchEvent(title: "Foul", start: 95, end: 99, period: 2,
                                    side: .home, kind: .foul, highlight: true)
        XCTAssertTrue(model.edit(id) {
            try $0.save(first)
            try $0.save(second)
            try $0.save(foul)
            try $0.configure(mode: .scoring, period: nil, side: nil, contextSeconds: 3)
        })
        XCTAssertEqual(try project().playbackSegments.map { $0.start }, [0, 37])
        XCTAssertEqual(try project().playbackSegments.map { $0.end }, [11, 53])
        XCTAssertTrue(model.edit(id, undo: false) { try $0.select(second.id) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 37, accuracy: 0.001)
        model.stop()
        XCTAssertFalse(model.edit(id) { try $0.select(foul.id) })

        XCTAssertTrue(model.edit(id) {
            try $0.configure(mode: .highlights, period: 2, side: .home, contextSeconds: 3)
        })
        XCTAssertEqual(try project().visibleEvents.map { $0.id }, [foul.id])
        XCTAssertEqual(try project().playbackSegments.map { $0.end }, [100])

        let before = model.state
        XCTAssertFalse(model.edit(id) {
            try $0.configure(mode: .all, period: 0, side: nil, contextSeconds: 0)
        })
        XCTAssertFalse(model.edit(id) {
            try $0.configure(mode: .all, period: nil, side: nil, contextSeconds: .nan)
        })
        XCTAssertFalse(model.edit(id) {
            try $0.save(SportsMatchEvent(title: "", start: 0, end: 5))
        })
        XCTAssertEqual(model.state, before)
    }

    func testTransferReplacementPersistenceAndRecovery() throws {
        let id = try XCTUnwrap(model.add(try SportsMatchProject(name: "Final", track: tracks[0])))
        let early = SportsMatchEvent(title: "Goal, from distance", start: 5, end: 10, player: "Mina")
        let late = SportsMatchEvent(title: "Equalizer", start: 50, end: 60, period: 2, side: .away)
        XCTAssertTrue(model.edit(id) {
            try $0.setTeams(home: "Hawks", away: "Owls")
            try $0.save(early)
            try $0.save(late)
        })
        let data = try project().documentData()
        let csv = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"Goal, from distance\""))
        XCTAssertTrue(csv.contains("\"Hawks\""))
        XCTAssertTrue(csv.hasSuffix("false,false,1,1\n"))

        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertEqual(try project().events.count, 4)
        XCTAssertEqual(Set(try project().events.map { $0.id }).count, 4)

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        var document = try JSONDecoder().decode(SportsMatchDocument.self, from: data)
        document.version = 2
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        document.version = 1
        var mismatch = document
        mismatch.homeTeam = "Bears"
        let mismatchData = try JSONEncoder().encode(mismatch)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(mismatchData, replacing: false) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertEqual(model.state, before)

        let reloaded = SportsMatchModel()
        reloaded.attach(StudyFileStore<AudioProjectState<SportsMatchProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().events.count, 2)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })

        mismatch.events = [early]
        let replacement = try JSONEncoder().encode(mismatch)
        XCTAssertTrue(model.edit(id) { try $0.importDocument(replacement, replacing: true) })
        XCTAssertEqual(try project().events.count, 1)
        XCTAssertEqual(try project().homeTeam, "Bears")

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
        let attached = try XCTUnwrap(player.sportsMatchLogs.add(
            try SportsMatchProject(name: "Attached", track: tracks[0])
        ))
        let saved = try StudyFileStore<AudioProjectState<SportsMatchProject>>(
            fileURL: directory.appendingPathComponent("chapters-sports-match-log.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
    }
}
