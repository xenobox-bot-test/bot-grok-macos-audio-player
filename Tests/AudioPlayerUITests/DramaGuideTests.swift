import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class DramaGuideTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: DramaGuideModel!

    private var storeURL: URL { directory.appendingPathComponent("drama-guide.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("drama-guide-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tracks = [100.0, 30.0].enumerated().map { index, duration in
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
        model = DramaGuideModel()
        model.attach(StudyFileStore<AudioProjectState<DramaGuideProject>>(fileURL: storeURL))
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
        try XCTUnwrap(model.add(try DramaGuideProject(name: "Test episode", track: tracks[0])))
    }

    private func project() throws -> DramaGuideProject {
        try XCTUnwrap(model.state.selected)
    }

    private struct Cast {
        let alice: DramaCharacter
        let bob: DramaCharacter
        let carol: DramaCharacter
        let scenes: [DramaScene]
    }

    private func populate(_ id: UUID) throws -> Cast {
        let alice = DramaCharacter(name: "Alice", aliases: ["Captain"], role: .main, introducedAt: 0)
        let bob = DramaCharacter(name: "Bob", introducedAt: 10)
        let carol = DramaCharacter(name: "Carol", role: .narrator, introducedAt: 60)
        let scenes = [
            DramaScene(title: "Arrival", start: 10, end: 20, characterIDs: [alice.id, bob.id]),
            DramaScene(title: "Search", start: 18, end: 25, characterIDs: [alice.id]),
            DramaScene(title: "Reveal", start: 60, end: 75, characterIDs: [bob.id, carol.id])
        ]
        XCTAssertTrue(model.edit(id) { project in
            try project.saveCharacter(alice)
            try project.saveCharacter(bob)
            try project.saveCharacter(carol)
            for scene in scenes { try project.saveScene(scene) }
            try project.saveRelationship(DramaRelationship(firstID: alice.id, secondID: bob.id,
                                                           kind: .friend, revealedAt: 12))
            try project.saveRelationship(DramaRelationship(firstID: bob.id, secondID: alice.id,
                                                           kind: .rival, revealedAt: 30))
            try project.saveRelationship(DramaRelationship(firstID: bob.id, secondID: carol.id,
                                                           kind: .family, revealedAt: 65))
        })
        return Cast(alice: alice, bob: bob, carol: carol, scenes: scenes)
    }

    func testSpoilerProtectionRelationshipsAndConnections() throws {
        let id = try create()
        let cast = try populate(id)
        XCTAssertEqual(try project().visibleCharacters.map(\.name), ["Alice"])
        XCTAssertTrue(try project().visibleScenes.isEmpty)

        XCTAssertTrue(model.seek(id, to: 15))
        XCTAssertEqual(try project().visibleCharacters.map(\.name), ["Alice", "Bob"])
        XCTAssertEqual(try project().latestRelationships.map(\.kind), [.friend])
        XCTAssertEqual(try project().screenTime(for: cast.alice.id), 10, accuracy: 0.001)

        XCTAssertTrue(model.seek(id, to: 5))
        XCTAssertEqual(try project().furthestPosition, 15)
        XCTAssertEqual(try project().visibleCharacters.count, 2)

        XCTAssertTrue(model.edit(id) { try $0.setHideSpoilers(false) })
        XCTAssertEqual(try project().screenTime(for: cast.alice.id), 15, accuracy: 0.001)
        XCTAssertEqual(try project().latestRelationships.count, 2)
        XCTAssertEqual(try project().connection(from: cast.alice.id, to: cast.carol.id),
                       [cast.alice.id, cast.bob.id, cast.carol.id])
        XCTAssertEqual(try project().relationshipHistory(between: cast.alice.id, and: cast.bob.id).map(\.kind),
                       [.friend, .rival])
        XCTAssertEqual(try project().search("captain").map(\.id), [cast.alice.id])

        XCTAssertTrue(model.edit(id) { try $0.resetSpoilerProgress() })
        XCTAssertTrue(try project().hideSpoilers)
        XCTAssertEqual(try project().position, 0)
        XCTAssertEqual(try project().furthestPosition, 0)
        XCTAssertEqual(try project().connection(from: cast.alice.id, to: cast.carol.id), [])
    }

    func testCharacterScenePlayback() throws {
        let id = try create()
        let cast = try populate(id)
        XCTAssertTrue(model.edit(id) { try $0.setHideSpoilers(false) })
        XCTAssertTrue(model.edit(id) { try $0.followCharacter(cast.alice.id) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)

        engine.currentTime = 20
        model.check()
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(player.currentTime, 18, accuracy: 0.001)
        XCTAssertEqual(try project().currentSceneID, cast.scenes[1].id)

        XCTAssertFalse(model.seek(id, to: 40))
        for invalid in [-1.0, 100.0, Double.nan, Double.infinity] {
            XCTAssertFalse(model.seek(id, to: invalid))
        }
        engine.currentTime = 25
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)

        XCTAssertTrue(model.edit(id) {
            try $0.followCharacter(cast.bob.id, companion: cast.carol.id)
            $0.setPauseAfterScene(true)
        })
        XCTAssertEqual(try project().queue.map(\.id), [cast.scenes[2].id])
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 60, accuracy: 0.001)
        engine.currentTime = 75
        model.check()
        XCTAssertFalse(model.isActive)

        XCTAssertTrue(model.edit(id) { try $0.followCharacter(cast.bob.id) })
        XCTAssertTrue(model.play(id))
        engine.currentTime = 20
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().currentSceneID, cast.scenes[2].id)

        XCTAssertTrue(model.edit(id) { try $0.showFullEpisode(from: 90) })
        XCTAssertTrue(model.play(id))
        engine.currentTime = 100
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)
    }

    func testMergingDeletingAndValidation() throws {
        let id = try create()
        let cast = try populate(id)
        let before = try project()
        XCTAssertFalse(model.edit(id) { try $0.saveCharacter(DramaCharacter(name: "captain")) })
        XCTAssertFalse(model.edit(id) { try $0.saveCharacter(DramaCharacter(name: "Bad;Name")) })
        XCTAssertFalse(model.edit(id) {
            try $0.saveScene(DramaScene(title: "Too early", start: 0, end: 5, characterIDs: [cast.bob.id]))
        })
        XCTAssertFalse(model.edit(id) {
            try $0.saveScene(DramaScene(title: "Empty", start: 0, end: 5, characterIDs: []))
        })
        XCTAssertFalse(model.edit(id) {
            try $0.saveRelationship(DramaRelationship(firstID: cast.alice.id, secondID: cast.alice.id,
                                                      kind: .friend, revealedAt: 1))
        })
        XCTAssertFalse(model.edit(id) { try $0.mergeCharacter(cast.alice.id, into: cast.alice.id) })
        XCTAssertEqual(try project(), before)

        XCTAssertTrue(model.edit(id) { try $0.mergeCharacter(cast.carol.id, into: cast.alice.id) })
        let merged = try project()
        XCTAssertEqual(merged.characters.map(\.name), ["Alice", "Bob"])
        XCTAssertEqual(merged.character(cast.alice.id)?.aliases, ["Captain", "Carol"])
        XCTAssertEqual(merged.scenes[2].characterIDs, [cast.bob.id, cast.alice.id])
        XCTAssertTrue(merged.relationships.contains {
            $0.connects(cast.bob.id, cast.alice.id) && $0.kind == .family
        })

        XCTAssertTrue(model.edit(id) { try $0.removeCharacter(cast.alice.id) })
        XCTAssertEqual(try project().scenes.map(\.title), ["Arrival", "Reveal"])
        XCTAssertTrue(try project().relationships.isEmpty)
        model.undo()
        XCTAssertEqual(try project().characters.count, 2)
    }

    func testReplacingAudioAndEmptyCharacterPlayback() throws {
        let id = try create()
        let cast = try populate(id)
        let short = tracks[1]
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: short, removeOutOfRange: false) })
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: short, removeOutOfRange: true) })
        XCTAssertEqual(try project().characters.map(\.id), [cast.alice.id, cast.bob.id])
        XCTAssertEqual(try project().scenes.count, 2)
        XCTAssertEqual(try project().relationships.map(\.kind), [.friend, .rival])

        let lonely = DramaCharacter(name: "Daniel", introducedAt: 0)
        XCTAssertTrue(model.edit(id) {
            try $0.saveCharacter(lonely)
            try $0.followCharacter(lonely.id)
        })
        XCTAssertFalse(model.play(id))
        XCTAssertNotNil(model.errorText)
    }

    func testImportAndExport() throws {
        let id = try create()
        let text = """
        character | Alice | 0 | main | Captain
        character | Bob | 10 | supporting |
        scene | Meeting | 10 - 20 | | Captain; Bob
        relationship | 15 | Alice; Bob | friend | Met at the harbor

        """
        XCTAssertTrue(model.edit(id) { try $0.importText(Data(text.utf8), replacing: true) })
        XCTAssertEqual(try project().characters.map(\.name), ["Alice", "Bob"])
        XCTAssertEqual(try project().scenes.count, 1)
        XCTAssertEqual(try project().relationships.first?.note, "Met at the harbor")

        let hidden = String(decoding: try project().markdownData(), as: UTF8.self)
        XCTAssertTrue(hidden.contains("Alice"))
        XCTAssertFalse(hidden.contains("Bob"))

        let json = try project().documentData()
        let parsed = try project().parseText(String(decoding: try project().textData(), as: UTF8.self))
        XCTAssertEqual(parsed.characters.map(\.name), ["Alice", "Bob"])
        XCTAssertEqual(parsed.scenes.map(\.start), [10])
        XCTAssertEqual(parsed.relationships.map(\.kind), [.friend])

        XCTAssertTrue(model.edit(id) { try $0.importDocument(json, replacing: false) })
        XCTAssertEqual(try project().characters.count, 2)
        XCTAssertEqual(try project().scenes.count, 2)

        let before = try project()
        var document = try JSONDecoder().decode(DramaGuideDocument.self, from: json)
        document.version = 2
        let future = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(future, replacing: true) })
        XCTAssertFalse(model.edit(id) {
            try $0.importText(Data("character | Alice | 0 | main |\nscene | Missing | 1 - 2 | | Nobody".utf8),
                              replacing: true)
        })
        XCTAssertFalse(model.edit(id) {
            try $0.importText(Data("character | Alice | 101 | main |".utf8), replacing: true)
        })
        XCTAssertFalse(model.edit(id) { try $0.importText(Data([0xFF]), replacing: false) })
        XCTAssertEqual(try project(), before)
        XCTAssertFalse(model.export(id, to: storeURL) { try $0.documentData() })

        XCTAssertTrue(model.edit(id) { try $0.setHideSpoilers(false) })
        XCTAssertTrue(String(decoding: try project().markdownData(), as: UTF8.self).contains("Bob"))
    }

    func testRecoveryPersistenceAndMutualExclusion() throws {
        let id = try create()
        let otherModel = player.contentWarnings
        otherModel.connect(player: player)
        let other = try XCTUnwrap(otherModel.add(try ContentWarningProject(name: "Warnings", track: tracks[1])))
        XCTAssertTrue(model.play(id))
        engine.currentTime = 3
        model.check()
        XCTAssertTrue(otherModel.play(other))
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().position, 3, accuracy: 0.001)

        XCTAssertTrue(model.play(id))
        XCTAssertFalse(otherModel.isActive)
        model.togglePause()
        XCTAssertTrue(model.isActive)
        XCTAssertFalse(model.isPlaying)
        model.togglePause()
        XCTAssertTrue(model.isPlaying)
        model.stop()

        let restored = DramaGuideModel()
        restored.attach(StudyFileStore<AudioProjectState<DramaGuideProject>>(fileURL: storeURL))
        XCTAssertEqual(restored.state, model.state)

        try FileManager.default.removeItem(at: tracks[0].url)
        XCTAssertFalse(model.play(id))
        XCTAssertNotNil(model.errorText)
        try Data([1, 2, 3]).write(to: tracks[0].url)

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: storeURL)) as? [String: Any])
        var projects = try XCTUnwrap(object["projects"] as? [Any])
        projects.append(projects[0])
        projects.append(["damaged": true])
        object["projects"] = projects
        let partial = try JSONSerialization.data(withJSONObject: object)
        try partial.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.play(id))
        XCTAssertFalse(model.edit(id) { $0.name = "Blocked" })
        XCTAssertTrue(model.salvageUnreadableData())
        XCTAssertEqual(model.state.projects.map(\.id), [id])
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), partial)

        let broken = Data("broken".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.salvageUnreadableData())
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertTrue(model.state.projects.isEmpty)
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), broken)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attachedID = try XCTUnwrap(player.dramaGuides.add(
            try DramaGuideProject(name: "Attached", track: tracks[1])
        ))
        let saved = try StudyFileStore<AudioProjectState<DramaGuideProject>>(
            fileURL: directory.appendingPathComponent("chapters-drama-guide.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attachedID)
    }

    func testHidingSpoilersClearsHiddenCharacterAndCompanion() throws {
        let id = try create()
        let cast = try populate(id)
        let hiddenCharacter = DramaCharacter(name: "Hidden", introducedAt: 80)
        XCTAssertTrue(model.edit(id) { try $0.saveCharacter(hiddenCharacter) })
        XCTAssertTrue(model.seek(id, to: 15))
        XCTAssertTrue(model.edit(id) {
            try $0.setHideSpoilers(false)
            try $0.followCharacter(hiddenCharacter.id)
        })
        XCTAssertEqual(try project().selectedCharacterID, hiddenCharacter.id)
        XCTAssertTrue(model.edit(id) { try $0.setHideSpoilers(true) })
        XCTAssertEqual(try project().mode, .fullEpisode)
        XCTAssertNil(try project().selectedCharacterID)
        XCTAssertNil(try project().companionID)
        XCTAssertNil(try project().currentSceneID)

        XCTAssertTrue(model.edit(id) {
            try $0.setHideSpoilers(false)
            try $0.followCharacter(cast.bob.id, companion: hiddenCharacter.id)
        })
        XCTAssertEqual(try project().companionID, hiddenCharacter.id)
        XCTAssertTrue(model.edit(id) { try $0.setHideSpoilers(true) })
        XCTAssertEqual(try project().mode, .characterScenes)
        XCTAssertEqual(try project().selectedCharacterID, cast.bob.id)
        XCTAssertNil(try project().companionID)
        XCTAssertEqual(try project().currentSceneID, cast.scenes[0].id)
        XCTAssertNoThrow(try project().validate())

        model.reload()
        XCTAssertEqual(try project().selectedCharacterID, cast.bob.id)
        XCTAssertNil(try project().companionID)

        var later = cast.bob
        later.introducedAt = 30
        let changed = later
        XCTAssertFalse(model.edit(id) { try $0.saveCharacter(changed) })

        let solo = DramaCharacter(name: "Solo", introducedAt: 0)
        XCTAssertTrue(model.edit(id) {
            try $0.saveCharacter(solo)
            try $0.followCharacter(solo.id)
        })
        var moved = solo
        moved.introducedAt = 50
        let hidden = moved
        XCTAssertTrue(model.edit(id) { try $0.saveCharacter(hidden) })
        XCTAssertEqual(try project().mode, .fullEpisode)
        XCTAssertNil(try project().selectedCharacterID)
    }
}
