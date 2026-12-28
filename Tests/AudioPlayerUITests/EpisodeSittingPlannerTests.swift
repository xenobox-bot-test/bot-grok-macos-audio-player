import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class EpisodeSittingPlannerTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: EpisodeSittingPlannerModel!

    private var storeURL: URL { directory.appendingPathComponent("episode-sitting-planner.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("episode-sitting-planner-\(UUID().uuidString)", isDirectory: true)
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
        model = EpisodeSittingPlannerModel()
        model.attach(StudyFileStore<AudioProjectState<EpisodeSittingProject>>(fileURL: storeURL))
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
        try XCTUnwrap(model.add(try EpisodeSittingProject(name: "Sittings", track: tracks[0])))
    }

    private func project() throws -> EpisodeSittingProject {
        try XCTUnwrap(model.state.selected)
    }

    func testPlanningAtNaturalAndRequiredBreaks() throws {
        let id = try create()
        XCTAssertFalse(model.play(id))
        let first = SittingBreakPoint(title: "First topic", time: 35)
        let required = SittingBreakPoint(title: "Intermission", time: 60, required: true)
        let last = SittingBreakPoint(title: "Ending", time: 90)
        XCTAssertTrue(model.edit(id) {
            try $0.save(first)
            try $0.save(required)
            try $0.save(last)
            try $0.configure(maximumListeningTime: 40, estimatedSpeed: 1, recapDuration: 5)
        })
        XCTAssertEqual(try project().sittings.map(\.start), [0, 35, 60])
        XCTAssertEqual(try project().sittings.map(\.end), [35, 60, 100])
        XCTAssertEqual(try project().title(for: project().sittings[0]), "Until First topic")

        XCTAssertTrue(model.play(id))
        engine.currentTime = 35
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().completedCount, 1)
        XCTAssertEqual(try project().currentIndex, 1)

        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 35, accuracy: 0.001)
        engine.currentTime = 45
        model.stop()
        let second = try project().sittings[1]
        XCTAssertEqual(second.position, 45, accuracy: 0.001)
        XCTAssertTrue(model.edit(id) { try $0.selectSitting(second.id) })
        XCTAssertEqual(try project().position, 40, accuracy: 0.001)

        XCTAssertTrue(model.edit(id) { try $0.removeBreakPoint(last.id) })
        XCTAssertTrue(try project().sittings[0].completed)
        XCTAssertTrue(model.edit(id) {
            try $0.configure(maximumListeningTime: 40, estimatedSpeed: 2, recapDuration: 5)
        })
        XCTAssertEqual(try project().sittings.map(\.end), [60, 100])
        XCTAssertEqual(try project().remainingListeningTime, 50, accuracy: 0.001)
    }

    func testSplitMergeProgressAndSchedule() throws {
        let id = try create()
        XCTAssertTrue(model.edit(id) {
            try $0.configure(maximumListeningTime: 50, estimatedSpeed: 1, recapDuration: 0)
        })
        let initial = try project().sittings
        XCTAssertEqual(initial.map(\.end), [50, 100])
        XCTAssertFalse(model.edit(id) { try $0.mergeWithNext(initial[0].id) })
        XCTAssertTrue(model.edit(id) {
            try $0.setNote(initial[0].id, note: "  Morning listen  ")
            try $0.splitSitting(initial[0].id, at: 20)
        })
        let split = try project().sittings
        XCTAssertEqual(split.map(\.end), [20, 50, 100])
        XCTAssertEqual(split[0].note, "Morning listen")
        XCTAssertTrue(model.edit(id) {
            try $0.setCompleted(split[0].id, completed: true)
            try $0.mergeWithNext(split[0].id)
        })
        XCTAssertEqual(try project().sittings.count, 2)
        XCTAssertEqual(try project().sittings[0].position, 20)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        let friday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 12)))
        XCTAssertTrue(model.edit(id) { try $0.schedule(from: friday, every: 1, skipWeekends: true) })
        let plan = try project()
        let dates = plan.scheduledDates(calendar: calendar)
        let firstDate = try XCTUnwrap(dates[plan.sittings[0].id])
        let secondDate = try XCTUnwrap(dates[plan.sittings[1].id])
        XCTAssertEqual(calendar.component(.day, from: firstDate), 1)
        XCTAssertEqual(calendar.component(.day, from: secondDate), 4)

        XCTAssertTrue(model.edit(id) {
            for sitting in plan.sittings {
                try $0.setCompleted(sitting.id, completed: true)
            }
        })
        XCTAssertFalse(model.play(id))
        XCTAssertTrue(try project().scheduledDates().isEmpty)
        XCTAssertTrue(model.edit(id) { try $0.resetProgress() })
        XCTAssertEqual(try project().completedCount, 0)
        XCTAssertEqual(try project().position, 0)
        XCTAssertTrue(model.seek(id, to: 75))
        XCTAssertEqual(try project().currentIndex, 1)
    }

    func testChaptersInvalidInputAndReplacement() throws {
        let id = try create()
        let chapters = [
            Chapter(trackID: tracks[0].id, title: "Start", startTime: 0),
            Chapter(trackID: tracks[0].id, title: "Middle", startTime: 20),
            Chapter(trackID: tracks[0].id, title: "Late", startTime: 70),
            Chapter(trackID: tracks[1].id, title: "Other episode", startTime: 10)
        ]
        XCTAssertTrue(model.edit(id) {
            try $0.addChapters(chapters)
            try $0.generatePlan()
        })
        XCTAssertEqual(try project().orderedBreakPoints.map(\.time), [20, 70])
        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.addChapters(chapters) })
        for point in [
            SittingBreakPoint(title: " ", time: 10),
            SittingBreakPoint(title: "Beginning", time: 0),
            SittingBreakPoint(title: "End", time: 100),
            SittingBreakPoint(title: "Duplicate", time: 20),
            SittingBreakPoint(title: "Invalid", time: .nan)
        ] {
            XCTAssertFalse(model.edit(id) { try $0.save(point) })
            XCTAssertEqual(model.state, before)
        }
        XCTAssertFalse(model.edit(id) {
            try $0.configure(maximumListeningTime: 5, estimatedSpeed: 1, recapDuration: 0)
        })
        XCTAssertFalse(model.edit(id) {
            try $0.configure(maximumListeningTime: 60, estimatedSpeed: 4, recapDuration: 0)
        })
        let sitting = try XCTUnwrap(try project().sittings.first)
        XCTAssertFalse(model.edit(id) { try $0.splitSitting(sitting.id, at: 100) })
        XCTAssertFalse(model.edit(id) { try $0.schedule(from: Date(), every: 0, skipWeekends: false) })
        let shorter = tracks[1]
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: false) })
        XCTAssertEqual(model.state, before)
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: true) })
        XCTAssertEqual(try project().breakPoints.map(\.time), [20])
        XCTAssertEqual(try project().sittings.last?.end, 30)

        XCTAssertThrowsError(try EpisodeSittingProject(name: "", track: tracks[0]))
        XCTAssertThrowsError(try EpisodeSittingProject(name: "Empty", track: tracks[2]))
        XCTAssertThrowsError(try audioProjectTrack(player, nil))
        try FileManager.default.removeItem(at: shorter.url)
        XCTAssertFalse(model.play(id))
    }

    func testTransferPersistenceAndCorruptStorage() throws {
        let id = try create()
        let point = SittingBreakPoint(title: "Part one, finished", time: 40, required: true)
        XCTAssertTrue(model.edit(id) {
            try $0.save(point)
            try $0.generatePlan()
        })
        let data = try project().documentData()
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: false) })
        var extra = try JSONDecoder().decode(EpisodeSittingDocument.self, from: data)
        extra.breakPoints = [SittingBreakPoint(title: "Part two", time: 80)]
        let extraData = try JSONEncoder().encode(extra)
        XCTAssertTrue(model.edit(id) { try $0.importDocument(extraData, replacing: false) })
        XCTAssertEqual(try project().breakPoints.count, 2)
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().breakPoints.count, 1)
        XCTAssertNotEqual(try project().breakPoints[0].id, point.id)
        XCTAssertTrue(String(decoding: try project().csvData(), as: UTF8.self).contains("\"Until Part one, finished\""))
        XCTAssertTrue(String(decoding: try project().reportData(), as: UTF8.self).contains("Sitting 2"))

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("damaged".utf8), replacing: true) })
        var document = try JSONDecoder().decode(EpisodeSittingDocument.self, from: data)
        document.breakPoints[0].time = 200
        let outside = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(outside, replacing: true) })
        document.version = 2
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        XCTAssertEqual(model.state, before)

        let reloaded = EpisodeSittingPlannerModel()
        reloaded.attach(StudyFileStore<AudioProjectState<EpisodeSittingProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.play(id))
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
    }
}
