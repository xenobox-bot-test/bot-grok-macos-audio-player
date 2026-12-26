import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelGuestDirectoryTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() async throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    private func makeModel(tracks: [AudioTrack], store: (any LibraryStore)? = nil) -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(
            library: tracks,
            controller: controller,
            libraryStore: store ?? InMemoryLibraryStore(tracks: tracks)
        )
    }

    func testSuggestionAcceptQueuePlaybackAndPersistence() throws {
        let storeURL = tempDir.appendingPathComponent("library.json")
        let u1 = tempDir.appendingPathComponent("ep1.mp3")
        let u2 = tempDir.appendingPathComponent("ep2.mp3")
        try Data(repeating: 1, count: 64).write(to: u1)
        try Data(repeating: 2, count: 64).write(to: u2)

        let t1 = AudioTrack(url: u1, title: "Building Apps with Maya Lin", album: "Dev Pod", duration: 1200, kind: .podcast)
        let t2 = AudioTrack(url: u2, title: "Guest: Maya Lin - Launch Day", album: "Founder Radio", duration: 1500, kind: .podcast)

        let fileStore = FileLibraryStore(fileURL: storeURL)
        let model = makeModel(tracks: [t1, t2], store: fileStore)
        model.presentGuestDirectory()

        XCTAssertTrue(model.isGuestDirectoryPresented)
        XCTAssertEqual(model.guestDirectorySuggestions.count, 1)
        let suggestion = try XCTUnwrap(model.guestDirectorySuggestions.first)
        XCTAssertEqual(suggestion.personName, "Maya Lin")

        let accepted = try XCTUnwrap(model.acceptGuestSuggestion(suggestion))
        XCTAssertEqual(accepted.appearances.count, 2)
        XCTAssertEqual(model.guestDirectoryButtonTitle, "Guests (1)")

        let queued = model.queueAppearancesForGuest(profileID: accepted.id, unplayedOnly: true)
        XCTAssertEqual(queued, 2)

        XCTAssertTrue(model.playNextUnplayedForGuest(profileID: accepted.id))
        XCTAssertEqual(model.currentTrack?.id, t1.id)

        let md = model.copyGuestDirectoryMarkdown()
        XCTAssertTrue(md.contains("Maya Lin"))

        let reloaded = FileLibraryStore(fileURL: storeURL).loadGuestDirectoryPreferences()
        XCTAssertEqual(reloaded.profiles.count, 1)
        XCTAssertEqual(reloaded.profiles[0].appearances.count, 2)
    }

    func testValidationErrorsAndCorruptStoreGuard() throws {
        let corruptURL = tempDir.appendingPathComponent("corrupt.json")
        try Data("corrupt".utf8).write(to: corruptURL)
        let corruptStore = FileLibraryStore(fileURL: corruptURL)
        _ = corruptStore.loadLibrary()
        XCTAssertNotNil(corruptStore.corruptionBackupURL)

        let model = makeModel(tracks: [], store: corruptStore)
        XCTAssertNil(model.createGuestProfile(name: " "))
        XCTAssertNotNil(model.guestDirectoryErrorText)

        XCTAssertFalse(model.playNextUnplayedForGuest(profileID: UUID()))
        XCTAssertNotNil(model.guestDirectoryErrorText)

        XCTAssertNotNil(model.createGuestProfile(name: "Chris Lee"))
        XCTAssertTrue(corruptStore.loadGuestDirectoryPreferences().profiles.isEmpty)
    }
}
