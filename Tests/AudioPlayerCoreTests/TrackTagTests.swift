import XCTest
@testable import AudioPlayerCore

@MainActor
final class TrackTagTests: XCTestCase {
    private let first = UUID()
    private let second = UUID()
    private let third = UUID()

    func testNormalizedNameTrimsCollapsesWhitespaceAndRejectsEmptyOrTooLongNames() {
        XCTAssertEqual(TrackTagLog.normalizedName("  Commute   mix \n"), "Commute mix")
        XCTAssertNil(TrackTagLog.normalizedName("   \n "))
        XCTAssertNil(TrackTagLog.normalizedName(String(repeating: "a", count: TrackTagLog.maximumNameLength + 1)))
        XCTAssertEqual(TrackTagLog.normalizedName(String(repeating: "a", count: TrackTagLog.maximumNameLength))?.count, TrackTagLog.maximumNameLength)
        XCTAssertEqual(TrackTagLog.key(" COMMUTE "), "commute")
    }

    func testNormalizeDropsInvalidAndDuplicateTagsAndUsesOneSpellingPerTag() {
        let tags = [
            TrackTagAssignment(trackID: first, name: "Commute"),
            TrackTagAssignment(trackID: first, name: " commute "),
            TrackTagAssignment(trackID: second, name: "COMMUTE"),
            TrackTagAssignment(trackID: second, name: "  "),
            TrackTagAssignment(trackID: third, name: "Interview")
        ]
        XCTAssertEqual(TrackTagLog.normalized(tags), [
            TrackTagAssignment(trackID: first, name: "Commute"),
            TrackTagAssignment(trackID: second, name: "Commute"),
            TrackTagAssignment(trackID: third, name: "Interview")
        ])
    }

    func testNormalizeKeepsAtMostTwelveTagsPerTrack() {
        let tags = (1...15).map { TrackTagAssignment(trackID: first, name: "Tag \($0)") }
        XCTAssertEqual(TrackTagLog.normalized(tags).count, TrackTagLog.maximumTagsPerTrack)
    }

    func testAddingRemovingAndTogglingTagsOnOneTrack() {
        var tags = TrackTagLog.adding("Commute", to: first, in: [])
        tags = TrackTagLog.adding("commute", to: first, in: tags)
        tags = TrackTagLog.adding("Interview", to: first, in: tags)
        tags = TrackTagLog.adding("Commute", to: second, in: tags)
        XCTAssertEqual(TrackTagLog.tags(for: first, in: tags), ["Commute", "Interview"])
        XCTAssertTrue(TrackTagLog.contains("COMMUTE", trackID: second, in: tags))
        tags = TrackTagLog.removing("interview", from: first, in: tags)
        XCTAssertEqual(TrackTagLog.tags(for: first, in: tags), ["Commute"])
        tags = TrackTagLog.removingAll(from: first, in: tags)
        XCTAssertTrue(TrackTagLog.tags(for: first, in: tags).isEmpty)
        XCTAssertEqual(TrackTagLog.tags(for: second, in: tags), ["Commute"])
    }

    func testAddingAnInvalidNameOrBeyondTheLimitLeavesTagsUnchanged() {
        let full = (1...TrackTagLog.maximumTagsPerTrack).map { TrackTagAssignment(trackID: first, name: "Tag \($0)") }
        XCTAssertEqual(TrackTagLog.adding("Extra", to: first, in: full), full)
        XCTAssertEqual(TrackTagLog.adding("   ", to: second, in: full), full)
    }

    func testRenamingATagUpdatesEveryTrackAndMergesIntoAnExistingTag() {
        let tags = [
            TrackTagAssignment(trackID: first, name: "Commute"),
            TrackTagAssignment(trackID: second, name: "Commute"),
            TrackTagAssignment(trackID: second, name: "Travel"),
            TrackTagAssignment(trackID: third, name: "Interview")
        ]
        let renamed = TrackTagLog.renaming("commute", to: "Morning", in: tags)
        XCTAssertEqual(TrackTagLog.tags(for: first, in: renamed), ["Morning"])
        XCTAssertEqual(TrackTagLog.tags(for: third, in: renamed), ["Interview"])
        let merged = TrackTagLog.renaming("Commute", to: "travel", in: tags)
        XCTAssertEqual(TrackTagLog.tags(for: second, in: merged), ["Travel"])
        XCTAssertEqual(TrackTagLog.summaries(merged).map(\.name), ["Interview", "Travel"])
        let recased = TrackTagLog.renaming("Commute", to: "COMMUTE", in: tags)
        XCTAssertEqual(TrackTagLog.tags(for: first, in: recased), ["COMMUTE"])
        XCTAssertEqual(TrackTagLog.renaming("Commute", to: " ", in: tags), tags)
    }

    func testDeletingKeepingAndFindingTaggedTracks() {
        let tags = [
            TrackTagAssignment(trackID: first, name: "Commute"),
            TrackTagAssignment(trackID: second, name: "Commute"),
            TrackTagAssignment(trackID: second, name: "Interview")
        ]
        XCTAssertEqual(TrackTagLog.trackIDs(tagged: "COMMUTE", in: tags), [first, second])
        XCTAssertEqual(TrackTagLog.deleting("commute", in: tags), [TrackTagAssignment(trackID: second, name: "Interview")])
        XCTAssertEqual(TrackTagLog.keeping(trackIDs: [first], in: tags), [TrackTagAssignment(trackID: first, name: "Commute")])
        XCTAssertEqual(TrackTagLog.displayName(for: "interview", in: tags), "Interview")
        XCTAssertNil(TrackTagLog.displayName(for: "missing", in: tags))
    }

    func testSummariesCountPresentTracksAndSortByName() {
        let tags = [
            TrackTagAssignment(trackID: first, name: "travel"),
            TrackTagAssignment(trackID: second, name: "Commute"),
            TrackTagAssignment(trackID: third, name: "Commute"),
            TrackTagAssignment(trackID: first, name: "Archive")
        ]
        let all = TrackTagLog.summaries(tags)
        XCTAssertEqual(all.map(\.name), ["Archive", "Commute", "travel"])
        XCTAssertEqual(all.map(\.trackCount), [1, 2, 1])
        XCTAssertEqual(all[1].sidebarTitle, "Commute (2)")
        XCTAssertEqual(TrackTagLog.summaries(tags, present: [first, second]).map(\.trackCount), [1, 1, 1])
    }

    func testSearchMatchesTagNamesIgnoringCase() {
        let tags = [TrackTagAssignment(trackID: first, name: "Morning Commute")]
        XCTAssertTrue(TrackTagLog.matchesSearch("commute", trackID: first, in: tags))
        XCTAssertTrue(TrackTagLog.matchesSearch("  MORNING ", trackID: first, in: tags))
        XCTAssertFalse(TrackTagLog.matchesSearch("evening", trackID: first, in: tags))
        XCTAssertFalse(TrackTagLog.matchesSearch("commute", trackID: second, in: tags))
        XCTAssertFalse(TrackTagLog.matchesSearch("   ", trackID: first, in: tags))
    }

    func testBadgeAndHelpTextShowTagsAndHiddenCount() {
        XCTAssertNil(TrackTagLog.badgeText(for: []))
        XCTAssertEqual(TrackTagLog.badgeText(for: ["Commute"]), "#Commute")
        XCTAssertEqual(TrackTagLog.badgeText(for: ["Commute", "Interview", "Travel", "Archive"]), "#Commute #Interview +2")
        XCTAssertEqual(TrackTagLog.helpText(for: ["Commute", "Interview"]), "Tags: Commute, Interview")
        XCTAssertNil(TrackTagLog.helpText(for: []))
    }

    private func makeDirectory(_ name: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func testFileStoreKeepsTagsAcrossSavingOtherLibraryData() throws {
        let directory = try makeDirectory("track-tags")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/a.mp3"), title: "A")
        let store = FileLibraryStore(fileURL: url)
        store.saveLibrary([track])
        store.saveTrackTags([TrackTagAssignment(trackID: track.id, name: "Commute"), TrackTagAssignment(trackID: track.id, name: " ")])
        store.saveFavoriteTrackIDs([track.id])
        store.saveTrackRatings([TrackRating(trackID: track.id, stars: 3)])
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadTrackTags(), [TrackTagAssignment(trackID: track.id, name: "Commute")])
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadTrackRatings(), [TrackRating(trackID: track.id, stars: 3)])
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadLibrary(), [track])
    }

    func testOlderLibraryFileWithoutTagsLoadsNoTags() throws {
        let directory = try makeDirectory("track-tags-legacy")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        try Data("{\"version\":1,\"tracks\":[]}".utf8).write(to: url)
        XCTAssertTrue(FileLibraryStore(fileURL: url).loadTrackTags().isEmpty)
    }

    func testUnreadableTagEntriesAreSkippedWithoutLosingTheOtherTags() throws {
        let directory = try makeDirectory("track-tags-partial")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/a.mp3"), title: "A")
        let json = """
        {"version":1,"tracks":[],"trackTags":[{"trackID":"\(track.id.uuidString)","name":"Commute"},{"trackID":7,"name":"Broken"},"junk",[1,2],{"trackID":"\(track.id.uuidString)","name":"Interview"}]}
        """
        try Data(json.utf8).write(to: url)
        let store = FileLibraryStore(fileURL: url)
        XCTAssertEqual(store.loadTrackTags().map(\.name), ["Commute", "Interview"])
    }

    func testTagsStoredWithTheWrongTypeLoadAsNoTags() throws {
        let directory = try makeDirectory("track-tags-wrong-type")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        try Data("{\"version\":1,\"tracks\":[],\"trackTags\":\"broken\"}".utf8).write(to: url)
        XCTAssertTrue(FileLibraryStore(fileURL: url).loadTrackTags().isEmpty)
        XCTAssertFalse(FileLibraryStore(fileURL: url).recoveredFromCorruption)
    }

    func testCorruptedLibraryFileIsBackedUpAndLoadsNoTags() throws {
        let directory = try makeDirectory("track-tags-corrupt")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        try Data("{not json".utf8).write(to: url)
        let store = FileLibraryStore(fileURL: url)
        XCTAssertTrue(store.loadLibrary().isEmpty)
        XCTAssertTrue(store.recoveredFromCorruption)
        XCTAssertTrue(store.loadTrackTags().isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: CorruptStoreBackup.backupURL(for: url).path))
    }

    func testInMemoryStoreNormalizesSavedTags() {
        let store = InMemoryLibraryStore(trackTags: [
            TrackTagAssignment(trackID: first, name: "Commute"),
            TrackTagAssignment(trackID: first, name: "commute")
        ])
        XCTAssertEqual(store.loadTrackTags().count, 1)
        store.saveTrackTags([TrackTagAssignment(trackID: second, name: "  Travel ")])
        XCTAssertEqual(store.loadTrackTags(), [TrackTagAssignment(trackID: second, name: "Travel")])
    }
}
