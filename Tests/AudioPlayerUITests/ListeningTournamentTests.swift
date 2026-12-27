import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ListeningTournamentTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: ListeningTournamentModel!

    private var storeURL: URL { directory.appendingPathComponent("tournaments.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("listening-tournaments-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tracks = (0..<5).map { index in
            AudioTrack(
                url: directory.appendingPathComponent("\(index).mp3"),
                title: "Song \(index + 1)",
                artist: "Artist",
                duration: index == 4 ? 8 : 120
            )
        }
        for track in tracks {
            try Data([1, 2, 3]).write(to: track.url)
        }
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: tracks,
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine)
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = ListeningTournamentModel()
        model.attach(StudyFileStore<ListeningTournamentState>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func create(count: Int = 4, blind: Bool = true, requireListening: Bool = true) throws -> UUID {
        try XCTUnwrap(model.create(
            name: "Favorites",
            trackIDs: tracks.prefix(count).map(\.id),
            blind: blind,
            requireListening: requireListening
        ))
    }

    func testBracketSizesAndByes() throws {
        for count in [2, 3, 4, 5] {
            let tournament = try ListeningTournament(name: "Bracket", tracks: Array(tracks.prefix(count)))
            XCTAssertNoThrow(try tournament.validate())
            let byes = tournament.rounds[0].filter(\.isBye).count
            XCTAssertEqual(byes, [2: 0, 3: 1, 4: 0, 5: 3][count])
            XCTAssertEqual(tournament.requiredDecisionCount, count - 1)
            XCTAssertNotNil(tournament.nextMatch)
            XCTAssertEqual(tournament.rounds.last?.count, 1)
        }

        let maximum = (0..<32).map { index in
            AudioTrack(url: directory.appendingPathComponent("max-\(index).mp3"), duration: 10)
        }
        let full = try ListeningTournament(name: "Maximum", tracks: maximum)
        XCTAssertEqual(full.rounds.map(\.count), [16, 8, 4, 2, 1])
        XCTAssertNoThrow(try full.validate())

        XCTAssertThrowsError(try ListeningTournament(name: "One", tracks: [tracks[0]]))
        XCTAssertThrowsError(try ListeningTournament(name: "Duplicate", tracks: [tracks[0], tracks[0]]))
        XCTAssertThrowsError(try ListeningTournament(name: " ", tracks: tracks))
        XCTAssertThrowsError(try ListeningTournament(name: "Short", tracks: tracks, excerptLength: 0))
        XCTAssertThrowsError(try ListeningTournament(
            name: "Too Many",
            tracks: maximum + [AudioTrack(url: directory.appendingPathComponent("extra.mp3"), duration: 10)]
        ))
    }

    func testListeningRequirementVotingAndChampion() throws {
        let id = try create(count: 3, blind: false)
        var steps = 0
        while let match = model.state.selected?.nextMatch {
            steps += 1
            XCTAssertFalse(model.vote(id, matchID: match.id, side: .first))
            XCTAssertTrue(model.play(id, matchID: match.id, side: .first))
            XCTAssertFalse(model.vote(id, matchID: match.id, side: .first))
            XCTAssertTrue(model.play(id, matchID: match.id, side: .second))
            XCTAssertTrue(model.vote(id, matchID: match.id, side: .second, note: "  Clearer vocals  "))
            XCTAssertFalse(model.isActive)
            XCTAssertFalse(model.vote(id, matchID: match.id, side: .first))
            if steps > 5 { break }
        }
        let tournament = try XCTUnwrap(model.state.selected)
        XCTAssertEqual(steps, 2)
        XCTAssertNotNil(tournament.champion)
        XCTAssertEqual(tournament.decidedCount, 2)
        XCTAssertTrue(tournament.report().contains("Clearer vocals"))
        XCTAssertNoThrow(try tournament.validate())

        model.undo()
        XCTAssertNil(model.state.selected?.champion)
        XCTAssertEqual(model.state.selected?.decidedCount, 1)
    }

    func testExcerptPlacementAndShortRecordings() throws {
        var tournament = try ListeningTournament(name: "Excerpts", tracks: tracks, excerptLength: 30)
        let long = tracks[0]
        XCTAssertEqual(try tournament.excerpt(for: long).start, 0)
        tournament.placement = .middle
        XCTAssertEqual(try tournament.excerpt(for: long).start, 45)
        tournament.placement = .end
        let ending = try tournament.excerpt(for: long)
        XCTAssertEqual(ending.start, 90)
        XCTAssertEqual(ending.end, 120)
        let short = try tournament.excerpt(for: tracks[4])
        XCTAssertEqual(short.start, 0)
        XCTAssertEqual(short.end, 8)

        let unknown = AudioTrack(url: directory.appendingPathComponent("unknown.mp3"), duration: 0)
        XCTAssertThrowsError(try tournament.excerpt(for: unknown))

        let id = try create(count: 2)
        XCTAssertFalse(model.configure(id, excerptLength: 601, placement: .end, requireListening: false))
        XCTAssertTrue(model.configure(id, excerptLength: 10, placement: .end, requireListening: false))
        let match = try XCTUnwrap(model.state.selected?.nextMatch)
        XCTAssertTrue(model.play(id, matchID: match.id, side: .first))
        XCTAssertEqual(player.currentTime, 110, accuracy: 0.001)
        engine.currentTime = 120
        model.check()
        XCTAssertFalse(model.isActive)
    }

    func testBlindModeResetAndPersistence() throws {
        let id = try create(count: 5)
        var tournament = try XCTUnwrap(model.state.selected)
        let first = tournament.entries[0]
        XCTAssertEqual(tournament.displayName(first.id), "Recording 1")
        XCTAssertFalse(tournament.report().contains(first.title))

        let match = try XCTUnwrap(tournament.nextMatch)
        XCTAssertTrue(model.play(id, matchID: match.id, side: .first))
        model.togglePause()
        XCTAssertFalse(player.isPlaying)
        model.togglePause()
        XCTAssertTrue(player.isPlaying)
        XCTAssertTrue(model.seek(to: 10))
        XCTAssertFalse(model.seek(to: 30))
        model.stop()

        XCTAssertTrue(model.reveal(id))
        XCTAssertEqual(model.state.selected?.displayName(first.id), first.title)

        let restored = ListeningTournamentModel()
        restored.attach(StudyFileStore<ListeningTournamentState>(fileURL: storeURL))
        XCTAssertEqual(restored.state, model.state)
        XCTAssertFalse(restored.isActive)

        XCTAssertTrue(model.reset(id, shuffle: true))
        tournament = try XCTUnwrap(model.state.selected)
        XCTAssertTrue(tournament.hidesIdentities)
        XCTAssertEqual(tournament.decidedCount, 0)
        XCTAssertEqual(Set(tournament.entries.map(\.trackID)), Set(tracks.map(\.id)))
        XCTAssertTrue(tournament.rounds.flatMap { $0 }.allSatisfy { $0.listened.isEmpty })
        XCTAssertNoThrow(try tournament.validate())
    }

    func testMissingAudioReplacementAndMutualExclusion() throws {
        let id = try create(count: 2, requireListening: false)
        let tournament = try XCTUnwrap(model.state.selected)
        let match = try XCTUnwrap(tournament.nextMatch)
        let first = try XCTUnwrap(tournament.entry(match.first))
        try FileManager.default.removeItem(at: tracks[0].url)
        XCTAssertTrue(model.isMissing(first))
        XCTAssertFalse(model.play(id, matchID: match.id, side: .first))
        XCTAssertFalse(model.isActive)

        XCTAssertFalse(model.replaceAudio(first.id, with: tracks[1].id, in: id))
        XCTAssertTrue(model.replaceAudio(first.id, with: tracks[2].id, in: id))
        XCTAssertTrue(model.play(id, matchID: match.id, side: .first))
        XCTAssertEqual(player.currentTrack?.id, tracks[2].id)

        let boards = player.chapterPlaylists.soundboards
        boards.connect(player: player)
        let board = try XCTUnwrap(boards.create(name: "Board"))
        let pad = SoundboardPad(name: "Pad", audio: AudioToolSegment(track: tracks[3]))
        XCTAssertTrue(boards.savePad(pad, in: board))
        XCTAssertTrue(boards.trigger(pad.id, in: board))
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(model.play(id, matchID: match.id, side: .second))
        XCTAssertFalse(boards.isActive)

        XCTAssertTrue(player.playFromLibrary(trackID: tracks[4].id))
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(player.isPlaying)

        XCTAssertTrue(model.play(id, matchID: match.id, side: .second))
        player.controller.trackDidFinish()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(model.vote(id, matchID: match.id, side: .first))
    }

    func testExportRecoveryAndFailedWrites() throws {
        let id = try create(count: 2, blind: false)
        let output = directory.appendingPathComponent("report.md")
        XCTAssertTrue(model.exportReport(id, to: output))
        XCTAssertTrue(try String(contentsOf: output, encoding: .utf8).contains("Song 1 versus Song 2"))
        XCTAssertFalse(model.exportReport(id, to: tracks[0].url))
        XCTAssertFalse(model.exportReport(id, to: storeURL))

        XCTAssertTrue(model.delete(id))
        XCTAssertTrue(model.state.tournaments.isEmpty)
        model.undo()
        XCTAssertEqual(model.state.selected?.id, id)

        let corrupt = Data("broken".utf8)
        try corrupt.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.rename(id, to: "Blocked"))
        XCTAssertEqual(try Data(contentsOf: storeURL), corrupt)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), corrupt)

        let blocker = directory.appendingPathComponent("blocker")
        try Data([1]).write(to: blocker)
        let failing = ListeningTournamentModel()
        failing.connect(player: player)
        failing.attach(StudyFileStore<ListeningTournamentState>(fileURL: blocker.appendingPathComponent("data.json")))
        XCTAssertNil(failing.create(name: "Cannot Save", trackIDs: [tracks[0].id, tracks[1].id]))
        XCTAssertTrue(failing.state.tournaments.isEmpty)
        XCTAssertNotNil(failing.errorText)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = player.chapterPlaylists.listeningTournaments
        attached.connect(player: player)
        let attachedID = try XCTUnwrap(attached.create(name: "Attached", trackIDs: [tracks[0].id, tracks[1].id]))
        let saved = try StudyFileStore<ListeningTournamentState>(
            fileURL: directory.appendingPathComponent("chapters-listening-tournaments.json")
        ).load()
        XCTAssertEqual(saved?.tournaments.first?.id, attachedID)
    }

    func testRejectsInconsistentSavedBracket() throws {
        var tournament = try ListeningTournament(name: "Invalid", tracks: Array(tracks.prefix(4)))
        tournament.rounds[1][0].first = tournament.entries[0].id
        XCTAssertThrowsError(try tournament.validate())

        tournament.buildBracket()
        let match = try XCTUnwrap(tournament.nextMatch)
        let outsider = try XCTUnwrap(tournament.entries.first(where: { $0.id != match.first && $0.id != match.second }))
        XCTAssertThrowsError(try tournament.vote(matchID: match.id, winner: outsider.id))
        XCTAssertThrowsError(try tournament.markListened(matchID: match.id, entryID: outsider.id))
    }
}
