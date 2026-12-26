import XCTest
@testable import AudioPlayerCore

final class TrackColorLabelTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("track-color-labels-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testSettingAColorReplacesThePreviousColorForTheSameTrack() {
        let track = UUID()
        var assignments = TrackColorLabelLog.setting(.red, for: track, in: [])
        assignments = TrackColorLabelLog.setting(.blue, for: track, in: assignments)
        XCTAssertEqual(assignments.count, 1)
        XCTAssertEqual(TrackColorLabelLog.color(for: track, in: assignments), .blue)
    }

    func testClearingRemovesOnlyTheChosenTrack() {
        let first = UUID()
        let second = UUID()
        var assignments = TrackColorLabelLog.setting(.green, for: first, in: [])
        assignments = TrackColorLabelLog.setting(.gray, for: second, in: assignments)
        assignments = TrackColorLabelLog.clearing(first, in: assignments)
        XCTAssertNil(TrackColorLabelLog.color(for: first, in: assignments))
        XCTAssertEqual(TrackColorLabelLog.color(for: second, in: assignments), .gray)
    }

    func testNormalizationKeepsTheLastColorAndOriginalOrder() {
        let first = UUID()
        let second = UUID()
        let normalized = TrackColorLabelLog.normalized([
            TrackColorLabelAssignment(trackID: first, color: .red),
            TrackColorLabelAssignment(trackID: second, color: .orange),
            TrackColorLabelAssignment(trackID: first, color: .purple)
        ])
        XCTAssertEqual(normalized.map(\.trackID), [first, second])
        XCTAssertEqual(normalized.map(\.color), [.purple, .orange])
    }

    func testCustomNamesAreTrimmedCollapsedAndLimited() {
        XCTAssertEqual(TrackColorLabelLog.normalizedName("  Commute   listen "), "Commute listen")
        XCTAssertNil(TrackColorLabelLog.normalizedName("   "))
        let long = String(repeating: "a", count: 40)
        XCTAssertEqual(TrackColorLabelLog.normalizedName(long)?.count, TrackColorLabelSettings.maximumNameLength)
    }

    func testRenamingToTheDefaultNameOrBlankRestoresTheDefault() {
        var names = TrackColorLabelLog.renaming(.red, to: "Interview", in: [:])
        XCTAssertEqual(TrackColorLabelLog.name(for: .red, in: names), "Interview")
        names = TrackColorLabelLog.renaming(.red, to: "Red", in: names)
        XCTAssertEqual(TrackColorLabelLog.name(for: .red, in: names), "Red")
        names = TrackColorLabelLog.renaming(.blue, to: "Night", in: names)
        names = TrackColorLabelLog.renaming(.blue, to: "  ", in: names)
        XCTAssertTrue(names.isEmpty)
        XCTAssertTrue(TrackColorLabelLog.normalizedNames(["pink": "Nope", "green": "Focus"]).keys.sorted() == ["green"])
    }

    func testFilterIncludesLabeledUnlabeledAndMatchingColors() {
        XCTAssertTrue(TrackColorLabelFilter.anyLabel.includes(nil))
        XCTAssertTrue(TrackColorLabelFilter.unlabeled.includes(nil))
        XCTAssertFalse(TrackColorLabelFilter.unlabeled.includes(.red))
        XCTAssertTrue(TrackColorLabelFilter.color(.red).includes(.red))
        XCTAssertFalse(TrackColorLabelFilter.color(.red).includes(.blue))
        XCTAssertEqual(TrackColorLabelFilter.choices.count, TrackColorLabel.allCases.count + 2)
    }

    func testFilterRoundTripsThroughItsStorageValue() throws {
        for filter in TrackColorLabelFilter.choices {
            let data = try JSONEncoder().encode(filter)
            XCTAssertEqual(try JSONDecoder().decode(TrackColorLabelFilter.self, from: data), filter)
        }
        XCTAssertEqual(TrackColorLabelFilter.stored("purple"), .color(.purple))
        XCTAssertEqual(TrackColorLabelFilter.stored("unknown"), .anyLabel)
        XCTAssertEqual(TrackColorLabelFilter.stored(nil), .anyLabel)
    }

    func testFilteredTracksKeepOnlyTracksMatchingTheColorFilter() {
        let red = AudioTrack(url: URL(fileURLWithPath: "/tmp/red.mp3"), title: "Red")
        let blue = AudioTrack(url: URL(fileURLWithPath: "/tmp/blue.mp3"), title: "Blue")
        let plain = AudioTrack(url: URL(fileURLWithPath: "/tmp/plain.mp3"), title: "Plain")
        let assignments = [
            TrackColorLabelAssignment(trackID: red.id, color: .red),
            TrackColorLabelAssignment(trackID: blue.id, color: .blue)
        ]
        let tracks = [red, blue, plain]
        XCTAssertEqual(TrackColorLabelLog.filtered(tracks, by: .color(.red), assignments: assignments).map(\.id), [red.id])
        XCTAssertEqual(TrackColorLabelLog.filtered(tracks, by: .unlabeled, assignments: assignments).map(\.id), [plain.id])
        XCTAssertEqual(TrackColorLabelLog.filtered(tracks, by: .anyLabel, assignments: assignments).count, 3)
        XCTAssertEqual(TrackColorLabelLog.count(of: .blue, in: assignments, among: [blue.id, plain.id]), 1)
    }

    func testSettingsDecodeMissingAndUnknownFieldsWithDefaults() throws {
        let json = #"{"filter":"nope","customNames":{"green":"  Focus  ","red":"Red"}}"#
        let decoded = try JSONDecoder().decode(TrackColorLabelSettings.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.filter, .anyLabel)
        XCTAssertEqual(decoded.customNames, ["green": "Focus"])
        XCTAssertTrue(decoded.assignments.isEmpty)
    }

    func testFileStoreRoundTripsSettingsAndStartsFromDefaultsWhenMissing() {
        let url = directory.appendingPathComponent("nested/track-color-labels.json")
        let store = FileTrackColorLabelStore(fileURL: url)
        XCTAssertEqual(store.loadTrackColorLabelSettingsWithRecovery().settings, .standard)
        let track = UUID()
        let settings = TrackColorLabelSettings(
            assignments: [TrackColorLabelAssignment(trackID: track, color: .orange)],
            customNames: ["orange": "Commute"],
            filter: .color(.orange)
        )
        store.saveTrackColorLabelSettings(settings)
        let loaded = FileTrackColorLabelStore(fileURL: url).loadTrackColorLabelSettingsWithRecovery()
        XCTAssertEqual(loaded.settings, settings)
        XCTAssertNil(loaded.recoveryWarning)
    }

    func testFileStoreBacksUpCorruptedSettingsAndResets() throws {
        let url = directory.appendingPathComponent("track-color-labels.json")
        try Data("{ not json".utf8).write(to: url)
        let loaded = FileTrackColorLabelStore(fileURL: url).loadTrackColorLabelSettingsWithRecovery()
        XCTAssertEqual(loaded.settings, .standard)
        XCTAssertEqual(loaded.recoveryWarning, "Color label settings were corrupted and backed up to track-color-labels.json.corrupt.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.appendingPathExtension("corrupt").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }
}
