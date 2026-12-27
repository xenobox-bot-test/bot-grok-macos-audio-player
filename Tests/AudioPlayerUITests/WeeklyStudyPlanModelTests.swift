import Foundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class WeeklyStudyPlanModelTests: XCTestCase {
    private var directory: URL!
    private var science: AudioTrack!
    private var history: AudioTrack!
    private var model: PlayerViewModel!
    private var date = Date(timeIntervalSince1970: 1_798_113_600)

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("weekly-study-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        science = AudioTrack(url: directory.appendingPathComponent("Science.mp3"), title: "Science Episode", album: "Science", duration: 3_600, kind: .podcast)
        history = AudioTrack(url: directory.appendingPathComponent("History.mp3"), title: "History Episode", album: "History", duration: 3_600, kind: .podcast)
        model = PlayerViewModel(
            library: [science, history],
            controller: PlaybackController(playlist: Playlist(tracks: [science, history], currentTrackID: science.id), engine: StubAudioEngine())
        )
        date = Date(timeIntervalSince1970: 1_798_113_600)
        model.currentDate = { [unowned self] in self.date }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        model.statisticsCalendar = calendar
        model.weeklyStudyPlan.attach(store())
        model.weeklyStudyPlan.open(player: model)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<WeeklyStudyState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("plan.json"))
    }

    private func goal() -> WeeklyStudyGoal {
        WeeklyStudyGoal(
            showKey: WeeklyStudyState.showKey(for: science),
            showName: "Science",
            weekdays: [1, 2, 3, 4, 5, 6, 7],
            createdAt: date
        )
    }

    func testGoalsManualLoggingEditingAndPersistence() throws {
        let plan = model.weeklyStudyPlan
        let goal = goal()
        XCTAssertEqual(plan.shows.map(\.name), ["History", "Science"])
        XCTAssertTrue(plan.saveGoal(goal))
        XCTAssertTrue(plan.log(activity: .listening, minutesText: "20", date: date, trackID: science.id, completed: true, note: "First episode"))
        let id = try XCTUnwrap(plan.saved.entries.first?.id)
        XCTAssertTrue(plan.log(entryID: id, activity: .listening, minutesText: "25,5", date: date, trackID: science.id, completed: true, note: "Corrected"))
        XCTAssertFalse(plan.log(activity: .study, minutesText: "abc", date: date, trackID: nil, completed: false, note: ""))
        XCTAssertFalse(plan.log(activity: .listening, minutesText: "10", date: date, trackID: history.id, completed: false, note: ""))

        let restored = WeeklyStudyPlanModel()
        restored.attach(store())
        restored.open(player: model)
        XCTAssertEqual(restored.saved, plan.saved)
        XCTAssertEqual(restored.progress?.week.listeningSeconds, 25.5 * 60)
        XCTAssertEqual(restored.progress?.week.completedEpisodes, 1)

        let report = directory.appendingPathComponent("plan.md")
        XCTAssertTrue(restored.export(to: report))
        XCTAssertTrue(try String(contentsOf: report, encoding: .utf8).contains("Weekly Study Plan: Science"))
        XCTAssertFalse(restored.export(to: science.url))
        XCTAssertTrue(restored.deleteEntry(id))
        XCTAssertTrue(restored.saved.entries.isEmpty)
    }

    func testPlaybackIsBufferedAndFlushedWithStatistics() throws {
        let plan = model.weeklyStudyPlan
        XCTAssertTrue(plan.saveGoal(goal()))
        plan.recordPlayback(track: science, seconds: 5, date: date, calendar: model.statisticsCalendar)
        XCTAssertTrue(plan.hasUnsavedPlayback)
        XCTAssertEqual(try store().load()?.entries.count, 0)
        model.flushListeningStatistics()
        XCTAssertFalse(plan.hasUnsavedPlayback)
        XCTAssertEqual(try store().load()?.entries.first?.seconds, 5)

        plan.recordPlayback(track: science, seconds: 15, date: date, calendar: model.statisticsCalendar)
        plan.recordPlayback(track: science, seconds: 0, completed: 1, date: date, calendar: model.statisticsCalendar)
        XCTAssertEqual(try store().load()?.entries.first?.seconds, 20)
        XCTAssertEqual(try store().load()?.entries.first?.completedEpisodes, 1)

        XCTAssertTrue(plan.play(science.id))
        XCTAssertTrue(model.isPlaying)
        XCTAssertFalse(plan.play(history.id))
        _ = model.controller.pause()
        model.refresh()
    }

    func testStudyTimerPauseSaveAndGoalPause() throws {
        let plan = model.weeklyStudyPlan
        let goal = goal()
        XCTAssertTrue(plan.saveGoal(goal))
        XCTAssertTrue(plan.startTimer(trackID: science.id))
        XCTAssertFalse(plan.startTimer())
        date = date.addingTimeInterval(120)
        plan.toggleTimerPause()
        date = date.addingTimeInterval(300)
        plan.toggleTimerPause()
        date = date.addingTimeInterval(60)
        XCTAssertTrue(plan.setPaused(goal.id, paused: true))
        XCTAssertNil(plan.timer)
        XCTAssertEqual(plan.progress?.week.studySeconds, 180)
        XCTAssertFalse(plan.startTimer())
        XCTAssertFalse(plan.log(activity: .study, minutesText: "5", date: date, trackID: nil, completed: false, note: ""))

        XCTAssertTrue(plan.setPaused(goal.id, paused: false))
        XCTAssertTrue(plan.startTimer())
        plan.discardTimer()
        XCTAssertEqual(plan.saved.entries.count, 1)
        XCTAssertTrue(plan.deleteGoal(goal.id))
        XCTAssertNil(plan.selectedGoal)
    }

    func testWriteFailureRetainsPlaybackForRetry() throws {
        let folder = directory.appendingPathComponent("folder", isDirectory: true)
        let storage = StudyFileStore<WeeklyStudyState>(fileURL: folder.appendingPathComponent("plan.json"))
        let plan = model.weeklyStudyPlan
        plan.attach(storage)
        XCTAssertTrue(plan.saveGoal(goal()))

        try FileManager.default.removeItem(at: folder)
        try Data("blocker".utf8).write(to: folder)
        plan.recordPlayback(track: science, seconds: 20, date: date, calendar: model.statisticsCalendar)
        XCTAssertTrue(plan.hasUnsavedPlayback)
        XCTAssertNotNil(plan.errorText)
        XCTAssertFalse(plan.log(activity: .study, minutesText: "5", date: date, trackID: nil, completed: false, note: ""))
        XCTAssertEqual(plan.saved.entries.count, 1)

        try FileManager.default.removeItem(at: folder)
        XCTAssertTrue(plan.flush())
        XCTAssertEqual(try storage.load()?.entries.first?.seconds, 20)
    }

    func testCorruptPlanRecovery() throws {
        let storage = store()
        try Data("broken".utf8).write(to: storage.fileURL)
        let plan = model.weeklyStudyPlan
        plan.attach(storage)
        XCTAssertTrue(plan.loadFailed)
        XCTAssertFalse(plan.saveGoal(goal()))
        XCTAssertEqual(try String(contentsOf: storage.fileURL, encoding: .utf8), "broken")
        XCTAssertTrue(plan.recover())
        XCTAssertEqual(try String(contentsOf: storage.backupURL, encoding: .utf8), "broken")
        XCTAssertTrue(plan.saveGoal(goal()))
    }
}
