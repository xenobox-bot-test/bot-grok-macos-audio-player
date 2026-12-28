import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastCutPlanTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var tracks: [AudioTrack] = []
    private var model: PodcastCutPlanModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-cut-plan.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-cut-plan-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tracks = [100.0, 30.0, 0.0].enumerated().map { index, duration in
            AudioTrack(url: directory.appendingPathComponent("\(index).mp3"),
                       title: "Episode \(index + 1)", duration: duration, kind: .podcast)
        }
        for track in tracks { try Data([1, 2, 3]).write(to: track.url) }
        player = PlayerViewModel(
            library: tracks,
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil),
                                           engine: StubAudioEngine())
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = PodcastCutPlanModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastCutPlanProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func project() throws -> PodcastCutPlanProject {
        try XCTUnwrap(model.state.selected)
    }

    func testEditedTimelineAndTimeMapping() throws {
        var value = try PodcastCutPlanProject(name: "Edit", track: tracks[0])
        let first = PodcastCut(title: " Filler ", start: 10, end: 20, status: .approved)
        let overlap = PodcastCut(title: "Overlap", start: 15, end: 25, status: .approved)
        let ending = PodcastCut(title: "Ending", start: 90, end: 100, status: .approved)
        let proposal = PodcastCut(title: "Proposal", start: 40, end: 50)
        try value.save(ending)
        try value.save(proposal)
        try value.save(first)
        try value.save(overlap)

        XCTAssertEqual(value.cuts.map { $0.id }, [first.id, overlap.id, proposal.id, ending.id])
        XCTAssertEqual(value.cuts.first?.title, "Filler")
        XCTAssertEqual(value.editedTimeline.map { $0.sourceStart }, [0, 25])
        XCTAssertEqual(value.editedTimeline.map { $0.sourceEnd }, [10, 90])
        XCTAssertEqual(value.editedDuration, 75)
        XCTAssertEqual(value.removedDuration, 25)
        XCTAssertEqual(try value.editedTime(for: 18), 10)
        XCTAssertEqual(try value.editedTime(for: 30), 15)
        XCTAssertEqual(try value.editedTime(for: 100), 75)
        XCTAssertEqual(try value.sourceTime(for: 15), 30)
        XCTAssertEqual(try value.sourceTime(for: 75), 90)
        XCTAssertThrowsError(try value.sourceTime(for: 76))
        XCTAssertThrowsError(try value.editedTime(for: .infinity))

        try value.configure(mode: .removed)
        XCTAssertEqual(value.playbackSegments.map { $0.start }, [10, 90])
        XCTAssertNil(value.playbackStart(for: proposal.id))
        try value.select(ending.id)
        XCTAssertEqual(value.position, 90)
        try value.seekEdited(to: 15)
        XCTAssertEqual(value.mode, .edited)
        XCTAssertEqual(value.position, 30)
        XCTAssertThrowsError(try value.seekEdited(to: 75))

        try value.configure(mode: .proposed)
        XCTAssertEqual(value.playbackSegments.map { $0.start }, [40])
        try value.seekEdited(to: 0)
        XCTAssertEqual(value.position, 0)
    }

    func testProtectionSplittingAndMerging() throws {
        var value = try PodcastCutPlanProject(name: "Edit", track: tracks[0])
        let cut = PodcastCut(title: "Digression", start: 10, end: 30, notes: "Keep middle")
        let protection = PodcastProtectedRange(title: "Key point", start: 18, end: 22)
        try value.save(cut)
        try value.protect(protection)
        let before = value
        XCTAssertThrowsError(try value.setStatus(cut.id, .approved))
        XCTAssertEqual(value, before)

        let second = try value.split(cut.id, at: 18)
        let third = try value.split(second, at: 22)
        try value.setStatus(cut.id, .approved)
        try value.setStatus(third, .approved)
        try value.setStatus(second, .rejected)
        XCTAssertEqual(value.editedDuration, 84)
        XCTAssertThrowsError(try value.split(cut.id, at: 10.05))
        XCTAssertThrowsError(try value.protect(PodcastProtectedRange(title: "Conflict", start: 12, end: 14)))

        try value.save(PodcastCut(title: "Adjacent", start: 30, end: 35, status: .approved))
        XCTAssertEqual(try value.mergeConnectedCuts(), 1)
        XCTAssertEqual(value.cuts.count, 3)
        XCTAssertEqual(value.cuts.last?.end, 35)
        XCTAssertTrue(value.cuts.last?.notes.contains("Adjacent") == true)
        XCTAssertEqual(try value.mergeConnectedCuts(), 0)

        var edited = try XCTUnwrap(value.cuts.first)
        edited.status = .rejected
        edited.title = "Renamed"
        try value.save(edited)
        XCTAssertEqual(value.cuts.first?.status, .approved)
        XCTAssertEqual(value.cuts.first?.title, "Renamed")

        try value.unprotect(protection.id)
        XCTAssertThrowsError(try value.unprotect(protection.id))
        try value.setStatus(second, .approved)
        XCTAssertEqual(value.editedDuration, 75)
        try value.remove(second)
        XCTAssertEqual(value.editedDuration, 79)
        XCTAssertThrowsError(try value.remove(second))
    }

    func testSuggestionsValidationAndExport() throws {
        var value = try PodcastCutPlanProject(name: "Edit", track: tracks[0])
        let important = PodcastCut(title: "Important", start: 0, end: 30, importance: 5)
        let small = PodcastCut(title: "Small", start: 35, end: 40, importance: 1)
        let large = PodcastCut(title: "Large, \"quoted\"", start: 50, end: 70, importance: 1)
        let blocked = PodcastCut(title: "Blocked", start: 75, end: 95, importance: 1)
        try value.save(important)
        try value.save(small)
        try value.save(large)
        try value.save(blocked)
        try value.protect(PodcastProtectedRange(title: "Music", start: 80, end: 85))
        XCTAssertThrowsError(try value.applySuggestions())

        try value.setTargetDuration(85)
        XCTAssertEqual(value.suggestedCuts.map { $0.id }, [large.id])
        try value.setTargetDuration(80)
        XCTAssertEqual(value.suggestedCuts.map { $0.id }, [large.id])
        try value.setTargetDuration(70)
        XCTAssertEqual(value.suggestedCuts.map { $0.id }, [large.id, small.id, important.id])
        try value.setTargetDuration(80)
        XCTAssertEqual(try value.applySuggestions(), 1)
        XCTAssertEqual(value.editedDuration, 80)

        let csv = String(decoding: value.csvData(), as: UTF8.self)
        XCTAssertTrue(csv.hasPrefix("type,title,source_start_seconds"))
        XCTAssertTrue(csv.contains("\"Large, \"\"quoted\"\"\""))

        let before = value
        XCTAssertThrowsError(try value.save(PodcastCut(title: "", start: 1, end: 2)))
        XCTAssertThrowsError(try value.save(PodcastCut(title: "Short", start: 1, end: 1.05)))
        XCTAssertThrowsError(try value.save(PodcastCut(title: "Outside", start: 99, end: 101)))
        XCTAssertThrowsError(try value.save(PodcastCut(title: "Importance", start: 1, end: 2, importance: 0)))
        XCTAssertThrowsError(try value.setTargetDuration(0))
        XCTAssertEqual(value, before)

        try value.save(PodcastCut(title: "All remaining start", start: 0, end: 50, status: .approved))
        try value.save(PodcastCut(title: "All remaining end", start: 70, end: 80, status: .approved))
        XCTAssertThrowsError(try value.save(PodcastCut(title: "Conflict", start: 80, end: 100, status: .approved)))
        for range in value.protectedRanges { try value.unprotect(range.id) }
        try value.save(PodcastCut(title: "Rest", start: 80, end: 100, status: .approved))
        XCTAssertTrue(value.editedTimeline.isEmpty)
        XCTAssertThrowsError(try value.preparePlayback())
        XCTAssertThrowsError(try value.sourceTime(for: 0))
    }

    func testTransferReplacementAndPlayback() throws {
        let id = try XCTUnwrap(model.add(try PodcastCutPlanProject(name: "Transfer", track: tracks[0])))
        XCTAssertTrue(model.edit(id) {
            try $0.save(PodcastCut(title: "Early", start: 5, end: 10, status: .approved))
            try $0.save(PodcastCut(title: "Late", start: 50, end: 60, status: .approved))
        })
        let data = try project().documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertEqual(try project().cuts.count, 4)

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data(), replacing: true) })
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["version"] = 2
        let unsupported = try JSONSerialization.data(withJSONObject: object)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[2], removeOutOfRange: true) })
        XCTAssertEqual(model.state, before)

        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().cuts.count, 2)
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().cuts.count, 1)
        XCTAssertEqual(try project().audio.trackID, tracks[1].id)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })

        var value = try project()
        try value.preparePlayback()
        let first = try XCTUnwrap(value.playbackSegments.first)
        XCTAssertEqual(try value.playbackCursor().segment, first)
        value.recordPlayback(first.end)
        let advanced = try value.advancePlayback()
        if value.playbackSegments.count > 1 {
            XCTAssertEqual(advanced, .continuePlaying)
        } else {
            XCTAssertTrue(value.timeline.finished)
        }
        XCTAssertThrowsError(try value.seekPlayback(to: -1))
        XCTAssertThrowsError(try value.seekPlayback(to: .nan))

        XCTAssertTrue(model.play(id))
        model.stop()
        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))
        XCTAssertThrowsError(try PodcastCutPlanProject(name: "Empty", track: tracks[2]))
    }

    func testPersistenceUndoAndCorruptedStoreRecovery() throws {
        let id = try XCTUnwrap(model.add(try PodcastCutPlanProject(name: "Saved", track: tracks[0])))
        XCTAssertTrue(model.edit(id) { try $0.save(PodcastCut(title: "Early", start: 5, end: 10, status: .approved)) })
        let savedState = model.state
        XCTAssertTrue(model.edit(id) { try $0.save(PodcastCut(title: "Late", start: 50, end: 60, status: .approved)) })
        model.undo()
        XCTAssertEqual(model.state, savedState)

        let reloaded = PodcastCutPlanModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastCutPlanProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.save(PodcastCut(title: "Late", start: 50, end: 60, status: .approved)) })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertTrue(model.state.projects.isEmpty)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.podcastCutPlans.add(
            try PodcastCutPlanProject(name: "Attached", track: tracks[0])
        ))
        let saved = try StudyFileStore<AudioProjectState<PodcastCutPlanProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-cut-plan.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)

        let missing = PodcastCutPlanModel()
        missing.attach(StudyFileStore<AudioProjectState<PodcastCutPlanProject>>(
            fileURL: directory.appendingPathComponent("missing.json")
        ))
        XCTAssertFalse(missing.loadFailed)
        XCTAssertTrue(missing.state.projects.isEmpty)
    }

    func testSalvageKeepsReadableProjects() throws {
        let id = try XCTUnwrap(model.add(try PodcastCutPlanProject(name: "Readable", track: tracks[0])))
        XCTAssertTrue(model.edit(id) { try $0.save(PodcastCut(title: "Early", start: 5, end: 10, status: .approved)) })
        var damaged = try project()
        damaged.id = UUID()
        damaged.targetDuration = -1
        let readableData = try JSONEncoder().encode(try project())
        let damagedData = try JSONEncoder().encode(damaged)
        let readableObject = try JSONSerialization.jsonObject(with: readableData)
        let damagedObject = try JSONSerialization.jsonObject(with: damagedData)
        let mixed = try JSONSerialization.data(withJSONObject: [
            "projects": [readableObject, damagedObject],
            "selectedID": damaged.id.uuidString
        ] as [String: Any])
        try mixed.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertTrue(model.salvageUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertEqual(model.state.projects.map { $0.id }, [id])
        XCTAssertEqual(model.state.selectedID, id)
    }
}
