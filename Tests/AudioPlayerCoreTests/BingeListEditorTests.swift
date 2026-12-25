import XCTest
@testable import AudioPlayerCore

@MainActor
final class BingeListEditorTests: XCTestCase {
    private func input(
        _ title: String,
        show: String = "album:daily",
        showName: String = "Daily",
        duration: TimeInterval = 600,
        resume: TimeInterval = 0,
        status: ListeningStatus = .unplayed,
        index: Int
    ) -> BingeEpisodeInput {
        BingeEpisodeInput(
            trackID: UUID(),
            title: title,
            showKey: show,
            showName: showName,
            duration: duration,
            resumePosition: resume,
            status: status,
            libraryIndex: index
        )
    }

    private func dailyInputs() -> [BingeEpisodeInput] {
        [
            input("Episode 1", status: .played, index: 0),
            input("Episode 2", resume: 300, status: .inProgress, index: 1),
            input("Episode 3", index: 2),
            input("Episode 4", index: 3),
            input("Episode 5", index: 4)
        ]
    }

    func testExcludedEpisodesLeaveThePlanAndAreListedSeparately() {
        let inputs = dailyInputs()
        var preferences = BingeBuilderPreferences(scope: .allEpisodes)
        preferences.showEdits = [BingeShowEdit(showKey: "album:daily", excludedTrackIDs: [inputs[2].trackID, inputs[2].trackID])]
        let plan = BingeQueueBuilder.buildPlan(inputs: inputs, preferences: preferences, startFromTrackID: nil)
        XCTAssertEqual(plan.episodes.map(\.title), ["Episode 1", "Episode 2", "Episode 4", "Episode 5"])
        XCTAssertEqual(plan.excludedEpisodes.map(\.title), ["Episode 3"])
        XCTAssertEqual(plan.matchingCountBeforeLimit, 4)
        XCTAssertEqual(preferences.showEdits[0].excludedTrackIDs, [inputs[2].trackID])
    }

    func testExclusionHappensBeforeTheLimitSoLaterEpisodesFillTheGap() {
        let inputs = dailyInputs()
        var preferences = BingeBuilderPreferences(scope: .allEpisodes, episodeLimit: 2)
        preferences.showEdits = [BingeShowEdit(showKey: "album:daily", excludedTrackIDs: [inputs[0].trackID])]
        let plan = BingeQueueBuilder.buildPlan(inputs: inputs, preferences: preferences, startFromTrackID: nil)
        XCTAssertEqual(plan.episodes.map(\.title), ["Episode 2", "Episode 3"])
        XCTAssertEqual(plan.matchingCountBeforeLimit, 4)
    }

    func testExclusionsOfAnotherShowDoNotAffectTheSelectedShow() {
        let inputs = dailyInputs() + [input("Other 1", show: "album:other", showName: "Other", index: 5)]
        var preferences = BingeBuilderPreferences(scope: .allEpisodes, selectedShowKey: "album:daily")
        preferences.showEdits = [BingeShowEdit(showKey: "album:other", excludedTrackIDs: [inputs[1].trackID])]
        let plan = BingeQueueBuilder.buildPlan(inputs: inputs, preferences: preferences, startFromTrackID: nil)
        XCTAssertEqual(plan.episodes.count, 5)
        XCTAssertTrue(plan.excludedEpisodes.isEmpty)
    }

    func testManualOrderReordersKnownEpisodesAndAppendsUnknownOnesInChosenOrder() {
        let inputs = dailyInputs()
        var preferences = BingeBuilderPreferences(scope: .allEpisodes, order: .seriesOrder)
        preferences.showEdits = [BingeShowEdit(showKey: "album:daily", manualOrderTrackIDs: [inputs[4].trackID, inputs[1].trackID])]
        let plan = BingeQueueBuilder.buildPlan(inputs: inputs, preferences: preferences, startFromTrackID: nil)
        XCTAssertEqual(plan.episodes.map(\.title), ["Episode 5", "Episode 2", "Episode 1", "Episode 3", "Episode 4"])
        XCTAssertTrue(plan.usesManualOrder)

        let plain = BingeQueueBuilder.buildPlan(inputs: inputs, preferences: BingeBuilderPreferences(scope: .allEpisodes), startFromTrackID: nil)
        XCTAssertFalse(plain.usesManualOrder)
        XCTAssertEqual(BingeQueueBuilder.applyManualOrder(inputs, manualOrder: []).map(\.title), inputs.map(\.title))
    }

    func testProgressCountsPlayedAndInProgressEpisodesOfTheWholeShow() {
        let inputs = dailyInputs()
        let plan = BingeQueueBuilder.buildPlan(inputs: inputs, preferences: .standard, startFromTrackID: nil)
        XCTAssertEqual(plan.progress.episodeCount, 5)
        XCTAssertEqual(plan.progress.playedCount, 1)
        XCTAssertEqual(plan.progress.inProgressCount, 1)
        XCTAssertEqual(plan.progress.remainingSeconds, 300 + 600 * 3, accuracy: 0.01)
        XCTAssertEqual(plan.progress.percent, 20)
        XCTAssertFalse(plan.progress.isComplete)
        XCTAssertEqual(BingeQueueBuilder.progressText(plan.progress), "1 of 5 episodes played (20%), 1 in progress, 35 min left in the show")

        let done = BingeQueueBuilder.progress(in: [input("Episode 1", status: .played, index: 0)])
        XCTAssertTrue(done.isComplete)
        XCTAssertEqual(BingeQueueBuilder.progressText(done), "1 of 1 episode played (100%), show complete")
        XCTAssertEqual(BingeQueueBuilder.progressText(BingeShowProgress(episodeCount: 0, playedCount: 0, inProgressCount: 0, remainingSeconds: 0)), "No episodes in this show")
    }

    func testExportNamesCustomOrderAndListsExcludedEpisodesWithProgress() {
        let inputs = dailyInputs()
        var preferences = BingeBuilderPreferences(scope: .allEpisodes)
        preferences.showEdits = [BingeShowEdit(showKey: "album:daily", excludedTrackIDs: [inputs[3].trackID], manualOrderTrackIDs: [inputs[2].trackID])]
        let plan = BingeQueueBuilder.buildPlan(inputs: inputs, preferences: preferences, startFromTrackID: nil)
        let text = BingeQueueBuilder.exportText(for: plan, order: .seriesOrder)
        XCTAssertTrue(text.hasPrefix("Binge: Daily (Custom Order)"))
        XCTAssertTrue(text.contains("Excluded: Episode 4"))
        XCTAssertTrue(text.contains("Progress: 1 of 5 episodes played (20%)"))
    }

    func testShowEditsNormalizeMergeAndDropEmptyEntries() {
        let a = UUID()
        let b = UUID()
        let edits = BingeShowEditLog.normalized([
            BingeShowEdit(showKey: "album:daily", excludedTrackIDs: [a]),
            BingeShowEdit(showKey: "", excludedTrackIDs: [b]),
            BingeShowEdit(showKey: "album:empty"),
            BingeShowEdit(showKey: "album:daily", excludedTrackIDs: [a, b], manualOrderTrackIDs: [b])
        ])
        XCTAssertEqual(edits.count, 1)
        XCTAssertEqual(edits[0].excludedTrackIDs, [a, b])
        XCTAssertEqual(edits[0].manualOrderTrackIDs, [b])

        let replaced = BingeShowEditLog.replacing(BingeShowEdit(showKey: "album:daily"), in: edits)
        XCTAssertTrue(replaced.isEmpty)
        XCTAssertEqual(BingeShowEditLog.edit(for: "album:none", in: edits), BingeShowEdit(showKey: "album:none"))
    }

    func testPreferencesDecodeShowEditsAndOlderPreferencesWithoutThem() throws {
        let older = try JSONDecoder().decode(BingeBuilderPreferences.self, from: Data("{\"scope\":\"allEpisodes\"}".utf8))
        XCTAssertTrue(older.showEdits.isEmpty)

        let id = UUID()
        var preferences = BingeBuilderPreferences(scope: .allEpisodes)
        preferences.showEdits = [BingeShowEdit(showKey: "album:daily", excludedTrackIDs: [id])]
        let decoded = try JSONDecoder().decode(BingeBuilderPreferences.self, from: JSONEncoder().encode(preferences))
        XCTAssertEqual(decoded, preferences)

        let broken = try JSONDecoder().decode(BingeBuilderPreferences.self, from: Data("{\"showEdits\":\"nope\"}".utf8))
        XCTAssertTrue(broken.showEdits.isEmpty)
        let brokenEdit = try JSONDecoder().decode(BingeShowEdit.self, from: Data("{\"showKey\":\"album:daily\",\"excludedTrackIDs\":\"nope\"}".utf8))
        XCTAssertTrue(brokenEdit.isEmpty)
    }

    func testShowEditsPersistInMemoryAndFileStores() throws {
        let id = UUID()
        var preferences = BingeBuilderPreferences()
        preferences.showEdits = [BingeShowEdit(showKey: "album:daily", excludedTrackIDs: [id], manualOrderTrackIDs: [id])]

        let memory = InMemoryLibraryStore()
        memory.saveBingeBuilderPreferences(preferences)
        XCTAssertEqual(memory.loadBingeBuilderPreferences(), preferences)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("binge-edits-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let file = FileLibraryStore(fileURL: url)
        file.saveBingeBuilderPreferences(preferences)
        file.saveCatchUpPlannerPreferences(.standard)
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadBingeBuilderPreferences(), preferences)
    }
}
