import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ListeningClubTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: ListeningClubModel!

    private var storeURL: URL { directory.appendingPathComponent("clubs.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("listening-clubs-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tracks = [100.0, 80.0, 120.0].enumerated().map { index, duration in
            AudioTrack(url: directory.appendingPathComponent("\(index).mp3"),
                       title: "Episode \(index + 1)", duration: duration, kind: .podcast)
        }
        for track in tracks { try Data([1, 2, 3]).write(to: track.url) }
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: tracks,
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine)
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = ListeningClubModel()
        model.attach(StudyFileStore<ListeningClubState>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func create() throws -> UUID {
        let id = try XCTUnwrap(model.create(name: "Friday Podcasts", firstMember: "Alex"))
        XCTAssertTrue(model.edit(id) { try $0.addMember("Sam") })
        for track in tracks.prefix(2) {
            XCTAssertTrue(model.nominate(track.id, in: id))
        }
        return id
    }

    private func club() throws -> ListeningClub {
        try XCTUnwrap(model.state.selected)
    }

    func testVotingSelectionAndArchive() throws {
        let id = try create()
        var value = try club()
        let first = value.episodes[0].id
        let second = value.episodes[1].id
        XCTAssertEqual(value.rankedNominations.map(\.id), [first, second])
        try value.toggleVote(second)
        value.activeMemberID = value.members[1].id
        try value.toggleVote(second)
        XCTAssertEqual(value.rankedNominations.first?.id, second)
        XCTAssertEqual(try value.chooseNextEpisode(), second)
        XCTAssertEqual(value.currentEpisode?.id, second)
        XCTAssertThrowsError(try value.toggleVote(second))
        try value.chooseNextEpisode(first)
        XCTAssertTrue(value.episode(second)?.archived ?? false)
        try value.restoreEpisode(second)
        XCTAssertTrue(value.rankedNominations.contains(where: { $0.id == second }))
        XCTAssertNoThrow(try value.validate())
        XCTAssertFalse(model.nominate(tracks[0].id, in: id))
        XCTAssertFalse(model.nominate(UUID(), in: id))
        XCTAssertNil(model.create(name: " ", firstMember: "Alex"))
        XCTAssertNil(model.create(name: "Club", firstMember: ""))
    }

    func testIndependentPlaybackAndPersistence() throws {
        let id = try create()
        let initial = try club()
        let episode = initial.episodes[0].id
        let alex = initial.members[0].id
        let sam = initial.members[1].id

        XCTAssertTrue(model.play(episode, in: id))
        engine.currentTime = 30
        model.check()
        XCTAssertTrue(model.switchMember(sam, in: id))
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(model.play(episode, in: id))
        XCTAssertEqual(player.currentTime, 0, accuracy: 0.001)
        engine.currentTime = 10
        model.check()
        model.stop()

        var value = try club()
        XCTAssertEqual(value.listeningProgress(member: alex, episode: episode)?.position, 30)
        XCTAssertEqual(value.listeningProgress(member: sam, episode: episode)?.position, 10)

        let restored = ListeningClubModel()
        restored.attach(StudyFileStore<ListeningClubState>(fileURL: storeURL))
        restored.connect(player: player)
        XCTAssertEqual(restored.state, model.state)
        XCTAssertFalse(restored.isActive)

        XCTAssertTrue(model.switchMember(alex, in: id))
        XCTAssertTrue(model.play(episode, in: id))
        XCTAssertEqual(player.currentTime, 30, accuracy: 0.001)
        engine.currentTime = 100
        model.check()
        value = try club()
        XCTAssertTrue(value.listeningProgress(member: alex, episode: episode)?.completed ?? false)
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(model.edit(id) { try $0.rate(episode, rating: 4) })
        XCTAssertEqual(try club().averageRating(episode), 4)
        XCTAssertFalse(model.edit(id) { try $0.rate(episode, rating: 6) })
        XCTAssertTrue(model.switchMember(sam, in: id))
        XCTAssertFalse(model.edit(id) { try $0.rate(episode, rating: 3) })
    }

    func testDiscussionSpoilersRepliesAndAuthorship() throws {
        _ = try create()
        var value = try club()
        let episode = value.episodes[0].id
        let alex = value.members[0].id
        let sam = value.members[1].id
        try value.addComment(episode, time: 10, text: "Opening thought")
        try value.addComment(episode, time: 80, text: "Ending revealed")
        let root = value.comments[0].id
        XCTAssertThrowsError(try value.addComment(episode, time: 101, text: "Outside"))
        XCTAssertThrowsError(try value.addComment(episode, time: 5, text: " "))

        value.activeMemberID = sam
        XCTAssertTrue(value.visibleComments(for: episode).isEmpty)
        try value.updateProgress(member: sam, episode: episode, time: 20)
        XCTAssertEqual(value.visibleComments(for: episode).map(\.text), ["Opening thought"])
        XCTAssertEqual(value.visibleComments(for: episode, reveal: true).count, 2)
        XCTAssertFalse(value.report().contains("Ending revealed"))
        XCTAssertThrowsError(try value.editComment(root, text: "Changed"))
        XCTAssertThrowsError(try value.deleteComment(root))

        try value.addComment(episode, time: 20, text: "Agreed", replyTo: root)
        let reply = try XCTUnwrap(value.comments.last)
        XCTAssertEqual(reply.time, 10)
        XCTAssertThrowsError(try value.addComment(episode, time: 20, text: "Nested", replyTo: reply.id))
        value.activeMemberID = alex
        try value.editComment(root, text: "Updated thought")
        try value.deleteComment(root)
        XCTAssertEqual(value.comments.count, 1)
        XCTAssertNoThrow(try value.validate())
    }

    func testSkippingAheadDoesNotRevealLaterDiscussion() throws {
        let id = try create()
        let initial = try club()
        let episode = initial.episodes[0].id
        XCTAssertTrue(model.edit(id) { try $0.addComment(episode, time: 70, text: "Spoiler") })
        XCTAssertTrue(model.switchMember(initial.members[1].id, in: id))
        XCTAssertTrue(model.play(episode, in: id))
        engine.currentTime = 10
        model.check()
        XCTAssertTrue(model.seek(episode, in: id, to: 90))
        engine.currentTime = 95
        model.check()
        XCTAssertTrue(try club().visibleComments(for: episode).isEmpty)
        engine.currentTime = 100
        model.check()
        let sam = initial.members[1].id
        XCTAssertFalse(try club().listeningProgress(member: sam, episode: episode)?.completed ?? true)
        XCTAssertFalse(model.seek(episode, in: id, to: 100))
        XCTAssertFalse(model.seek(episode, in: id, to: -.infinity))
        XCTAssertNoThrow(try club().validate())
    }

    func testMeetingsAndRemovingMembersAndEpisodes() throws {
        _ = try create()
        var value = try club()
        let episode = value.episodes[0].id
        let alex = value.members[0].id
        let sam = value.members[1].id
        var meeting = ListeningClubMeeting(episodeID: episode, date: Date(timeIntervalSince1970: 1_800_000_000),
                                           agenda: "  Discuss the ending  ")
        try value.saveMeeting(meeting)
        XCTAssertEqual(value.meetings[0].agenda, "Discuss the ending")
        try value.toggleAttendance(meeting.id)
        value.activeMemberID = sam
        try value.toggleAttendance(meeting.id)
        try value.toggleVote(episode)
        try value.addComment(episode, time: 0, text: "Hello")
        try value.removeMember(sam)
        XCTAssertEqual(value.activeMemberID, alex)
        XCTAssertTrue(value.comments.isEmpty)
        XCTAssertEqual(value.meetings[0].attendees, [alex])
        XCTAssertTrue(value.episodes[0].voters.isEmpty)
        XCTAssertThrowsError(try value.removeMember(alex))
        XCTAssertThrowsError(try value.addMember(" alex "))
        meeting.episodeID = UUID()
        XCTAssertThrowsError(try value.saveMeeting(meeting))
        try value.removeEpisode(episode)
        XCTAssertTrue(value.meetings.isEmpty)
        XCTAssertNoThrow(try value.validate())
    }

    func testMissingAudioReplacementAndMutualExclusion() throws {
        let id = try create()
        let episode = try club().episodes[0]
        try FileManager.default.removeItem(at: tracks[0].url)
        XCTAssertNotNil(model.unavailableReason(episode))
        XCTAssertFalse(model.play(episode.id, in: id))
        XCTAssertFalse(model.replaceAudio(episode.id, with: tracks[1].id, in: id))
        XCTAssertTrue(model.replaceAudio(episode.id, with: tracks[2].id, in: id))
        XCTAssertTrue(model.play(episode.id, in: id))

        let courses = player.chapterPlaylists.audioCourses
        courses.connect(player: player)
        let course = try XCTUnwrap(courses.create(name: "Course"))
        XCTAssertTrue(courses.addLessons([tracks[2].id], to: course))
        let lesson = try XCTUnwrap(courses.state.selected?.lessons.first)
        XCTAssertTrue(courses.play(lesson.id, in: course))
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(model.play(episode.id, in: id))
        XCTAssertFalse(courses.isActive)
        XCTAssertTrue(player.playFromLibrary(trackID: tracks[1].id))
        XCTAssertFalse(model.isActive)
    }

    func testImportExportUndoAndRecovery() throws {
        let id = try create()
        let output = directory.appendingPathComponent("club.json")
        XCTAssertTrue(model.export(id, to: output, portable: true))
        XCTAssertFalse(model.export(id, to: storeURL, portable: false))
        XCTAssertFalse(model.export(id, to: tracks[0].url, portable: true))
        let imported = try XCTUnwrap(model.importClub(from: output))
        XCTAssertNotEqual(imported, id)
        XCTAssertEqual(model.state.clubs.count, 2)

        let invalid = directory.appendingPathComponent("invalid.json")
        try Data("invalid".utf8).write(to: invalid)
        XCTAssertNil(model.importClub(from: invalid))
        XCTAssertTrue(model.delete(imported))
        model.undo()
        XCTAssertEqual(model.state.clubs.count, 2)

        let corrupt = Data("broken".utf8)
        try corrupt.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertNil(model.create(name: "Blocked", firstMember: "Alex"))
        XCTAssertEqual(try Data(contentsOf: storeURL), corrupt)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), corrupt)

        let blocker = directory.appendingPathComponent("blocker")
        try Data([1]).write(to: blocker)
        let failing = ListeningClubModel()
        failing.attach(StudyFileStore<ListeningClubState>(fileURL: blocker.appendingPathComponent("data.json")))
        XCTAssertNil(failing.create(name: "Cannot Save", firstMember: "Alex"))
        XCTAssertTrue(failing.state.clubs.isEmpty)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = player.chapterPlaylists.listeningClubs
        attached.connect(player: player)
        let attachedID = try XCTUnwrap(attached.create(name: "Attached", firstMember: "Alex"))
        let saved = try StudyFileStore<ListeningClubState>(
            fileURL: directory.appendingPathComponent("chapters-listening-clubs.json")
        ).load()
        XCTAssertEqual(saved?.clubs.first?.id, attachedID)
    }

    func testMainPlayerSeekDoesNotRevealSpoilersOrCompleteEpisode() throws {
        let id = try create()
        let initial = try club()
        let episode = initial.episodes[0].id
        let alex = initial.members[0].id
        let sam = initial.members[1].id
        XCTAssertTrue(model.switchMember(sam, in: id))
        XCTAssertTrue(model.edit(id) { try $0.addComment(episode, time: 70, text: "Spoiler") })
        XCTAssertTrue(model.switchMember(alex, in: id))
        XCTAssertTrue(model.play(episode, in: id))
        engine.currentTime = 10
        model.check()

        XCTAssertTrue(player.controller.seek(to: 80))
        model.togglePause()
        model.togglePause()
        var progress = try XCTUnwrap(try club().listeningProgress(member: alex, episode: episode))
        XCTAssertEqual(progress.position, 80, accuracy: 0.001)
        XCTAssertEqual(progress.furthest, 10, accuracy: 0.001)
        XCTAssertTrue(try club().visibleComments(for: episode).isEmpty)

        XCTAssertTrue(player.controller.seek(to: 5))
        model.check()
        engine.currentTime = 15
        model.check()
        progress = try XCTUnwrap(try club().listeningProgress(member: alex, episode: episode))
        XCTAssertEqual(progress.furthest, 15, accuracy: 0.001)

        XCTAssertTrue(player.controller.seek(to: 99))
        player.controller.trackDidFinish()
        model.check()
        progress = try XCTUnwrap(try club().listeningProgress(member: alex, episode: episode))
        XCTAssertFalse(progress.completed)
        XCTAssertEqual(progress.furthest, 15, accuracy: 0.001)
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try StudyFileStore<ListeningClubState>(fileURL: storeURL).load(), model.state)
    }
}
