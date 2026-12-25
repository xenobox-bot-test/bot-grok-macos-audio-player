import XCTest
@testable import AudioPlayerCore

@MainActor
final class TimeBudgetQueueTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    func testBestFitPacksCloserToBudgetThanLongestFirst() {
        let a = UUID()
        let b = UUID()
        let c = UUID()
        let candidates = [
            TimeBudgetCandidate(trackID: a, rawDuration: 22 * 60),
            TimeBudgetCandidate(trackID: b, rawDuration: 15 * 60),
            TimeBudgetCandidate(trackID: c, rawDuration: 15 * 60)
        ]

        let best = TimeBudgetPlanner.buildPlan(
            candidates: candidates,
            budgetMinutes: 30,
            overflowMinutes: 0,
            strategy: .bestFit,
            useEffectivePlaybackSpeed: false
        )
        XCTAssertEqual(best.items.map(\.trackID), [b, c])
        XCTAssertEqual(best.totalEffectiveDuration, 30 * 60, accuracy: 0.1)
        XCTAssertEqual(best.remainingBudgetSeconds, 0, accuracy: 0.1)
        XCTAssertEqual(best.utilizationFraction, 1.0, accuracy: 0.001)

        let longest = TimeBudgetPlanner.buildPlan(
            candidates: candidates,
            budgetMinutes: 30,
            overflowMinutes: 0,
            strategy: .longestFirst,
            useEffectivePlaybackSpeed: false
        )
        XCTAssertEqual(longest.items.map(\.trackID), [a])
        XCTAssertEqual(longest.totalEffectiveDuration, 22 * 60, accuracy: 0.1)
    }

    func testEffectivePlaybackSpeedAllowsLongerEpisodeToFit() {
        let ep = UUID()
        let candidates = [
            TimeBudgetCandidate(trackID: ep, rawDuration: 45 * 60, playbackRate: 1.5)
        ]

        let atSpeed = TimeBudgetPlanner.buildPlan(
            candidates: candidates,
            budgetMinutes: 30,
            strategy: .bestFit,
            useEffectivePlaybackSpeed: true
        )
        XCTAssertEqual(atSpeed.items.map(\.trackID), [ep])
        XCTAssertEqual(atSpeed.totalEffectiveDuration, 30 * 60, accuracy: 0.1)
        XCTAssertEqual(atSpeed.totalRawDuration, 45 * 60, accuracy: 0.1)
        XCTAssertEqual(atSpeed.skippedTooLongCount, 0)

        let rawOnly = TimeBudgetPlanner.buildPlan(
            candidates: candidates,
            budgetMinutes: 30,
            strategy: .bestFit,
            useEffectivePlaybackSpeed: false
        )
        XCTAssertTrue(rawOnly.items.isEmpty)
        XCTAssertEqual(rawOnly.skippedTooLongCount, 1)
    }

    func testShortestFirstLibraryOrderOverflowAndMaxTracks() {
        let t1 = UUID()
        let t2 = UUID()
        let t3 = UUID()
        let candidates = [
            TimeBudgetCandidate(trackID: t1, rawDuration: 18 * 60),
            TimeBudgetCandidate(trackID: t2, rawDuration: 7 * 60),
            TimeBudgetCandidate(trackID: t3, rawDuration: 10 * 60)
        ]

        let shortest = TimeBudgetPlanner.buildPlan(
            candidates: candidates,
            budgetMinutes: 30,
            strategy: .shortestFirst,
            useEffectivePlaybackSpeed: false,
            maxTracks: 2
        )
        XCTAssertEqual(shortest.items.map(\.trackID), [t2, t3])

        let inOrderWithOverflow = TimeBudgetPlanner.buildPlan(
            candidates: candidates,
            budgetMinutes: 30,
            overflowMinutes: 5,
            strategy: .libraryOrder,
            useEffectivePlaybackSpeed: false
        )
        XCTAssertEqual(inOrderWithOverflow.items.map(\.trackID), [t1, t2, t3])
        XCTAssertEqual(inOrderWithOverflow.totalEffectiveDuration, 35 * 60, accuracy: 0.1)
    }

    func testPresetValidationCRUDAndDuplicates() throws {
        if case .failure(let err) = TimeBudgetPresetLog.create(
            in: [],
            name: "   ",
            budgetMinutes: 30,
            overflowMinutes: 0,
            source: .unplayedAndInProgress,
            strategy: .bestFit,
            useEffectivePlaybackSpeed: true,
            maxTracks: nil,
            now: now
        ) {
            XCTAssertEqual(err, .emptyName)
        } else {
            XCTFail("Expected emptyName")
        }

        if case .failure(let err) = TimeBudgetPresetLog.create(
            in: [],
            name: "Too Short",
            budgetMinutes: 2,
            overflowMinutes: 0,
            source: .allLibrary,
            strategy: .bestFit,
            useEffectivePlaybackSpeed: true,
            maxTracks: nil,
            now: now
        ) {
            XCTAssertEqual(err, .invalidBudgetMinutes)
        } else {
            XCTFail("Expected invalidBudgetMinutes")
        }

        if case .failure(let err) = TimeBudgetPresetLog.create(
            in: [],
            name: "Too Much Flex",
            budgetMinutes: 30,
            overflowMinutes: 20,
            source: .allLibrary,
            strategy: .bestFit,
            useEffectivePlaybackSpeed: true,
            maxTracks: nil,
            now: now
        ) {
            XCTAssertEqual(err, .invalidOverflowMinutes)
        } else {
            XCTFail("Expected invalidOverflowMinutes")
        }

        let created = try TimeBudgetPresetLog.create(
            in: [],
            name: "Lunch Break",
            budgetMinutes: 25,
            overflowMinutes: 3,
            source: .unplayedOnly,
            strategy: .shortestFirst,
            useEffectivePlaybackSpeed: true,
            maxTracks: 3,
            now: now
        ).get()
        XCTAssertTrue(created.preset.summaryText.contains("25m"))
        XCTAssertTrue(created.preset.summaryText.contains("+3m flex"))
        XCTAssertTrue(created.preset.summaryText.contains("Max 3"))

        if case .failure(let err) = TimeBudgetPresetLog.create(
            in: created.presets,
            name: "lunch break",
            budgetMinutes: 20,
            overflowMinutes: 0,
            source: .allLibrary,
            strategy: .bestFit,
            useEffectivePlaybackSpeed: true,
            maxTracks: nil,
            now: now
        ) {
            XCTAssertEqual(err, .duplicateName)
        } else {
            XCTFail("Expected duplicateName")
        }

        let updated = try TimeBudgetPresetLog.update(
            in: created.presets,
            id: created.preset.id,
            name: "Long Lunch",
            budgetMinutes: 40,
            overflowMinutes: 5,
            source: .listenLater,
            strategy: .libraryOrder,
            useEffectivePlaybackSpeed: false,
            maxTracks: nil,
            now: now.addingTimeInterval(60)
        ).get()
        XCTAssertEqual(updated.preset.name, "Long Lunch")
        XCTAssertEqual(updated.preset.budgetMinutes, 40)

        let removed = try TimeBudgetPresetLog.remove(from: updated.presets, id: created.preset.id).get()
        XCTAssertTrue(removed.isEmpty)
    }

    func testSnapshotBackwardCompatibilityAndFileLibraryStoreRoundTrip() throws {
        let legacyJSON = """
        {"version":1,"tracks":[]}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(LibrarySnapshot.self, from: legacyJSON)
        XCTAssertTrue(decoded.timeBudgetPresets.isEmpty)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: fileURL)
        let preset = TimeBudgetPreset(
            name: "Run 35m",
            budgetMinutes: 35,
            overflowMinutes: 2,
            source: .unplayedAndInProgress,
            strategy: .bestFit,
            useEffectivePlaybackSpeed: true,
            maxTracks: 4,
            createdAt: now,
            updatedAt: now
        )
        store.saveTimeBudgetPresets([preset])
        let reloaded = store.loadTimeBudgetPresets()
        XCTAssertEqual(reloaded.count, 1)
        XCTAssertEqual(reloaded.first?.name, "Run 35m")
        XCTAssertEqual(reloaded.first?.budgetMinutes, 35)
        XCTAssertEqual(reloaded.first?.maxTracks, 4)
    }

    func testSnapshotKeepsValidTimeBudgetPresetsNextToAMalformedEntry() throws {
        let good = TimeBudgetPreset(name: "Train", budgetMinutes: 25)
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(good))
        let json: [String: Any] = [
            "version": 1,
            "tracks": [],
            "timeBudgetPresets": [["budgetMinutes": "soon"], encoded]
        ]
        let data = try JSONSerialization.data(withJSONObject: json)
        let decoded = try JSONDecoder().decode(LibrarySnapshot.self, from: data)
        XCTAssertEqual(decoded.timeBudgetPresets.map(\.name), ["Train"])
    }
}
