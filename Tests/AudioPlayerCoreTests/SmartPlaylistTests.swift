import XCTest
@testable import AudioPlayerCore

@MainActor
final class SmartPlaylistTests: XCTestCase {
    private let commute = AudioTrack(url: URL(fileURLWithPath: "/lib/commute.m4a"), title: "Morning Commute", artist: "Host A", album: "Daily Show", duration: 20 * 60, kind: .podcast)
    private let interview = AudioTrack(url: URL(fileURLWithPath: "/lib/interview.m4a"), title: "Long Interview", artist: "Host A", album: "Daily Show", duration: 70 * 60, kind: .podcast)
    private let song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Café Song", artist: "Band", duration: 4 * 60, kind: .music)
    private let loose = AudioTrack(url: URL(fileURLWithPath: "/lib/loose.mp3"), title: "Loose Track", duration: 0, kind: .music)

    private var allTracks: [AudioTrack] { [commute, interview, song, loose] }

    private var context: SmartPlaylistContext {
        SmartPlaylistContext(
            tags: [
                TrackTagAssignment(trackID: commute.id, name: "Commute"),
                TrackTagAssignment(trackID: song.id, name: "Commute"),
                TrackTagAssignment(trackID: interview.id, name: "Interview")
            ],
            ratings: [
                TrackRating(trackID: commute.id, stars: 5),
                TrackRating(trackID: song.id, stars: 2)
            ],
            listeningStatuses: [
                ListeningStatusRecord(trackID: commute.id, status: .inProgress),
                ListeningStatusRecord(trackID: interview.id, status: .played)
            ],
            favoriteTrackIDs: [song.id],
            notedTrackIDs: [interview.id]
        )
    }

    private func titles(_ playlist: SmartPlaylist, context: SmartPlaylistContext? = nil) -> [String] {
        SmartPlaylistCollection.tracks(matching: playlist, in: allTracks, context: context ?? self.context).map(\.title)
    }

    private func makeDirectory(_ name: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func testTagRatingAndStatusRulesMatchLiveLibraryData() {
        XCTAssertEqual(titles(SmartPlaylist(name: "Commute", rules: [.tag("commute")])), ["Morning Commute", "Café Song"])
        XCTAssertEqual(titles(SmartPlaylist(name: "No Commute", rules: [.withoutTag("Commute")])), ["Long Interview", "Loose Track"])
        XCTAssertEqual(titles(SmartPlaylist(name: "Top", rules: [.minimumRating(4)])), ["Morning Commute"])
        XCTAssertEqual(titles(SmartPlaylist(name: "Unrated", rules: [.unrated])), ["Long Interview", "Loose Track"])
        XCTAssertEqual(titles(SmartPlaylist(name: "Started", rules: [.listeningStatus(.inProgress)])), ["Morning Commute"])
        XCTAssertEqual(titles(SmartPlaylist(name: "Fresh", rules: [.listeningStatus(.unplayed)])), ["Café Song", "Loose Track"])
        XCTAssertEqual(titles(SmartPlaylist(name: "Done", rules: [.listeningStatus(.played)])), ["Long Interview"])
    }

    func testDurationKindFavoriteAndNoteRules() {
        XCTAssertEqual(titles(SmartPlaylist(name: "Short", rules: [.durationMinutes(minimum: nil, maximum: 15)])), ["Café Song", "Loose Track"])
        XCTAssertEqual(titles(SmartPlaylist(name: "Middle", rules: [.durationMinutes(minimum: 15, maximum: 45)])), ["Morning Commute"])
        XCTAssertEqual(titles(SmartPlaylist(name: "Long", rules: [.durationMinutes(minimum: 45, maximum: nil)])), ["Long Interview"])
        XCTAssertEqual(titles(SmartPlaylist(name: "Podcasts", rules: [.kind(.podcast)])), ["Morning Commute", "Long Interview"])
        XCTAssertEqual(titles(SmartPlaylist(name: "Music", rules: [.kind(.music)])), ["Café Song", "Loose Track"])
        XCTAssertEqual(titles(SmartPlaylist(name: "Favorites", rules: [.favorite(true)])), ["Café Song"])
        XCTAssertEqual(titles(SmartPlaylist(name: "Others", rules: [.favorite(false)])), ["Morning Commute", "Long Interview", "Loose Track"])
        XCTAssertEqual(titles(SmartPlaylist(name: "Noted", rules: [.hasNote(true)])), ["Long Interview"])
        XCTAssertEqual(titles(SmartPlaylist(name: "No Note", rules: [.hasNote(false)])), ["Morning Commute", "Café Song", "Loose Track"])
    }

    func testShowAndTitleTextRulesIgnoreCaseAndDiacritics() {
        XCTAssertEqual(titles(SmartPlaylist(name: "Show", rules: [.show(.contains, "daily")])), ["Morning Commute", "Long Interview"])
        XCTAssertEqual(titles(SmartPlaylist(name: "Artist", rules: [.show(.isExactly, "band")])), ["Café Song"])
        XCTAssertEqual(titles(SmartPlaylist(name: "Not Daily", rules: [.show(.doesNotContain, "Daily")])), ["Café Song", "Loose Track"])
        XCTAssertEqual(titles(SmartPlaylist(name: "Cafe", rules: [.title(.contains, "cafe")])), ["Café Song"])
        XCTAssertEqual(titles(SmartPlaylist(name: "No Interview", rules: [.title(.doesNotContain, "interview")])), ["Morning Commute", "Café Song", "Loose Track"])
        XCTAssertEqual(titles(SmartPlaylist(name: "Exact", rules: [.title(.isExactly, "loose track")])), ["Loose Track"])
    }

    func testMatchAllRequiresEveryRuleAndMatchAnyRequiresOne() {
        let rules: [SmartPlaylistRule] = [.tag("Commute"), .kind(.podcast), .listeningStatus(.inProgress)]
        XCTAssertEqual(titles(SmartPlaylist(name: "All", matchMode: .all, rules: rules)), ["Morning Commute"])
        XCTAssertEqual(titles(SmartPlaylist(name: "Any", matchMode: .any, rules: rules)), ["Morning Commute", "Long Interview", "Café Song"])
        XCTAssertTrue(titles(SmartPlaylist(name: "Empty", rules: [])).isEmpty)
    }

    func testMatchingTracksKeepLibraryOrderAndDropDuplicates() {
        let playlist = SmartPlaylist(name: "Music", rules: [.kind(.music)])
        let result = SmartPlaylistCollection.tracks(matching: playlist, in: [song, loose, song], context: context)
        XCTAssertEqual(result.map(\.title), ["Café Song", "Loose Track"])
    }

    func testRulesReactWhenTagsRatingsOrStatusChange() {
        let playlist = SmartPlaylist(name: "Commute Top", rules: [.tag("Commute"), .minimumRating(4)])
        XCTAssertEqual(titles(playlist), ["Morning Commute"])
        var changed = context
        changed.ratings = TrackRatingLog.setting(5, for: song.id, in: changed.ratings)
        XCTAssertEqual(titles(playlist, context: changed), ["Morning Commute", "Café Song"])
        changed.tags = TrackTagLog.removing("Commute", from: commute.id, in: changed.tags)
        XCTAssertEqual(titles(playlist, context: changed), ["Café Song"])
    }

    func testValidationReportsNameRuleAndDuplicateProblems() {
        let existing = [SmartPlaylist(name: "Commute Mix", rules: [.tag("Commute")])]
        XCTAssertEqual(SmartPlaylistCollection.validationError(name: "   ", rules: [.unrated], existing: existing), .emptyName)
        XCTAssertEqual(SmartPlaylistCollection.validationError(name: String(repeating: "a", count: 61), rules: [.unrated], existing: existing), .nameTooLong(60))
        XCTAssertEqual(SmartPlaylistCollection.validationError(name: "commute   mix", rules: [.unrated], existing: existing), .duplicateName("commute mix"))
        XCTAssertNil(SmartPlaylistCollection.validationError(name: "Commute Mix", rules: [.unrated], existing: existing, excluding: existing[0].id))
        XCTAssertEqual(SmartPlaylistCollection.validationError(name: "New", rules: [], existing: existing), .noRules)
        XCTAssertEqual(SmartPlaylistCollection.validationError(name: "New", rules: Array(repeating: .unrated, count: 11), existing: existing), .tooManyRules(10))
        XCTAssertEqual(SmartPlaylistCollection.validationError(name: "New", rules: [.unrated, .tag(" ")], existing: existing), .emptyRuleText(1))
        XCTAssertEqual(SmartPlaylistCollection.validationError(name: "New", rules: [.show(.contains, "")], existing: existing), .emptyRuleText(0))
        XCTAssertEqual(SmartPlaylistCollection.validationError(name: "New", rules: [.minimumRating(6)], existing: existing), .invalidRating(0))
        XCTAssertEqual(SmartPlaylistCollection.validationError(name: "New", rules: [.durationMinutes(minimum: 30, maximum: 10)], existing: existing), .invalidDuration(0))
        XCTAssertEqual(SmartPlaylistCollection.validationError(name: "New", rules: [.durationMinutes(minimum: nil, maximum: nil)], existing: existing), .invalidDuration(0))
        XCTAssertEqual(SmartPlaylistCollection.validationError(name: "New", rules: [.durationMinutes(minimum: -1, maximum: nil)], existing: existing), .invalidDuration(0))
        XCTAssertNil(SmartPlaylistCollection.validationError(name: "  New   One ", rules: [.durationMinutes(minimum: 10, maximum: 30)], existing: existing))
    }

    func testErrorDescriptionsAreReadable() {
        XCTAssertEqual(SmartPlaylistError.emptyName.errorDescription, "Enter a smart playlist name")
        XCTAssertEqual(SmartPlaylistError.duplicateName("Mix").errorDescription, "A smart playlist named Mix already exists")
        XCTAssertEqual(SmartPlaylistError.emptyRuleText(1).errorDescription, "Rule 2 needs a value")
        XCTAssertEqual(SmartPlaylistError.invalidDuration(0).errorDescription, "Rule 1 needs a length in minutes, with the shortest no longer than the longest")
        XCTAssertEqual(SmartPlaylistError.notFound.errorDescription, "That smart playlist no longer exists")
    }

    func testNormalizationDropsInvalidDuplicatesAndCleansNamesAndRules() {
        let shared = UUID()
        let playlists = [
            SmartPlaylist(id: shared, name: "  Commute   Mix ", rules: [.tag(" Commute "), .tag("")]),
            SmartPlaylist(name: "commute mix", rules: [.unrated]),
            SmartPlaylist(id: shared, name: "Other", rules: [.unrated]),
            SmartPlaylist(name: "", rules: [.unrated]),
            SmartPlaylist(name: "No Rules", rules: [.minimumRating(9)]),
            SmartPlaylist(name: "Shows", matchMode: .any, rules: [.show(.contains, " Daily  Show ")])
        ]
        let normalized = SmartPlaylistCollection.normalized(playlists)
        XCTAssertEqual(normalized.map(\.name), ["Commute Mix", "Shows"])
        XCTAssertEqual(normalized[0].rules, [.tag("Commute")])
        XCTAssertEqual(normalized[1].rules, [.show(.contains, "Daily Show")])
        XCTAssertEqual(normalized[1].matchMode, .any)
    }

    func testDuplicateNamesAvoidExistingCopies() {
        let playlists = [
            SmartPlaylist(name: "Mix", rules: [.unrated]),
            SmartPlaylist(name: "Mix Copy", rules: [.unrated])
        ]
        XCTAssertEqual(SmartPlaylistCollection.duplicateName(for: "Mix", in: playlists), "Mix Copy 2")
        XCTAssertEqual(SmartPlaylistCollection.duplicateName(for: "Other", in: playlists), "Other Copy")
    }

    func testRuleSummariesDescribeEachRule() {
        XCTAssertEqual(SmartPlaylistRule.tag("Commute").summaryText, "Tag is Commute")
        XCTAssertEqual(SmartPlaylistRule.withoutTag("Commute").summaryText, "Tag is not Commute")
        XCTAssertEqual(SmartPlaylistRule.minimumRating(1).summaryText, "Rated 1 star or more")
        XCTAssertEqual(SmartPlaylistRule.minimumRating(4).summaryText, "Rated 4 stars or more")
        XCTAssertEqual(SmartPlaylistRule.durationMinutes(minimum: 10, maximum: 30.5).summaryText, "Length between 10 and 30.5 min")
        XCTAssertEqual(SmartPlaylistRule.durationMinutes(minimum: nil, maximum: 45).summaryText, "Length at most 45 min")
        XCTAssertEqual(SmartPlaylistRule.show(.doesNotContain, "News").summaryText, "Show or artist does not contain News")
        XCTAssertEqual(SmartPlaylistRule.title(.isExactly, "Intro").summaryText, "Title is Intro")
        XCTAssertEqual(SmartPlaylistRule.kind(.podcast).summaryText, "Podcasts")
        XCTAssertEqual(SmartPlaylistRule.favorite(false).summaryText, "Not favorites")
        XCTAssertEqual(SmartPlaylistRule.hasNote(true).summaryText, "Has a note")
        let playlist = SmartPlaylist(name: "Mix", matchMode: .any, rules: [.unrated, .favorite(true)])
        XCTAssertEqual(playlist.rulesSummaryText, "Not rated or Favorites")
        XCTAssertEqual(SmartPlaylist(name: "None").rulesSummaryText, "No rules")
    }

    func testEveryRuleRoundTripsThroughJSON() throws {
        let rules: [SmartPlaylistRule] = [
            .tag("Commute"), .withoutTag("News"), .minimumRating(3), .unrated, .listeningStatus(.played),
            .durationMinutes(minimum: 5, maximum: nil), .durationMinutes(minimum: nil, maximum: 12.5),
            .show(.isExactly, "Daily Show"), .title(.doesNotContain, "Trailer"), .kind(.music), .favorite(false), .hasNote(true)
        ]
        let playlist = SmartPlaylist(name: "Everything", matchMode: .any, rules: rules)
        let data = try JSONEncoder().encode(playlist)
        XCTAssertEqual(try JSONDecoder().decode(SmartPlaylist.self, from: data), playlist)
        let partial = try JSONDecoder().decode(SmartPlaylist.self, from: Data("{\"name\":\"Old\",\"rules\":[{\"type\":\"unrated\"}]}".utf8))
        XCTAssertEqual(partial.name, "Old")
        XCTAssertEqual(partial.matchMode, .all)
        XCTAssertEqual(partial.rules, [.unrated])
    }

    func testFileStoreKeepsSmartPlaylistsAcrossSavingOtherLibraryData() throws {
        let directory = try makeDirectory("smart-playlists")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: url)
        let playlist = SmartPlaylist(name: "Commute Mix", matchMode: .any, rules: [.tag("Commute"), .durationMinutes(minimum: nil, maximum: 30)])
        store.saveLibrary([commute, song])
        store.saveSmartPlaylists([playlist, SmartPlaylist(name: "Broken", rules: [])])
        store.saveTrackTags([TrackTagAssignment(trackID: commute.id, name: "Commute")])
        store.saveFavoriteTrackIDs([song.id])
        let reloaded = FileLibraryStore(fileURL: url)
        XCTAssertEqual(reloaded.loadSmartPlaylists(), [playlist])
        XCTAssertEqual(reloaded.loadTrackTags(), [TrackTagAssignment(trackID: commute.id, name: "Commute")])
        XCTAssertEqual(reloaded.loadLibrary(), [commute, song])
    }

    func testOlderLibraryFileWithoutSmartPlaylistsLoadsNone() throws {
        let directory = try makeDirectory("smart-playlists-old")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        try Data("{\"version\":1,\"tracks\":[]}".utf8).write(to: url)
        XCTAssertTrue(FileLibraryStore(fileURL: url).loadSmartPlaylists().isEmpty)
        try JSONEncoder().encode([StoredTrack(commute)]).write(to: url)
        let legacy = FileLibraryStore(fileURL: url)
        XCTAssertEqual(legacy.loadLibrary().map(\.title), ["Morning Commute"])
        XCTAssertTrue(legacy.loadSmartPlaylists().isEmpty)
    }

    func testUnreadableSmartPlaylistEntriesAreSkippedWithoutLosingTheOthers() throws {
        let directory = try makeDirectory("smart-playlists-partial")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let json = """
        {"version":1,"tracks":[],"smartPlaylists":[{"name":"Commute","rules":[{"type":"tag","text":"Commute"}]},{"name":"Future","rules":[{"type":"mood","text":"Calm"}]},"junk",[1,2],{"name":"Unrated","matchMode":"any","rules":[{"type":"unrated"}]}]}
        """
        try Data(json.utf8).write(to: url)
        let store = FileLibraryStore(fileURL: url)
        XCTAssertEqual(store.loadSmartPlaylists().map(\.name), ["Commute", "Unrated"])
        XCTAssertEqual(store.loadSmartPlaylists().last?.matchMode, .any)
        XCTAssertFalse(store.recoveredFromCorruption)
    }

    func testSmartPlaylistsStoredWithTheWrongTypeLoadAsNone() throws {
        let directory = try makeDirectory("smart-playlists-wrong-type")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        try Data("{\"version\":1,\"tracks\":[],\"smartPlaylists\":\"broken\"}".utf8).write(to: url)
        XCTAssertTrue(FileLibraryStore(fileURL: url).loadSmartPlaylists().isEmpty)
        XCTAssertFalse(FileLibraryStore(fileURL: url).recoveredFromCorruption)
    }

    func testCorruptedLibraryFileIsBackedUpAndLoadsNoSmartPlaylists() throws {
        let directory = try makeDirectory("smart-playlists-corrupt")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        try Data("{not json".utf8).write(to: url)
        let store = FileLibraryStore(fileURL: url)
        XCTAssertTrue(store.loadLibrary().isEmpty)
        XCTAssertTrue(store.recoveredFromCorruption)
        XCTAssertTrue(store.loadSmartPlaylists().isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: CorruptStoreBackup.backupURL(for: url).path))
    }

    func testInMemoryStoreNormalizesSavedSmartPlaylists() {
        let store = InMemoryLibraryStore(smartPlaylists: [
            SmartPlaylist(name: "Mix", rules: [.unrated]),
            SmartPlaylist(name: "mix", rules: [.unrated])
        ])
        XCTAssertEqual(store.loadSmartPlaylists().count, 1)
        store.saveSmartPlaylists([SmartPlaylist(name: "  Travel ", rules: [.kind(.podcast)])])
        XCTAssertEqual(store.loadSmartPlaylists().map(\.name), ["Travel"])
    }
}
