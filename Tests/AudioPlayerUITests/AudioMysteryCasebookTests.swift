import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class AudioMysteryCasebookTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: AudioMysteryModel!

    private var storeURL: URL { directory.appendingPathComponent("audio-mystery.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("audio-mystery-\(UUID().uuidString)", isDirectory: true)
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
        model = AudioMysteryModel()
        model.attach(StudyFileStore<AudioProjectState<AudioMysteryProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }


    private func project() throws -> AudioMysteryProject {
        try XCTUnwrap(model.state.selected)
    }

    func testSuspectScoringVerificationAndContradictions() throws {
        var value = try AudioMysteryProject(name: "Case", track: tracks[0])
        let anna = MysterySuspect(name: "  Anna  ", motive: "Inheritance", alibi: "At the station")
        let ben = MysterySuspect(name: "Ben")
        try value.saveSuspect(anna)
        try value.saveSuspect(ben)
        XCTAssertEqual(value.suspects[0].name, "Anna")

        let first = MysteryClue(title: "Footsteps", start: 30, end: 40, kind: .backgroundSound,
                                suspectID: anna.id, effect: .implicates, reliability: 3)
        let second = MysteryClue(title: "Ticket", start: 10, end: 20, kind: .document,
                                 suspectID: anna.id, effect: .exonerates, reliability: 2,
                                 contradictsID: first.id)
        try value.save(first)
        try value.save(second)
        XCTAssertEqual(value.clues.map { $0.id }, [second.id, first.id])
        XCTAssertEqual(value.score(for: anna.id), 0)
        XCTAssertEqual(value.contradictions(of: first.id).map { $0.id }, [second.id])
        XCTAssertEqual(value.contradictions(of: second.id).map { $0.id }, [first.id])

        try value.setVerified(true, clue: first.id)
        XCTAssertEqual(value.score(for: anna.id), 3)
        XCTAssertEqual(value.rankedSuspects.first?.id, anna.id)
        try value.setVerified(true, clue: second.id)
        XCTAssertEqual(value.score(for: anna.id), 1)

        var checked = value.suspects[0]
        checked.alibiStatus = .confirmed
        try value.saveSuspect(checked)
        XCTAssertEqual(value.score(for: anna.id), -2)
        XCTAssertEqual(value.rankedSuspects.first?.id, ben.id)

        try value.setDismissed(true, suspect: ben.id)
        XCTAssertEqual(value.rankedSuspects.last?.id, ben.id)

        try value.remove(first.id)
        XCTAssertNil(value.clues[0].contradictsID)
        try value.removeSuspect(anna.id)
        XCTAssertNil(value.clues[0].suspectID)
        XCTAssertEqual(value.clues[0].effect, .neutral)
    }

    func testAccusationRequiresEvidenceAndLocksSolvedCase() throws {
        var value = try AudioMysteryProject(name: "Case", track: tracks[0])
        let anna = MysterySuspect(name: "Anna")
        let ben = MysterySuspect(name: "Ben")
        try value.saveSuspect(anna)
        try value.saveSuspect(ben)
        let clue = MysteryClue(title: "Key", start: 10, end: 20, suspectID: anna.id,
                               effect: .implicates)
        try value.save(clue)
        XCTAssertThrowsError(try value.accuse(anna.id, reasoning: "She had the key"))
        try value.setVerified(true, clue: clue.id)
        XCTAssertThrowsError(try value.accuse(anna.id, reasoning: " "))
        XCTAssertThrowsError(try value.accuse(ben.id, reasoning: "No evidence"))

        try value.accuse(anna.id, reasoning: "She had the key")
        XCTAssertEqual(value.pendingAccusation?.clueIDs, [clue.id])
        XCTAssertThrowsError(try value.accuse(anna.id, reasoning: "Again"))
        try value.resolveAccusation(correct: false)
        XCTAssertFalse(value.isSolved)

        try value.accuse(anna.id, reasoning: "Second attempt")
        var edited = value.clues[0]
        edited.detail = "The key was found in her coat"
        try value.save(edited)
        XCTAssertNil(value.pendingAccusation)
        XCTAssertEqual(value.accusations.count, 1)

        try value.setDismissed(true, suspect: anna.id)
        XCTAssertThrowsError(try value.accuse(anna.id, reasoning: "Dismissed"))
        try value.setDismissed(false, suspect: anna.id)
        try value.accuse(anna.id, reasoning: "The key was in her coat")
        try value.resolveAccusation(correct: true)
        XCTAssertTrue(value.isSolved)
        XCTAssertThrowsError(try value.remove(clue.id))
        XCTAssertThrowsError(try value.saveSuspect(MysterySuspect(name: "Cara")))
        XCTAssertThrowsError(try value.importDocument(try value.documentData(), replacing: true))

        try value.reopen()
        XCTAssertFalse(value.isSolved)
        XCTAssertTrue(value.accusations.isEmpty)
    }

    func testPlaybackFiltersAndInvalidEvidence() throws {
        let id = try XCTUnwrap(model.add(try AudioMysteryProject(name: "Case", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        let anna = MysterySuspect(name: "Anna")
        let first = MysteryClue(title: "Door", start: 10, end: 20, suspectID: anna.id,
                                effect: .implicates, verified: true)
        let second = MysteryClue(title: "Voice", start: 18, end: 25)
        XCTAssertTrue(model.edit(id) {
            try $0.saveSuspect(anna)
            try $0.save(first)
            try $0.save(second)
        })
        XCTAssertEqual(try project().playbackSegments.map { $0.start }, [10])
        XCTAssertEqual(try project().playbackSegments.map { $0.end }, [25])
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        model.stop()

        XCTAssertTrue(model.edit(id) { try $0.configure(mode: .unverified, suspect: nil) })
        XCTAssertEqual(try project().playbackSegments.map { $0.start }, [18])
        XCTAssertFalse(model.edit(id) { try $0.select(first.id) })

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.saveSuspect(MysterySuspect(name: "ANNA")) })
        XCTAssertFalse(model.edit(id) {
            try $0.saveSuspect(MysterySuspect(name: "Ben", alibiStatus: .confirmed))
        })
        XCTAssertFalse(model.edit(id) {
            try $0.save(MysteryClue(title: "Unknown", start: 30, end: 40, suspectID: UUID()))
        })
        XCTAssertFalse(model.edit(id) {
            try $0.save(MysteryClue(title: "Outside", start: 90, end: 110))
        })
        var selfConflict = first
        selfConflict.contradictsID = first.id
        XCTAssertFalse(model.edit(id) { try $0.save(selfConflict) })
        XCTAssertFalse(model.edit(id) { try $0.configure(mode: .clues, suspect: UUID()) })
        XCTAssertEqual(model.state, before)

        XCTAssertTrue(model.edit(id) { try $0.configure(mode: .clues, suspect: anna.id) })
        XCTAssertEqual(try project().visibleClues.map { $0.id }, [first.id])
        XCTAssertTrue(model.edit(id) { try $0.removeSuspect(anna.id) })
        XCTAssertNil(try project().suspectFilter)
    }

    func testTransferReplacementPersistenceAndRecovery() throws {
        let id = try XCTUnwrap(model.add(try AudioMysteryProject(name: "Case", track: tracks[0])))
        let anna = MysterySuspect(name: "Anna")
        let early = MysteryClue(title: "Early, clue", start: 5, end: 10, suspectID: anna.id,
                                effect: .implicates, verified: true)
        let late = MysteryClue(title: "Late clue", start: 50, end: 60, contradictsID: early.id)
        XCTAssertTrue(model.edit(id) {
            try $0.saveSuspect(anna)
            try $0.save(early)
            try $0.save(late)
            try $0.accuse(anna.id, reasoning: "The early clue")
        })
        let data = try project().documentData()
        XCTAssertTrue(String(decoding: try project().csvData(), as: UTF8.self).contains("\"Early, clue\""))

        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertEqual(try project().suspects.count, 1)
        XCTAssertEqual(try project().clues.count, 4)
        let imported = try XCTUnwrap(try project().clues.first {
            $0.title == "Late clue" && $0.id != late.id
        })
        let target = try XCTUnwrap(imported.contradictsID)
        XCTAssertNotEqual(target, early.id)
        XCTAssertTrue(try project().clues.contains { $0.id == target && !$0.verified })
        XCTAssertNil(try project().pendingAccusation)

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        var document = try JSONDecoder().decode(MysteryDocument.self, from: data)
        document.version = 2
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        document.version = 1
        document.suspects[0].motive = "Different motive"
        let conflicting = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(conflicting, replacing: false) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertEqual(model.state, before)

        let reloaded = AudioMysteryModel()
        reloaded.attach(StudyFileStore<AudioProjectState<AudioMysteryProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().clues.count, 2)
        XCTAssertTrue(try project().clues.allSatisfy { !$0.verified })

        let shortened = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(model.state, shortened)
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[0], removeOutOfRange: false) })
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().clues.count, 2)
        XCTAssertTrue(try project().accusations.isEmpty)

        try FileManager.default.removeItem(at: tracks[0].url)
        XCTAssertFalse(model.play(id))

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.removeSuspect(anna.id) })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.audioMysteryCases.add(
            try AudioMysteryProject(name: "Attached", track: tracks[0])
        ))
        let saved = try StudyFileStore<AudioProjectState<AudioMysteryProject>>(
            fileURL: directory.appendingPathComponent("chapters-audio-mystery.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
    }
}
