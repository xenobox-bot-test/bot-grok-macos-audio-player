import XCTest
@testable import AudioPlayerCore

@MainActor
final class SavedLibrarySearchTests: XCTestCase {
    private func criteria(
        search: String = "",
        section: LibrarySection = .allTracks,
        status: ListeningStatusFilter = .all,
        duration: LibraryDurationFilter = .anyLength,
        rating: LibraryRatingFilter = .anyRating,
        notes: Bool = false
    ) -> SavedLibrarySearchCriteria {
        SavedLibrarySearchCriteria(
            searchText: search,
            section: section,
            listeningStatusFilter: status,
            durationFilter: duration,
            ratingFilter: rating,
            showsOnlyTracksWithNotes: notes
        )
    }

    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("saved-search-core-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func testCriteriaNormalizesSearchTextAndDetectsConditions() {
        XCTAssertFalse(criteria().hasAnyCondition)
        XCTAssertFalse(criteria(search: "   \n ").hasAnyCondition)
        XCTAssertEqual(criteria(search: "  swift \n  concurrency ").searchText, "swift concurrency")
        XCTAssertTrue(criteria(search: "swift").hasAnyCondition)
        XCTAssertTrue(criteria(section: .favorites).hasAnyCondition)
        XCTAssertTrue(criteria(status: .unplayed).hasAnyCondition)
        XCTAssertTrue(criteria(duration: .under15Minutes).hasAnyCondition)
        XCTAssertTrue(criteria(rating: .fiveStars).hasAnyCondition)
        XCTAssertTrue(criteria(notes: true).hasAnyCondition)
        let long = String(repeating: "a", count: 250)
        XCTAssertEqual(criteria(search: long).searchText.count, SavedLibrarySearchCollection.maximumSearchTextLength)
    }

    func testCriteriaSummaryListsOnlyActiveConditions() {
        XCTAssertEqual(criteria().summaryText, "All tracks")
        let full = criteria(search: "queue", section: .podcasts, status: .inProgress, duration: .over45Minutes, rating: .fourStarsOrMore, notes: true)
        XCTAssertEqual(full.summaryParts, ["Podcasts", "Search \u{201C}queue\u{201D}", "In Progress", "45 min or Longer", "4 Stars or More", "With Notes"])
        XCTAssertEqual(criteria(rating: .unrated).summaryText, "Not Rated")
    }

    func testCriteriaCodingFallsBackForUnknownValues() throws {
        let json = """
        {"searchText": "  deep work ", "section": "nope", "listeningStatusFilter": 3, "durationFilter": "under15Minutes", "showsOnlyTracksWithNotes": true}
        """
        let decoded = try JSONDecoder().decode(SavedLibrarySearchCriteria.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.searchText, "deep work")
        XCTAssertEqual(decoded.section, .allTracks)
        XCTAssertEqual(decoded.listeningStatusFilter, .all)
        XCTAssertEqual(decoded.durationFilter, .under15Minutes)
        XCTAssertEqual(decoded.ratingFilter, .anyRating)
        XCTAssertTrue(decoded.showsOnlyTracksWithNotes)

        let original = criteria(search: "swift", section: .music, status: .played, duration: .from15To45Minutes, rating: .threeStarsOrMore, notes: true)
        let roundTrip = try JSONDecoder().decode(SavedLibrarySearchCriteria.self, from: JSONEncoder().encode(original))
        XCTAssertEqual(roundTrip, original)
    }

    func testValidationReportsNameAndConditionProblems() {
        let existing = [SavedLibrarySearch(name: "Swift Talks", criteria: criteria(search: "swift"))]
        XCTAssertEqual(SavedLibrarySearchCollection.validationError(name: "  ", criteria: criteria(search: "a"), existing: existing), .emptyName)
        let longName = String(repeating: "n", count: 61)
        XCTAssertEqual(SavedLibrarySearchCollection.validationError(name: longName, criteria: criteria(search: "a"), existing: existing), .nameTooLong(60))
        XCTAssertEqual(SavedLibrarySearchCollection.validationError(name: "swift   talks", criteria: criteria(search: "a"), existing: existing), .duplicateName("swift talks"))
        XCTAssertNil(SavedLibrarySearchCollection.validationError(name: "Swift Talks", criteria: criteria(search: "a"), existing: existing, excluding: existing[0].id))
        XCTAssertEqual(SavedLibrarySearchCollection.validationError(name: "Everything", criteria: criteria(), existing: existing), .noConditions)
        XCTAssertNil(SavedLibrarySearchCollection.validationError(name: " Short Ones ", criteria: criteria(duration: .under15Minutes), existing: existing))

        let many = (0..<SavedLibrarySearchCollection.maximumSavedSearches).map {
            SavedLibrarySearch(name: "Search \($0)", criteria: criteria(search: "q\($0)"))
        }
        XCTAssertEqual(SavedLibrarySearchCollection.validationError(name: "One More", criteria: criteria(search: "x"), existing: many), .tooManySavedSearches(50))
    }

    func testErrorDescriptionsAreReadable() {
        XCTAssertEqual(SavedLibrarySearchError.emptyName.errorDescription, "Enter a name for this saved search")
        XCTAssertEqual(SavedLibrarySearchError.nameTooLong(60).errorDescription, "Saved search names can be up to 60 characters")
        XCTAssertEqual(SavedLibrarySearchError.duplicateName("Mix").errorDescription, "A saved search named Mix already exists")
        XCTAssertEqual(SavedLibrarySearchError.noConditions.errorDescription, "Type a search or choose a section or filter before saving")
        XCTAssertEqual(SavedLibrarySearchError.tooManySavedSearches(50).errorDescription, "You can keep up to 50 saved searches")
        XCTAssertEqual(SavedLibrarySearchError.notFound.errorDescription, "That saved search no longer exists")
    }

    func testNormalizationDropsInvalidDuplicatesAndOverflow() {
        let sharedID = UUID()
        let input = [
            SavedLibrarySearch(id: sharedID, name: " First ", criteria: criteria(search: "a")),
            SavedLibrarySearch(id: sharedID, name: "Same ID", criteria: criteria(search: "b")),
            SavedLibrarySearch(name: "FIRST", criteria: criteria(search: "c")),
            SavedLibrarySearch(name: "   ", criteria: criteria(search: "d")),
            SavedLibrarySearch(name: "No Conditions", criteria: criteria()),
            SavedLibrarySearch(name: String(repeating: "x", count: 61), criteria: criteria(search: "e")),
            SavedLibrarySearch(name: "Second", criteria: criteria(section: .music))
        ]
        let normalized = SavedLibrarySearchCollection.normalized(input)
        XCTAssertEqual(normalized.map(\.name), ["First", "Second"])

        let many = (0..<60).map { SavedLibrarySearch(name: "S\($0)", criteria: criteria(search: "q")) }
        XCTAssertEqual(SavedLibrarySearchCollection.normalized(many).count, 50)
    }

    func testSuggestedAndDuplicateNamesAvoidCollisions() {
        let existing = [
            SavedLibrarySearch(name: "swift", criteria: criteria(search: "swift")),
            SavedLibrarySearch(name: "swift 2", criteria: criteria(search: "swift")),
            SavedLibrarySearch(name: "Favorites", criteria: criteria(section: .favorites)),
            SavedLibrarySearch(name: "swift Copy", criteria: criteria(search: "swift"))
        ]
        XCTAssertEqual(SavedLibrarySearchCollection.suggestedName(for: criteria(search: "swift"), existing: existing), "swift 3")
        XCTAssertEqual(SavedLibrarySearchCollection.suggestedName(for: criteria(section: .music), existing: existing), "Music")
        XCTAssertEqual(SavedLibrarySearchCollection.suggestedName(for: criteria(rating: .fiveStars), existing: existing), "5 Stars")
        XCTAssertEqual(SavedLibrarySearchCollection.suggestedName(for: criteria(section: .favorites), existing: existing), "Favorites 2")
        XCTAssertEqual(SavedLibrarySearchCollection.duplicateName(for: "swift", existing: existing), "swift Copy 2")
        XCTAssertEqual(SavedLibrarySearchCollection.duplicateName(for: "Favorites", existing: existing), "Favorites Copy")
        let longName = String(repeating: "L", count: 60)
        XCTAssertEqual(SavedLibrarySearchCollection.duplicateName(for: longName, existing: []).count, 60)
    }

    func testSavedSearchesRoundTripThroughFileStore() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: url)
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/a.mp3"), title: "A", duration: 10)
        let searches = [
            SavedLibrarySearch(name: "Swift", criteria: criteria(search: "swift", section: .podcasts)),
            SavedLibrarySearch(name: "Top Rated", criteria: criteria(rating: .fiveStars, notes: true))
        ]
        store.saveLibrary([track])
        store.saveSavedLibrarySearches(searches)
        let reloaded = FileLibraryStore(fileURL: url)
        XCTAssertEqual(reloaded.loadSavedLibrarySearches(), searches)
        XCTAssertEqual(reloaded.loadLibrary().map(\.title), ["A"])
        reloaded.saveLibrary([track])
        XCTAssertEqual(reloaded.loadSavedLibrarySearches(), searches)

        let memory = InMemoryLibraryStore(savedLibrarySearches: searches + [SavedLibrarySearch(name: "swift", criteria: criteria(search: "x"))])
        XCTAssertEqual(memory.loadSavedLibrarySearches(), searches)
        memory.saveSavedLibrarySearches([searches[1]])
        XCTAssertEqual(memory.loadSavedLibrarySearches(), [searches[1]])
    }

    func testOlderLibraryFilesLoadWithoutSavedSearches() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/a.mp3"), title: "A", duration: 10)
        try JSONEncoder().encode([StoredTrack(track)]).write(to: url)
        XCTAssertTrue(FileLibraryStore(fileURL: url).loadSavedLibrarySearches().isEmpty)

        let snapshot = LibrarySnapshot(tracks: [track], smartPlaylists: [SmartPlaylist(name: "Mix", rules: [.kind(.podcast)])])
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any])
        object.removeValue(forKey: "savedLibrarySearches")
        try JSONSerialization.data(withJSONObject: object).write(to: url)
        let store = FileLibraryStore(fileURL: url)
        XCTAssertTrue(store.loadSavedLibrarySearches().isEmpty)
        XCTAssertEqual(store.loadSmartPlaylists().map(\.name), ["Mix"])
    }

    func testCorruptSavedSearchEntriesAreSkipped() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let object: [String: Any] = [
            "version": 1,
            "tracks": [],
            "savedLibrarySearches": [
                ["id": UUID().uuidString, "name": "Good", "criteria": ["searchText": "good"]],
                "not an object",
                ["id": "bad-id", "name": "Bad ID", "criteria": ["searchText": "bad"]],
                ["name": "   ", "criteria": ["searchText": "empty name"]],
                ["name": "Unknown Filters", "criteria": ["section": "music", "ratingFilter": "mystery"]],
                42
            ]
        ]
        try JSONSerialization.data(withJSONObject: object).write(to: url)
        let searches = FileLibraryStore(fileURL: url).loadSavedLibrarySearches()
        XCTAssertEqual(searches.map(\.name), ["Good", "Unknown Filters"])
        XCTAssertEqual(searches[1].criteria.section, .music)
        XCTAssertEqual(searches[1].criteria.ratingFilter, .anyRating)

        let wrongType: [String: Any] = ["version": 1, "tracks": [], "savedLibrarySearches": "broken"]
        try JSONSerialization.data(withJSONObject: wrongType).write(to: url)
        XCTAssertTrue(FileLibraryStore(fileURL: url).loadSavedLibrarySearches().isEmpty)
    }
}
