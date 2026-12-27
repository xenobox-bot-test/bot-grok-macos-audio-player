import Foundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastPlaceAtlasModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var player: PlayerViewModel!

    private var atlas: PodcastPlaceAtlasModel { player.podcastPlaceAtlas }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("podcast-place-atlas-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "European Journeys", album: "Travel", duration: 1_200, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Asian Journeys", album: "Weekly", duration: 900, kind: .podcast)
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: StubAudioEngine())
        )
        player.currentDate = { Date(timeIntervalSince1970: 1_800_000_000) }
        atlas.attach(store())
        XCTAssertTrue(player.selectQueueTrack(id: first.id))
        atlas.open(player: player)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<PodcastAtlasState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("atlas.json"))
    }

    private func input(
        _ place: PodcastAtlasPlace,
        latitude: String? = nil,
        longitude: String? = nil,
        track: AudioTrack? = nil,
        time: String? = nil,
        aliases: String? = nil
    ) -> PodcastAtlasDraftInput {
        let mention = place.mentions.first { $0.id == atlas.draftMentionID } ?? place.mentions[0]
        return PodcastAtlasDraftInput(
            place: place,
            aliases: aliases ?? place.aliases.joined(separator: ", "),
            latitude: latitude ?? place.coordinate.map { String($0.latitude) } ?? "",
            longitude: longitude ?? place.coordinate.map { String($0.longitude) } ?? "",
            trackID: track?.id ?? mention.source.trackID,
            timeText: time ?? String(mention.source.timestamp),
            excerpt: mention.excerpt
        )
    }

    @discardableResult
    private func add(
        _ name: String,
        region: String = "Europe",
        country: String = "France",
        category: PodcastAtlasCategory = .city,
        coordinate: PodcastAtlasCoordinate? = nil,
        track: AudioTrack? = nil,
        time: String = "1:00",
        aliases: String = "",
        notes: String = ""
    ) throws -> UUID {
        let episode = track ?? first!
        XCTAssertTrue(atlas.beginNew(trackID: episode.id))
        var draft = try XCTUnwrap(atlas.draft)
        draft.name = name
        draft.region = region
        draft.country = country
        draft.category = category
        draft.coordinate = coordinate
        draft.notes = notes
        XCTAssertTrue(atlas.saveDraft(input(draft, time: time, aliases: aliases)), atlas.errorText ?? "")
        return draft.id
    }

    private func place(_ id: UUID) throws -> PodcastAtlasPlace {
        try XCTUnwrap(atlas.saved.places.first { $0.id == id })
    }

    private func writeTranscript(_ lines: [(String, String)], file: String) throws {
        var content = "WEBVTT\n\n"
        for (start, text) in lines {
            content += "\(start) --> 00:59:00.000\n\(text)\n\n"
        }
        try content.write(to: directory.appendingPathComponent(file), atomically: true, encoding: .utf8)
    }

    func testSaveAtCurrentPlaybackMomentAndPersist() throws {
        XCTAssertTrue(player.seek(to: 75.5))
        XCTAssertTrue(atlas.beginCurrent())
        var draft = try XCTUnwrap(atlas.draft)
        XCTAssertEqual(draft.mentions.first?.source.timestamp, 75.5)
        XCTAssertEqual(draft.mentions.first?.source.trackID, first.id)
        draft.name = "  Paris  "
        draft.region = " Europe "
        draft.country = "France"
        draft.notes = "Walk along the Seine"
        XCTAssertTrue(atlas.saveDraft(input(draft, latitude: "48.8566", longitude: "2.3522", aliases: "파리, paris, 파리")))
        let saved = try place(draft.id)
        XCTAssertEqual(saved.name, "Paris")
        XCTAssertEqual(saved.region, "Europe")
        XCTAssertEqual(saved.aliases, ["파리"])
        XCTAssertEqual(saved.coordinate, PodcastAtlasCoordinate(latitude: 48.8566, longitude: 2.3522))
        XCTAssertNil(atlas.draft)

        let reopened = PodcastPlaceAtlasModel()
        reopened.attach(store())
        XCTAssertEqual(reopened.saved, atlas.saved)
    }

    func testCoordinatesRequireBothValuesWithinValidRanges() throws {
        XCTAssertNil(try PodcastAtlasCoordinate.parse(latitude: "", longitude: " "))
        XCTAssertEqual(try PodcastAtlasCoordinate.parse(latitude: "-90", longitude: "180"), PodcastAtlasCoordinate(latitude: -90, longitude: 180))
        for pair in [("10", ""), ("", "20"), ("91", "0"), ("0", "-181"), ("nan", "0"), ("0", "inf"), ("north", "2")] {
            XCTAssertThrowsError(try PodcastAtlasCoordinate.parse(latitude: pair.0, longitude: pair.1))
        }
        let paris = PodcastAtlasCoordinate(latitude: 48.8566, longitude: 2.3522)
        let london = PodcastAtlasCoordinate(latitude: 51.5074, longitude: -0.1278)
        XCTAssertEqual(paris.distance(to: paris), 0, accuracy: 0.001)
        XCTAssertEqual(paris.distance(to: london), 343.5, accuracy: 2)
    }

    func testInvalidDraftRemainsOpenAndDoesNotSave() throws {
        XCTAssertTrue(atlas.beginNew(trackID: first.id))
        var draft = try XCTUnwrap(atlas.draft)
        XCTAssertFalse(atlas.saveDraft(input(draft)))
        draft.name = "Paris"
        XCTAssertFalse(atlas.saveDraft(input(draft, latitude: "100", longitude: "2")))
        XCTAssertFalse(atlas.saveDraft(input(draft, time: "30:00")))
        XCTAssertFalse(atlas.saveDraft(input(draft, time: "invalid")))
        XCTAssertTrue(atlas.saved.places.isEmpty)
        XCTAssertNotNil(atlas.draft)
        XCTAssertFalse(atlas.beginNew(trackID: second.id))
        atlas.cancelDraft()
        XCTAssertNil(atlas.draft)
        XCTAssertFalse(atlas.beginNew(trackID: UUID()))
    }

    func testFiltersCombineRegionCountryCategoryStatusAndEpisode() throws {
        let paris = try add("Paris")
        let louvre = try add("Louvre", category: .museum, track: second)
        let tokyo = try add("Tokyo", region: "East Asia", country: "Japan", track: second)
        let unknown = try add("Hidden Cafe", region: "", country: "", category: .food)
        XCTAssertTrue(atlas.setStatus(.wishlist, for: louvre))
        XCTAssertTrue(atlas.setStatus(.visited, for: tokyo))

        atlas.filter.region = "europe"
        XCTAssertEqual(atlas.visiblePlaces.map { $0.id }, [louvre, paris])
        atlas.filter.category = .museum
        XCTAssertEqual(atlas.visiblePlaces.map { $0.id }, [louvre])
        atlas.filter = PodcastAtlasFilter()
        atlas.filter.status = .visited
        XCTAssertEqual(atlas.visiblePlaces.map { $0.id }, [tokyo])
        atlas.filter = PodcastAtlasFilter()
        atlas.filter.episodeID = second.id
        XCTAssertEqual(Set(atlas.visiblePlaces.map { $0.id }), Set([louvre, tokyo]))
        atlas.filter.country = "France"
        XCTAssertEqual(atlas.visiblePlaces.map { $0.id }, [louvre])
        atlas.filter = PodcastAtlasFilter()
        atlas.filter.search = "ASIAN JOURNEYS"
        XCTAssertEqual(Set(atlas.visiblePlaces.map { $0.id }), Set([louvre, tokyo]))
        let groups = atlas.saved.groups(PodcastAtlasFilter())
        XCTAssertEqual(groups.map { $0.title }, ["East Asia", "Europe", "No Region"])
        XCTAssertEqual(groups.last?.places.map { $0.id }, [unknown])
    }

    func testVisitStatusNotesAndUndo() throws {
        let id = try add("Kyoto", region: "East Asia", country: "Japan")
        XCTAssertTrue(atlas.setStatus(.wishlist, for: id, note: "See the temples"))
        XCTAssertEqual(try place(id).status, .wishlist)
        XCTAssertNil(try place(id).visitedAt)
        XCTAssertTrue(atlas.setStatus(.visited, for: id, note: "Beautiful in autumn"))
        XCTAssertEqual(try place(id).visitedAt, Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(try place(id).notes, "See the temples\n\nBeautiful in autumn")
        XCTAssertTrue(atlas.setStatus(.mentioned, for: id))
        XCTAssertNil(try place(id).visitedAt)
        XCTAssertTrue(atlas.undo())
        XCTAssertEqual(try place(id).status, .visited)
        XCTAssertEqual(try store().load(), atlas.saved)
    }

    func testTranscriptExtractionCombinesMentionsAcrossEpisodes() throws {
        try writeTranscript([
            ("00:00:20.000", "We visited New York City and then flew to Paris."),
            ("00:00:05.000", "서울에서 시작해서 교토로 갔습니다."),
            ("00:00:30.000", "The parish was quiet today."),
            ("00:30:00.000", "Beyond the episode in London.")
        ], file: "first.vtt")
        try writeTranscript([
            ("00:00:10.000", "I remember 파리 and Tokyo.")
        ], file: "second.vtt")

        XCTAssertTrue(atlas.scanTranscripts(trackID: first.id))
        XCTAssertEqual(atlas.suggestions.map { $0.place.name }, ["Seoul", "Kyoto", "New York City", "Paris"])
        XCTAssertTrue(atlas.scanTranscripts(trackID: nil))
        XCTAssertEqual(atlas.suggestions.count, 6)
        XCTAssertTrue(atlas.importSuggestions(Set(atlas.suggestions.map { $0.id }), status: .wishlist))
        XCTAssertEqual(atlas.saved.places.count, 5)
        let paris = try XCTUnwrap(atlas.saved.places.first { $0.name == "Paris" })
        XCTAssertEqual(paris.mentions.count, 2)
        XCTAssertEqual(Set(paris.mentions.map { $0.source.trackID }), Set([first.id, second.id]))
        XCTAssertEqual(paris.status, .wishlist)
        XCTAssertEqual(paris.country, "France")
        XCTAssertNotNil(paris.coordinate)
        XCTAssertTrue(atlas.suggestions.isEmpty)
        XCTAssertTrue(atlas.scanTranscripts(trackID: nil))
        XCTAssertTrue(atlas.suggestions.isEmpty)
        XCTAssertFalse(atlas.importSuggestions([]))
        XCTAssertTrue(atlas.undo())
        XCTAssertTrue(atlas.saved.places.isEmpty)
    }

    func testExtractionFindsCustomPlacesAndContextualNames() throws {
        let custom = try add("Blue Bottle Coffee", region: "North America", country: "United States", category: .food, aliases: "BBC Cafe")
        let state = atlas.saved
        let matches = PodcastAtlasExtractor.detect(
            in: "We stopped at BBC Cafe, then visited Silver Lake Museum. Later we arrived in Oaxaca.",
            state: state
        )
        XCTAssertEqual(matches.map { $0.place.name }, ["Blue Bottle Coffee", "Silver Lake Museum", "Oaxaca"])
        XCTAssertEqual(matches.first?.targetID, custom)
        XCTAssertEqual(matches[1].place.category, .museum)
        XCTAssertNil(matches[2].place.coordinate)
        XCTAssertTrue(PodcastAtlasExtractor.detect(in: "Parisian food and romantic stories", state: state).isEmpty)
        XCTAssertEqual(PodcastAtlasExtractor.knownLocation(named: "NYC")?.name, "New York City")
    }

    func testReviewingSuggestionsPreservesExistingVisitDetails() throws {
        let paris = try add("Paris", notes: "Original note")
        XCTAssertTrue(atlas.setStatus(.visited, for: paris))
        try writeTranscript([
            ("00:02:00.000", "Paris was raining."),
            ("00:03:00.000", "We visited Silver Lake Museum.")
        ], file: "first.vtt")
        XCTAssertTrue(atlas.scanTranscripts(trackID: first.id))
        let existing = try XCTUnwrap(atlas.suggestions.first { $0.targetID == paris })
        XCTAssertTrue(atlas.reviewSuggestion(existing.id))
        let reviewed = try XCTUnwrap(atlas.draft)
        XCTAssertEqual(reviewed.mentions.count, 2)
        XCTAssertTrue(atlas.saveDraft(input(reviewed)), atlas.errorText ?? "")
        XCTAssertEqual(try place(paris).status, .visited)
        XCTAssertEqual(try place(paris).notes, "Original note")
        XCTAssertEqual(atlas.suggestions.count, 1)

        let remaining = try XCTUnwrap(atlas.suggestions.first)
        XCTAssertTrue(atlas.reviewSuggestion(remaining.id))
        var draft = try XCTUnwrap(atlas.draft)
        draft.region = "North America"
        draft.country = "United States"
        XCTAssertTrue(atlas.saveDraft(input(draft)))
        XCTAssertTrue(atlas.suggestions.isEmpty)
        XCTAssertEqual(atlas.saved.places.count, 2)
    }

    func testDuplicatePlacesCanCombineOrRemainDistinctByCountry() throws {
        let paris = try add("Paris", notes: "First visit")
        XCTAssertTrue(atlas.beginNew(trackID: second.id, timestamp: 30))
        var draft = try XCTUnwrap(atlas.draft)
        draft.name = "paris"
        draft.country = "France"
        draft.notes = "Second mention"
        XCTAssertFalse(atlas.saveDraft(input(draft)))
        XCTAssertTrue(atlas.saveDraft(input(draft), combineExisting: true), atlas.errorText ?? "")
        XCTAssertEqual(try place(paris).mentions.count, 2)
        XCTAssertEqual(try place(paris).notes, "First visit\n\nSecond mention")

        let texas = try add("Paris", region: "North America", country: "United States")
        XCTAssertNotEqual(paris, texas)
        XCTAssertEqual(atlas.saved.places.count, 2)
    }

    func testMergeAndMentionRemovalCanBeUndone() throws {
        let a = try add("Paris", coordinate: PodcastAtlasCoordinate(latitude: 48.8566, longitude: 2.3522))
        let b = try add("City of Light", region: "", country: "", track: second, notes: "Evening walk")
        XCTAssertFalse(atlas.merge(a, into: a))
        XCTAssertTrue(atlas.merge(b, into: a))
        XCTAssertEqual(atlas.saved.places.count, 1)
        let merged = try place(a)
        XCTAssertEqual(merged.mentions.count, 2)
        XCTAssertEqual(merged.aliases, ["City of Light"])
        XCTAssertEqual(merged.notes, "Evening walk")
        XCTAssertTrue(atlas.removeMention(merged.mentions[1].id, from: a))
        XCTAssertFalse(atlas.removeMention(merged.mentions[0].id, from: a))
        XCTAssertTrue(atlas.undo())
        XCTAssertEqual(try place(a).mentions.count, 2)
        XCTAssertTrue(atlas.undo())
        XCTAssertEqual(atlas.saved.places.count, 2)
    }

    func testPlaybackJumpsToMentionsAndRejectsMissingEpisodes() throws {
        let paris = try add("Paris", time: "1:30")
        let tokyo = try add("Tokyo", region: "East Asia", country: "Japan", track: second, time: "2:15")
        let tokyoMention = try XCTUnwrap(try place(tokyo).mentions.first)
        XCTAssertTrue(atlas.play(tokyoMention))
        XCTAssertEqual(player.currentTrack?.id, second.id)
        XCTAssertEqual(player.currentTime, 135, accuracy: 0.01)

        XCTAssertTrue(player.seek(to: 200))
        XCTAssertTrue(atlas.addCurrentMention(to: paris))
        XCTAssertFalse(atlas.addCurrentMention(to: paris))
        XCTAssertEqual(try place(paris).mentions.count, 2)

        atlas.filter.region = "Europe"
        atlas.filter.episodeID = first.id
        XCTAssertTrue(atlas.playNextMention())
        XCTAssertEqual(player.currentTrack?.id, first.id)
        XCTAssertEqual(player.currentTime, 90, accuracy: 0.01)

        let missing = PodcastAtlasMention(source: PodcastGlossarySource(trackID: UUID(), episodeTitle: "Missing", show: "", timestamp: 0))
        XCTAssertFalse(atlas.play(missing))
        XCTAssertNotNil(atlas.errorText)
    }

    func testNearbyPlacesUseGeographicDistance() throws {
        let paris = try add("Paris", coordinate: PodcastAtlasCoordinate(latitude: 48.8566, longitude: 2.3522))
        let louvre = try add("Louvre", category: .museum, coordinate: PodcastAtlasCoordinate(latitude: 48.8606, longitude: 2.3376))
        try add("Tokyo", region: "East Asia", country: "Japan", coordinate: PodcastAtlasCoordinate(latitude: 35.6762, longitude: 139.6503))
        let unknown = try add("Unknown place")
        XCTAssertEqual(atlas.saved.nearby(paris).map { $0.id }, [louvre])
        XCTAssertTrue(atlas.saved.nearby(unknown).isEmpty)
    }

    func testExportsRespectFiltersAndProtectSavedData() throws {
        let paris = try add("Paris *center*", coordinate: PodcastAtlasCoordinate(latitude: 48.8566, longitude: -2.5), notes: "Said \"hello\"")
        try add("=Tokyo", region: "East Asia", country: "Japan", track: second)
        XCTAssertTrue(atlas.setStatus(.visited, for: paris))
        atlas.filter.region = "Europe"

        let markdownURL = directory.appendingPathComponent("atlas.md")
        let csvURL = directory.appendingPathComponent("atlas.csv")
        XCTAssertTrue(atlas.export(to: markdownURL, filteredOnly: true))
        let markdown = try String(contentsOf: markdownURL, encoding: .utf8)
        XCTAssertTrue(markdown.contains("Paris \\*center\\*"))
        XCTAssertTrue(markdown.contains("Visited on: 2027-01-15"))
        XCTAssertTrue(markdown.contains("European Journeys"))
        XCTAssertFalse(markdown.contains("Tokyo"))

        XCTAssertTrue(atlas.export(to: csvURL))
        let csv = try String(contentsOf: csvURL, encoding: .utf8)
        XCTAssertTrue(csv.contains("\"'=Tokyo\""))
        XCTAssertTrue(csv.contains("\"Said \"\"hello\"\"\""))
        XCTAssertTrue(csv.contains(",-2.5,"))
        XCTAssertEqual(csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }.count, 3)

        XCTAssertFalse(atlas.export(to: directory.appendingPathComponent("atlas.txt")))
        XCTAssertFalse(atlas.export(to: store().fileURL))
        let protectedAudio = directory.appendingPathComponent("protected.csv")
        XCTAssertTrue(atlas.export(to: protectedAudio))
    }

    func testExportDoesNotOverwriteAudioWithExportExtension() throws {
        try add("Paris")
        let audio = AudioTrack(url: directory.appendingPathComponent("recording.csv"), title: "Recording", duration: 100, kind: .podcast)
        let other = PlayerViewModel(
            library: [audio],
            controller: PlaybackController(playlist: Playlist(tracks: [audio], currentTrackID: audio.id), engine: StubAudioEngine())
        )
        other.podcastPlaceAtlas.attach(store())
        other.podcastPlaceAtlas.open(player: other)
        try Data("audio".utf8).write(to: audio.url)
        XCTAssertFalse(other.podcastPlaceAtlas.export(to: audio.url))
        XCTAssertEqual(try Data(contentsOf: audio.url), Data("audio".utf8))
    }

    func testCorruptStorageBlocksChangesAndRecoveryKeepsBackup() throws {
        try add("Paris")
        let corrupt = Data("not json".utf8)
        try corrupt.write(to: store().fileURL)
        atlas.reload()
        XCTAssertTrue(atlas.loadFailed)
        XCTAssertFalse(atlas.beginNew(trackID: first.id))
        XCTAssertEqual(try Data(contentsOf: store().fileURL), corrupt)
        XCTAssertTrue(atlas.recover())
        XCTAssertFalse(atlas.loadFailed)
        XCTAssertTrue(atlas.saved.places.isEmpty)
        XCTAssertEqual(try Data(contentsOf: store().backupURL), corrupt)
        try add("Rome", country: "Italy")
    }

    func testInvalidSavedCoordinatesRequireRecovery() throws {
        let id = try add("Paris", coordinate: PodcastAtlasCoordinate(latitude: 48, longitude: 2))
        var state = atlas.saved
        state.places[try state.index(of: id)].coordinate = PodcastAtlasCoordinate(latitude: 200, longitude: 2)
        let data = try JSONEncoder().encode(state)
        try data.write(to: store().fileURL)
        atlas.reload()
        XCTAssertTrue(atlas.loadFailed)
        XCTAssertTrue(atlas.recover())
        XCTAssertEqual(try Data(contentsOf: store().backupURL), data)
    }

    func testFailedSaveDoesNotChangeMemoryOrDiscardDraft() throws {
        try add("Paris")
        XCTAssertTrue(atlas.beginNew(trackID: first.id))
        var draft = try XCTUnwrap(atlas.draft)
        draft.name = "Rome"
        let file = store().fileURL
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        let before = atlas.saved
        let undoCount = atlas.undoStack.count
        XCTAssertFalse(atlas.saveDraft(input(draft)))
        XCTAssertEqual(atlas.saved, before)
        XCTAssertEqual(atlas.undoStack.count, undoCount)
        XCTAssertNotNil(atlas.draft)
        XCTAssertNotNil(atlas.errorText)
    }

    func testDeletingPlaceClearsUnavailableFiltersAndLauncherFindsAtlas() throws {
        let id = try add("Paris")
        atlas.filter.region = "Europe"
        atlas.filter.country = "France"
        atlas.filter.episodeID = first.id
        XCTAssertTrue(atlas.delete(id))
        XCTAssertNil(atlas.filter.region)
        XCTAssertNil(atlas.filter.country)
        XCTAssertNil(atlas.filter.episodeID)
        XCTAssertTrue(atlas.undo())
        XCTAssertEqual(atlas.saved.places.count, 1)
        let matches = ToolLauncher.entries.filter { $0.tool == .podcastPlaceAtlas }
        XCTAssertEqual(matches.count, 1)
        XCTAssertEqual(matches.first?.title, "Podcast Place Atlas")
    }
}
