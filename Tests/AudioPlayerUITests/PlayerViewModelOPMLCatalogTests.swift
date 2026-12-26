import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelOPMLCatalogTests: XCTestCase {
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

    func testImportAutoLinkQueueExportAndPersistence() throws {
        let storeURL = tempDir.appendingPathComponent("library.json")
        let ep1 = AudioTrack(url: tempDir.appendingPathComponent("ep1.mp3"), title: "Ep 1", album: "Deep Systems", duration: 1200, kind: .podcast)
        let ep2 = AudioTrack(url: tempDir.appendingPathComponent("ep2.mp3"), title: "Ep 2", album: "Deep Systems", duration: 900, kind: .podcast)

        let fileStore = FileLibraryStore(fileURL: storeURL)
        let model = makeModel(tracks: [ep1, ep2], store: fileStore)
        model.presentOPMLCatalog()
        XCTAssertTrue(model.isOPMLCatalogPresented)

        let xml = """
        <opml version="2.0">
          <body>
            <outline text="Engineering">
              <outline type="rss" text="Deep Systems" xmlUrl="https://deepsystems.example.com/feed.xml" />
            </outline>
          </body>
        </opml>
        """

        let preview = try XCTUnwrap(model.importOPMLCatalog(xml))
        XCTAssertEqual(preview.newEntries.count, 1)
        XCTAssertEqual(model.opmlCatalogButtonTitle, "OPML (1)")

        let entry = try XCTUnwrap(model.opmlCatalogPreferences.entries.first)
        XCTAssertNotNil(entry.linkedShowKey)

        let queued = model.queueUnplayedEpisodesForOPMLEntry(id: entry.id)
        XCTAssertEqual(queued, 2)

        let exported = try XCTUnwrap(model.copyOPMLCatalogXML())
        XCTAssertTrue(exported.contains("Deep Systems"))

        let reloaded = FileLibraryStore(fileURL: storeURL).loadOPMLCatalogPreferences()
        XCTAssertEqual(reloaded.entries.count, 1)
        XCTAssertEqual(reloaded.entries[0].folderName, "Engineering")
    }

    func testInvalidInputAndCorruptStoreGuard() throws {
        let corruptURL = tempDir.appendingPathComponent("corrupt.json")
        try Data("broken".utf8).write(to: corruptURL)
        let corruptStore = FileLibraryStore(fileURL: corruptURL)
        _ = corruptStore.loadLibrary()
        XCTAssertNotNil(corruptStore.corruptionBackupURL)

        let model = makeModel(tracks: [], store: corruptStore)
        XCTAssertNil(model.addOPMLSubscription(title: "Bad", feedURL: "not-a-url"))
        XCTAssertNotNil(model.opmlCatalogErrorText)

        XCTAssertNotNil(model.addOPMLSubscription(title: "Valid Pod", feedURL: "https://valid.example.com/rss"))
        XCTAssertTrue(corruptStore.loadOPMLCatalogPreferences().entries.isEmpty)
    }
}
