import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastDecisionTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: PodcastDecisionModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-decisions.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-decisions-\(UUID().uuidString)", isDirectory: true)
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
        model = PodcastDecisionModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastDecisionProject>>(fileURL: storeURL))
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
        try XCTUnwrap(model.add(try PodcastDecisionProject(name: "Test episode", track: tracks[0])))
    }

    private func project() throws -> PodcastDecisionProject {
        try XCTUnwrap(model.state.selected)
    }

    func testCorruptStorageRecoveryAndPlayerPersistence() throws {
        let id = try create()
        let broken = Data("broken".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.play(id))
        XCTAssertFalse(model.edit(id) { $0.name = "Blocked" })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertTrue(model.state.projects.isEmpty)
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), broken)

        XCTAssertThrowsError(try PodcastDecisionProject(name: "  ", track: tracks[0]))
        XCTAssertThrowsError(try PodcastDecisionProject(name: "Empty audio", track: tracks[2]))
        XCTAssertFalse(model.edit(UUID()) { $0.name = "Missing" })

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.podcastDecisions.add(
            try PodcastDecisionProject(name: "Attached", track: tracks[1])
        ))
        let saved = try StudyFileStore<AudioProjectState<PodcastDecisionProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-decisions.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
    }

    private func populate(_ id: UUID) throws -> [PodcastDecisionOption] {
        let project = try XCTUnwrap(model.project(id))
        let firstCriterion = project.criteria[0].id.uuidString
        let secondCriterion = project.criteria[1].id.uuidString
        let a = PodcastDecisionOption(title: "Rent a studio", start: 10, end: 20,
                                      scores: [firstCriterion: 4, secondCriterion: 2])
        let b = PodcastDecisionOption(title: "Work from home", start: 40, end: 50, notes: "Lower cost",
                                      scores: [firstCriterion: 3, secondCriterion: 5])
        let c = PodcastDecisionOption(title: "Shared office", start: 60, end: 70)
        XCTAssertTrue(model.edit(id) {
            try $0.saveOption(c)
            try $0.saveOption(a)
            try $0.saveOption(b)
        })
        return [a, b, c]
    }

    func testWeightedRankingDecisionsAndPersistence() throws {
        let id = try create()
        let options = try populate(id)
        let a = options[0]
        let b = options[1]
        let c = options[2]
        XCTAssertEqual(try XCTUnwrap(try project().score(for: a)), 3, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(try project().score(for: b)), 4, accuracy: 0.001)
        XCTAssertEqual(try project().rankedOptions.map(\.id), [b.id, a.id, c.id])

        var criterion = try project().criteria[0]
        criterion.weight = 5
        let changed = criterion
        var second = try project().criteria[1]
        second.weight = 1
        let changedSecond = second
        XCTAssertTrue(model.edit(id) {
            try $0.saveCriterion(changed)
            try $0.saveCriterion(changedSecond)
            try $0.setQuestion("  Where should I work?  ")
        })
        XCTAssertEqual(try project().question, "Where should I work?")
        XCTAssertEqual(try project().leadingOptions.map(\.id), [a.id])

        XCTAssertFalse(model.edit(id) { try $0.decide(c.id, reason: "Unscored") })
        XCTAssertTrue(model.edit(id) { try $0.decide(a.id, reason: "  Quiet space  ") })
        XCTAssertEqual(try project().finalReason, "Quiet space")

        let restored = PodcastDecisionModel()
        restored.attach(StudyFileStore<AudioProjectState<PodcastDecisionProject>>(fileURL: storeURL))
        XCTAssertEqual(restored.state, model.state)

        XCTAssertTrue(model.edit(id) { try $0.setEliminated(true, optionID: a.id) })
        XCTAssertNil(try project().finalChoiceID)
        XCTAssertEqual(try project().finalReason, "")
        XCTAssertEqual(try project().rankedOptions.last?.id, a.id)
        XCTAssertFalse(model.edit(id) { try $0.select(a.id) })
        model.undo()
        XCTAssertEqual(try project().finalChoiceID, a.id)
    }

    func testPlaybackOrderAndSeeking() throws {
        let id = try create()
        XCTAssertFalse(model.play(id))
        let options = try populate(id)
        XCTAssertTrue(model.edit(id) { try $0.setMode(.ranked) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 40, accuracy: 0.001)
        engine.currentTime = 50
        model.check()
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        engine.currentTime = 20
        model.check()
        XCTAssertEqual(player.currentTime, 60, accuracy: 0.001)
        engine.currentTime = 70
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)

        XCTAssertTrue(model.edit(id) { try $0.setMode(.chronological) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        XCTAssertTrue(model.seek(id, to: 45))
        XCTAssertEqual(try project().currentOptionID, options[1].id)
        XCTAssertFalse(model.seek(id, to: 30))
        for time in [-1.0, 100, Double.nan, Double.infinity] {
            XCTAssertFalse(model.seek(id, to: time))
        }

        XCTAssertTrue(model.edit(id) { try $0.setMode(.fullEpisode) })
        XCTAssertTrue(model.play(id))
        XCTAssertTrue(model.seek(id, to: 30))
        engine.currentTime = 100
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)
    }

    func testValidationTiesAndCriterionRemoval() throws {
        let id = try create()
        let options = try populate(id)
        let before = try project()
        let criterion = before.criteria[0]

        XCTAssertFalse(model.edit(id) {
            try $0.saveCriterion(PodcastDecisionCriterion(name: " usefulness ", weight: 2))
        })
        XCTAssertFalse(model.edit(id) {
            try $0.saveCriterion(PodcastDecisionCriterion(name: "Cost", weight: 0))
        })
        XCTAssertFalse(model.edit(id) {
            try $0.saveCriterion(PodcastDecisionCriterion(name: "Cost", weight: 6))
        })
        XCTAssertFalse(model.edit(id) {
            try $0.saveOption(PodcastDecisionOption(title: "", start: 0, end: 5))
        })
        XCTAssertFalse(model.edit(id) {
            try $0.saveOption(PodcastDecisionOption(title: "Outside", start: 95, end: 101))
        })
        XCTAssertFalse(model.edit(id) {
            try $0.setScore(6, optionID: options[0].id, criterionID: criterion.id)
        })
        XCTAssertFalse(model.edit(id) {
            try $0.setScore(2, optionID: UUID(), criterionID: criterion.id)
        })
        XCTAssertFalse(model.edit(id) {
            try $0.setQuestion(String(repeating: "a", count: 501))
        })
        XCTAssertEqual(try project(), before)

        XCTAssertTrue(model.edit(id) {
            for criterion in before.criteria {
                try $0.setScore(5, optionID: options[0].id, criterionID: criterion.id)
                try $0.setScore(5, optionID: options[1].id, criterionID: criterion.id)
            }
        })
        XCTAssertEqual(try project().leadingOptions.map(\.id), [options[0].id, options[1].id])

        XCTAssertTrue(model.edit(id) {
            try $0.decide(options[0].id, reason: "")
            try $0.saveCriterion(PodcastDecisionCriterion(name: "Cost", weight: 4))
        })
        XCTAssertNil(try project().finalChoiceID)

        let added = try XCTUnwrap(try project().criteria.last)
        XCTAssertTrue(model.edit(id) { try $0.removeCriterion(added.id) })
        XCTAssertNotNil(try project().score(for: try XCTUnwrap(try project().options.first { $0.id == options[0].id })))

        let remaining = try project().criteria
        XCTAssertTrue(model.edit(id) { try $0.removeCriterion(remaining[0].id) })
        XCTAssertFalse(model.edit(id) { try $0.removeCriterion(remaining[1].id) })
        XCTAssertTrue(try project().options.allSatisfy { $0.scores[remaining[0].id.uuidString] == nil })
    }

    func testTransferReplacementAndMissingAudio() throws {
        let id = try create()
        let options = try populate(id)
        XCTAssertTrue(model.edit(id) { try $0.decide(options[1].id, reason: "Affordable") })
        let before = try project()
        let data = try before.documentData()

        XCTAssertTrue(model.edit(id) { try $0.importDocument(data) })
        let imported = try project()
        XCTAssertEqual(imported.options.map(\.title), before.options.map(\.title))
        XCTAssertEqual(imported.finalChoice?.title, "Work from home")
        XCTAssertTrue(Set(imported.options.map(\.id)).isDisjoint(with: Set(before.options.map(\.id))))
        XCTAssertEqual(imported.leadingOptions.map(\.title), ["Work from home"])

        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data()) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("broken".utf8)) })
        var document = try JSONDecoder().decode(PodcastDecisionDocument.self, from: data)
        document.version = 2
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported) })

        document.version = 1
        document.options[0].scores[UUID().uuidString] = 3
        let invalid = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(invalid) })
        XCTAssertEqual(try project(), imported)

        let csv = String(decoding: imported.csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("Lower cost"))
        XCTAssertTrue(csv.contains("Usefulness (weight 3)"))

        let short = tracks[1]
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: short, removeOutOfRange: false) })
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: short, removeOutOfRange: true) })
        XCTAssertEqual(try project().options.map(\.title), ["Rent a studio"])
        XCTAssertNil(try project().finalChoiceID)

        try FileManager.default.removeItem(at: short.url)
        XCTAssertFalse(model.play(id))
        XCTAssertNotNil(model.errorText)
    }
}
