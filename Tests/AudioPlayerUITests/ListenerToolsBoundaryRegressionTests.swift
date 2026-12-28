import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ListenerToolsBoundaryRegressionTests: XCTestCase {
    private var directory: URL!
    private var track: AudioTrack!
    private var player: PlayerViewModel!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("listener-boundary-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        track = AudioTrack(url: directory.appendingPathComponent("episode.mp3"),
                           title: "Episode", duration: 100, kind: .podcast)
        try Data([1, 2, 3]).write(to: track.url)
        player = PlayerViewModel(
            library: [track],
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil),
                                           engine: StubAudioEngine())
        )
        player.chapterPlaylists.automaticMonitoring = false
    }

    override func tearDown() async throws {
        player.chapterPlaylists.stop()
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func verifyShortSegment<Project: AudioProject>(
        _ project: Project,
        segments: (Project) -> [AudioToolSegment],
        export: (Project) throws -> Data,
        importData: (inout Project, Data, Bool) throws -> Void,
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let label = Project.kindName
        var value = project
        try value.preparePlayback()
        let playable = segments(value)
        XCTAssertEqual(playable.count, 1, label, file: file, line: line)
        let segment = try XCTUnwrap(playable.first, label, file: file, line: line)
        XCTAssertEqual(segment.start, 0.2, accuracy: 0.0000001, label, file: file, line: line)
        XCTAssertEqual(segment.end, 0.3, accuracy: 0.0000001, label, file: file, line: line)
        XCTAssertNoThrow(try segment.validate(), label, file: file, line: line)

        let url = directory.appendingPathComponent("\(UUID().uuidString).json")
        let store = StudyFileStore<AudioProjectState<Project>>(fileURL: url)
        let model = AudioProjectModel<Project>()
        model.attach(store)
        model.connect(player: player)
        defer { model.stop() }
        let id = try XCTUnwrap(model.add(value), label, file: file, line: line)
        XCTAssertTrue(model.play(id), label + ": " + (model.errorText ?? ""), file: file, line: line)
        model.stop()

        let exported = try export(value)
        var unsupported = try XCTUnwrap(JSONSerialization.jsonObject(with: exported) as? [String: Any])
        unsupported["version"] = 999
        let unsupportedData = try JSONSerialization.data(withJSONObject: unsupported)
        var wrongFormat = try XCTUnwrap(JSONSerialization.jsonObject(with: exported) as? [String: Any])
        wrongFormat["format"] = "another-format"
        let wrongFormatData = try JSONSerialization.data(withJSONObject: wrongFormat)

        let before = model.state
        for invalid in [Data(), Data("{".utf8), Data("null".utf8), unsupportedData, wrongFormatData] {
            for replacing in [false, true] {
                XCTAssertFalse(model.edit(id) { try importData(&$0, invalid, replacing) },
                               label, file: file, line: line)
                XCTAssertEqual(model.state, before, label, file: file, line: line)
            }
        }
        XCTAssertTrue(model.edit(id) { try importData(&$0, exported, true) },
                      label + ": " + (model.errorText ?? ""), file: file, line: line)

        let saved = try XCTUnwrap(model.project(id))
        var invalidProject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as? [String: Any]
        )
        invalidProject["id"] = UUID().uuidString
        var timeline = try XCTUnwrap(invalidProject["timeline"] as? [String: Any])
        timeline["position"] = -1
        invalidProject["timeline"] = timeline

        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        )
        var projects = try XCTUnwrap(object["projects"] as? [Any])
        projects.append(invalidProject)
        object["projects"] = projects
        object["selectedID"] = invalidProject["id"]
        let damaged = try JSONSerialization.data(withJSONObject: object)
        try damaged.write(to: url)

        model.reload()
        XCTAssertTrue(model.loadFailed, label, file: file, line: line)
        let exportURL = directory.appendingPathComponent("export-\(UUID().uuidString).json")
        XCTAssertFalse(model.export(id, to: exportURL, data: export), label, file: file, line: line)
        XCTAssertFalse(FileManager.default.fileExists(atPath: exportURL.path), label, file: file, line: line)
        XCTAssertEqual(try Data(contentsOf: url), damaged, label, file: file, line: line)

        XCTAssertTrue(model.salvageUnreadableData(), label, file: file, line: line)
        XCTAssertEqual(model.state.projects, [saved], label, file: file, line: line)
        XCTAssertEqual(model.state.selectedID, id, label, file: file, line: line)
        XCTAssertEqual(try Data(contentsOf: store.backupURL), damaged, label, file: file, line: line)
        XCTAssertEqual(try store.load(), model.state, label, file: file, line: line)
    }

    func testMinimumLengthEntriesTransfersAndRecoveryAcrossTools() throws {
        var hunt = try ListeningScavengerHuntProject(name: "Hunt", track: track)
        let target = ListeningHuntTarget(title: "Click")
        try hunt.save(target)
        try hunt.discover(target.id, discovery: ListeningHuntDiscovery(start: 0.2, end: 0.3))
        try hunt.setMode(.discoveries)
        try verifyShortSegment(hunt, segments: { $0.playbackSegments },
                               export: { try $0.documentData() },
                               importData: { try $0.importDocument($1, replacing: $2) })

        var oral = try OralHistoryProject(name: "Oral", track: track)
        try oral.save(OralHistoryTestimony(title: "Memory", narrator: "Anna", start: 0.2, end: 0.3,
                                           consent: .publicNamed))
        try oral.configure(mode: .shared, releaseYear: 2026, narrator: nil)
        try verifyShortSegment(oral, segments: { $0.playbackSegments },
                               export: { try $0.documentData() },
                               importData: { try $0.importDocument($1, replacing: $2) })

        var dubbing = try PodcastDubbingProject(name: "Dubbing", track: track)
        try dubbing.save(PodcastDubbingLine(character: "Host", start: 0.2, end: 0.3, original: "Hi"))
        try verifyShortSegment(dubbing, segments: { $0.playbackSegments },
                               export: { try $0.documentData() },
                               importData: { try $0.importDocument($1, replacing: $2) })
        try dubbing.configure(mode: .script, character: nil, maximumWordsPerMinute: 160,
                              tolerance: 1, pauseAfterLine: false)
        XCTAssertEqual(dubbing.playbackSegments.count, 1)

        var mystery = try AudioMysteryProject(name: "Mystery", track: track)
        try mystery.save(MysteryClue(title: "Click", start: 0.2, end: 0.3))
        try verifyShortSegment(mystery, segments: { $0.playbackSegments },
                               export: { try $0.documentData() },
                               importData: { try $0.importDocument($1, replacing: $2) })

        var rights = try PodcastRightsProject(name: "Rights", track: track, releaseDay: "2026-12-28")
        try rights.save(PodcastRightsAsset(title: "Sound", start: 0.2, end: 0.3))
        try rights.setMode(.blocked)
        try verifyShortSegment(rights, segments: { $0.playbackSegments },
                               export: { try $0.documentData() },
                               importData: { try $0.importDocument($1, replacing: $2) })
        try rights.setMode(.clearedEpisode)
        XCTAssertEqual(rights.playbackSegments.map { $0.start }, [0, 0.3])
        XCTAssertEqual(rights.playbackSegments.map { $0.end }, [0.2, 100])

        var field = try FieldRecordingProject(name: "Field", track: track)
        try field.save(FieldObservation(description: "Click", start: 0.2, end: 0.3))
        try verifyShortSegment(field, segments: { $0.playbackSegments },
                               export: { try $0.documentData() },
                               importData: { try $0.importDocument($1, replacing: $2) })

        var foley = try FoleyProject(name: "Foley", track: track)
        try foley.save(FoleyCue(title: "Click", start: 0.2, end: 0.3))
        try verifyShortSegment(foley, segments: { $0.playbackSegments },
                               export: { try $0.documentData() },
                               importData: { try $0.importDocument($1, replacing: $2) })

        var sports = try SportsMatchProject(name: "Sports", track: track)
        try sports.save(SportsMatchEvent(title: "Goal", start: 0.2, end: 0.3))
        try verifyShortSegment(sports, segments: { $0.playbackSegments },
                               export: { try $0.documentData() },
                               importData: { try $0.importDocument($1, replacing: $2) })

        var auction = try AudioAuctionProject(name: "Auction", track: track)
        try auction.save(AuctionLot(title: "Click", start: 0.2, end: 0.3))
        try verifyShortSegment(auction, segments: { $0.playbackSegments },
                               export: { try $0.documentData() },
                               importData: { try $0.importDocument($1, replacing: $2) })

        var escape = try AudioEscapeRoomProject(name: "Escape", track: track)
        try escape.save(EscapePuzzle(title: "Lock", start: 0.2, end: 0.3,
                                     question: "What did you hear?", answer: "Click"))
        try verifyShortSegment(escape, segments: { $0.playbackSegments },
                               export: { try $0.documentData() },
                               importData: { try $0.importDocument($1, replacing: $2) })

        var museum = try AudioMuseumProject(name: "Museum", track: track)
        try museum.save(MuseumExhibit(title: "Exhibit", start: 0.2, end: 0.3))
        try museum.setMode(.all)
        try verifyShortSegment(museum, segments: { $0.playbackSegments },
                               export: { try $0.documentData() },
                               importData: { try $0.importDocument($1, replacing: $2) })

        var family = try AudioFamilyTreeProject(name: "Family", track: track)
        try family.save(FamilyTreePerson(name: "Henry", start: 0.2, end: 0.3, deathYear: 1970))
        try verifyShortSegment(family, segments: { $0.playbackSegments },
                               export: { try $0.documentData() },
                               importData: { try $0.importDocument($1, replacing: $2) })

        let audio = AudioToolSegment(track: track)
        XCTAssertThrowsError(try ListenerEntryValidation.range(start: 0.2, end: 0.29, audio: audio))
        XCTAssertTrue(ListenerTimelinePlayback.merged(
            audio: audio, ranges: [ListenerTimeRange(0.2, 0.29)]
        ).isEmpty)
        var tooShort = audio
        tooShort.start = 0.2
        tooShort.end = 0.29
        XCTAssertThrowsError(try tooShort.validate())
    }

    func testOralHistoryExportKeepsRecordingOrderAndImportLimit() throws {
        var archive = try OralHistoryProject(name: "Archive", track: track)
        try archive.save(OralHistoryTestimony(title: "Long", narrator: "Anna", start: 0, end: 20,
                                              consent: .publicNamed))
        try archive.save(OralHistoryTestimony(title: "Middle", narrator: "Ben", start: 2, end: 3,
                                              consent: .publicNamed))
        try archive.save(OralHistoryTestimony(title: "Private", narrator: "Ben", start: 5, end: 6,
                                              consent: .privateOnly))
        let document = try JSONDecoder().decode(OralHistoryDocument.self, from: archive.documentData())
        XCTAssertEqual(document.testimonies.map { $0.start }, [0, 2, 6])
        XCTAssertEqual(document.testimonies.map { $0.end }, [5, 3, 20])
        XCTAssertEqual(Set(document.testimonies.map { $0.id }).count, 3)

        var large = try OralHistoryProject(name: "Large", track: track)
        try large.save(OralHistoryTestimony(title: "Long", narrator: "Anna", start: 0, end: 100,
                                            consent: .publicNamed))
        for index in 0..<100 {
            let start = Double(index) * 0.5 + 1
            try large.save(OralHistoryTestimony(title: "Private \(index)", narrator: "Ben",
                                                start: start, end: start + 0.2, consent: .privateOnly))
        }
        XCTAssertNoThrow(try large.validate())
        XCTAssertNoThrow(try large.documentData())

        var overflowing = try OralHistoryProject(name: "Overflow", track: track)
        try overflowing.save(OralHistoryTestimony(title: "First", narrator: "Anna", start: 0, end: 100,
                                                  consent: .publicNamed))
        try overflowing.save(OralHistoryTestimony(title: "Second", narrator: "Anna", start: 0, end: 100,
                                                  consent: .publicNamed))
        for index in 0..<100 {
            let start = Double(index) * 0.5 + 1
            try overflowing.save(OralHistoryTestimony(title: "Private \(index)", narrator: "Ben",
                                                      start: start, end: start + 0.2,
                                                      consent: .privateOnly))
        }
        XCTAssertThrowsError(try overflowing.documentData())
        XCTAssertFalse(overflowing.csvData().isEmpty)
    }

    func testFamilyTreeFiltersAfterRemovingPeople() throws {
        var family = try AudioFamilyTreeProject(name: "Family", track: track)
        let parent = FamilyTreePerson(name: "Henry", start: 0, end: 10, deathYear: 1970)
        let child = FamilyTreePerson(name: "James", start: 60, end: 70, deathYear: 2000,
                                     parentIDs: [parent.id])
        try family.save(parent)
        try family.save(child)
        try family.configure(mode: .generation, focusID: child.id, generation: 2)
        try family.remove(child.id)
        XCTAssertEqual(family.generationFilter, 1)
        XCTAssertEqual(family.visiblePeople.map { $0.id }, [parent.id])

        try family.configure(mode: .descendants, focusID: parent.id, generation: 1)
        try family.remove(parent.id)
        XCTAssertNil(family.focusID)
        XCTAssertEqual(family.mode, .all)
        XCTAssertTrue(family.playbackSegments.isEmpty)
        try family.save(parent)
        XCTAssertEqual(family.visiblePeople.map { $0.id }, [parent.id])

        try family.save(child)
        try family.configure(mode: .generation, focusID: child.id, generation: 2)
        let shorter = AudioTrack(url: directory.appendingPathComponent("short.mp3"),
                                 title: "Short", duration: 30, kind: .podcast)
        try family.replaceAudio(with: shorter, removeOutOfRange: true)
        XCTAssertEqual(family.generationFilter, 1)
        XCTAssertEqual(family.focusID, parent.id)
        XCTAssertEqual(family.visiblePeople.map { $0.id }, [parent.id])
    }

    func testRightsPlaybackStartsAfterOverlappingBlockedAudio() throws {
        var rights = try PodcastRightsProject(name: "Rights", track: track, releaseDay: "2026-12-28")
        let cleared = PodcastRightsAsset(title: "Cleared", start: 10, end: 30, holder: "Owner",
                                         status: .granted)
        let blocked = PodcastRightsAsset(title: "Blocked", start: 5, end: 15)
        let covered = PodcastRightsAsset(title: "Covered", start: 6, end: 8, holder: "Owner",
                                         status: .granted)
        try rights.save(cleared)
        try rights.save(blocked)
        try rights.save(covered)
        XCTAssertEqual(rights.playbackStart(for: cleared), 15)
        try rights.select(cleared.id)
        XCTAssertEqual(rights.position, 15)
        XCTAssertNil(rights.playbackStart(for: covered))
        XCTAssertThrowsError(try rights.select(covered.id))
        XCTAssertEqual(rights.position, 15)
    }

    func testSportsCommentaryDoesNotRemainOverturned() throws {
        var match = try SportsMatchProject(name: "Match", track: track)
        let goal = SportsMatchEvent(title: "Goal", start: 10, end: 20, points: 2)
        try match.save(goal)
        try match.setOverturned(true, for: goal.id)
        var edited = try XCTUnwrap(match.events.first)
        edited.kind = .commentary
        try match.save(edited)
        XCTAssertEqual(match.events.first?.overturned, false)
        XCTAssertEqual(match.events.first?.points, 0)
        XCTAssertEqual(match.homeScore, 0)

        var imported = edited
        imported.points = 0
        imported.overturned = true
        let data = try JSONEncoder().encode(SportsMatchDocument(
            format: "audio-player-sports-match-log", version: 1,
            homeTeam: "Home", awayTeam: "Away", events: [imported]
        ))
        try match.importDocument(data, replacing: true)
        XCTAssertEqual(match.events.first?.overturned, false)
    }

    func testMuseumImportsUnorderedExhibitsAndRejectsInvalidTimes() throws {
        var museum = try AudioMuseumProject(name: "Museum", track: track)
        try museum.save(MuseumExhibit(title: "First", start: 10, end: 20))
        try museum.save(MuseumExhibit(title: "Second", start: 30, end: 40))
        try museum.planTour()
        var document = try JSONDecoder().decode(MuseumDocument.self, from: museum.documentData())
        document.exhibits.reverse()
        var target = try AudioMuseumProject(name: "Target", track: track)
        try target.importDocument(JSONEncoder().encode(document), replacing: true)
        XCTAssertEqual(target.exhibits.map { $0.title }, ["First", "Second"])
        XCTAssertEqual(target.tourExhibits.map { $0.title }, ["First", "Second"])

        let before = target
        document.exhibits[0].start = -1
        let invalid = try JSONEncoder().encode(document)
        XCTAssertThrowsError(try target.importDocument(invalid, replacing: true))
        XCTAssertEqual(target, before)
    }

    func testNewToolsTakeOverPlaybackAndSaveTheirPositions() throws {
        let tools = player.chapterPlaylists
        var field = try FieldRecordingProject(name: "Field", track: track)
        try field.save(FieldObservation(description: "Bird", start: 10, end: 30))
        var foley = try FoleyProject(name: "Foley", track: track)
        try foley.save(FoleyCue(title: "Door", start: 40, end: 60))
        let fieldID = try XCTUnwrap(tools.fieldRecordingJournals.add(field))
        let foleyID = try XCTUnwrap(tools.foleyCueSheets.add(foley))
        tools.fieldRecordingJournals.connect(player: player)
        tools.foleyCueSheets.connect(player: player)
        defer {
            tools.fieldRecordingJournals.stop()
            tools.foleyCueSheets.stop()
        }

        XCTAssertTrue(tools.fieldRecordingJournals.play(fieldID))
        XCTAssertTrue(tools.fieldRecordingJournals.seek(fieldID, to: 15))
        XCTAssertTrue(tools.foleyCueSheets.play(foleyID))
        XCTAssertFalse(tools.fieldRecordingJournals.isActive)
        XCTAssertTrue(tools.foleyCueSheets.isActive)
        XCTAssertEqual(tools.fieldRecordingJournals.project(fieldID)?.position ?? -1, 15, accuracy: 0.001)

        XCTAssertTrue(tools.fieldRecordingJournals.play(fieldID))
        XCTAssertTrue(tools.fieldRecordingJournals.isActive)
        XCTAssertFalse(tools.foleyCueSheets.isActive)
        XCTAssertEqual(player.currentTime, 15, accuracy: 0.001)
    }
}
