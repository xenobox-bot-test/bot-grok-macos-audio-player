import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

final class StubTrackArtworkReader: TrackArtworkReading, @unchecked Sendable {
    var artworkByPath: [String: TrackArtwork] = [:]
    var delayNanoseconds: [String: UInt64] = [:]
    private let lock = NSLock()
    private var calls: [String] = []

    var callCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return calls.count
    }

    func artwork(for audioURL: URL) async -> TrackArtwork? {
        lock.lock()
        calls.append(audioURL.path)
        lock.unlock()
        if let delay = delayNanoseconds[audioURL.path] {
            try? await Task.sleep(nanoseconds: delay)
        }
        return artworkByPath[audioURL.path]
    }
}

@MainActor
final class PlayerViewModelTrackArtworkTests: XCTestCase {
    private let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC")!
    private var reader: StubTrackArtworkReader!
    private var store: InMemoryTrackArtworkPreferencesStore!
    private var episode: AudioTrack!
    private var nextEpisode: AudioTrack!
    private var model: PlayerViewModel!
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("artwork-vm-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        reader = StubTrackArtworkReader()
        store = InMemoryTrackArtworkPreferencesStore()
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", artist: "Host", duration: 600, kind: .podcast)
        nextEpisode = AudioTrack(url: URL(fileURLWithPath: "/lib/next.m4a"), title: "Next", duration: 600, kind: .podcast)
        reader.artworkByPath[episode.url.path] = TrackArtwork(data: png, source: .embedded, format: .png)
        model = makeModel()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: [episode, nextEpisode], currentTrackID: episode.id),
            engine: StubAudioEngine()
        )
        return PlayerViewModel(library: [episode, nextEpisode], controller: controller, artworkPreferencesStore: store, artworkReader: reader)
    }

    func testArtworkIsShownByDefaultAndPlayerBarOffersItForCurrentTrack() {
        XCTAssertTrue(model.showsTrackArtwork)
        XCTAssertTrue(model.showsPlayerBarArtwork)
        XCTAssertNil(model.displayedCurrentTrackArtwork)
        XCTAssertEqual(model.artworkVisibilityMenuTitle, "Hide Artwork")
    }

    func testRefreshLoadsCurrentTrackArtworkAndDescribesItsSource() async {
        await model.refreshCurrentTrackArtwork()
        XCTAssertEqual(model.displayedCurrentTrackArtwork?.source, .embedded)
        XCTAssertEqual(model.currentTrackArtworkSourceText, "Embedded in the audio file")
        XCTAssertEqual(model.currentTrackArtworkDetailText?.hasPrefix("PNG, "), true)
        XCTAssertTrue(model.canSaveCurrentTrackArtwork)
        XCTAssertFalse(model.isCurrentTrackArtworkLoading)
    }

    func testTrackWithoutArtworkReportsThatNoneWasFound() async {
        model.playFromLibrary(trackID: nextEpisode.id)
        await model.refreshCurrentTrackArtwork()
        XCTAssertEqual(model.currentTrack?.id, nextEpisode.id)
        XCTAssertNil(model.displayedCurrentTrackArtwork)
        XCTAssertEqual(model.currentTrackArtworkSourceText, "No artwork found for this track")
        XCTAssertNil(model.currentTrackArtworkDetailText)
        XCTAssertFalse(model.canSaveCurrentTrackArtwork)
    }

    func testArtworkIsCachedPerFileUntilReloaded() async {
        _ = await model.artwork(for: episode)
        _ = await model.artwork(for: episode)
        await model.refreshCurrentTrackArtwork()
        XCTAssertEqual(reader.callCount, 1)
        let revision = model.artworkCacheRevision
        await model.reloadArtwork()
        XCTAssertEqual(reader.callCount, 2)
        XCTAssertGreaterThan(model.artworkCacheRevision, revision)
    }

    func testReloadPicksUpArtworkAddedNextToTheFile() async {
        await model.refreshCurrentTrackArtwork()
        reader.artworkByPath[episode.url.path] = TrackArtwork(data: png, source: .sidecar, format: .png, sidecarFileName: "cover.png")
        XCTAssertEqual(model.displayedCurrentTrackArtwork?.source, .embedded)
        await model.reloadArtwork()
        XCTAssertEqual(model.currentTrackArtworkSourceText, "Image file next to the audio: cover.png")
    }

    func testStaleLoadForPreviousTrackDoesNotReplaceNewTrackArtwork() async {
        reader.delayNanoseconds[episode.url.path] = 300_000_000
        reader.artworkByPath[nextEpisode.url.path] = TrackArtwork(data: png, source: .sidecar, format: .png, sidecarFileName: "next.png")
        let slow = Task { await model.refreshCurrentTrackArtwork() }
        try? await Task.sleep(nanoseconds: 50_000_000)
        model.playFromLibrary(trackID: nextEpisode.id)
        await model.refreshCurrentTrackArtwork()
        await slow.value
        XCTAssertEqual(model.currentTrack?.id, nextEpisode.id)
        XCTAssertEqual(model.displayedCurrentTrackArtwork?.sidecarFileName, "next.png")
    }

    func testHidingArtworkSavesChoiceAndHidesPlayerBarAndRows() async {
        await model.refreshCurrentTrackArtwork()
        model.presentArtworkDetail()
        XCTAssertTrue(model.isArtworkDetailPresented)
        model.toggleShowsTrackArtwork()
        XCTAssertFalse(model.showsTrackArtwork)
        XCTAssertFalse(model.showsPlayerBarArtwork)
        XCTAssertFalse(model.isArtworkDetailPresented)
        XCTAssertNil(model.displayedCurrentTrackArtwork)
        XCTAssertEqual(model.artworkVisibilityMenuTitle, "Show Artwork")
        XCTAssertFalse(store.loadArtworkPreferences().showsArtwork)
        XCTAssertEqual(store.saveCount, 1)
        let restored = makeModel()
        XCTAssertFalse(restored.showsTrackArtwork)
        restored.setShowsTrackArtwork(true)
        XCTAssertTrue(restored.showsTrackArtwork)
        XCTAssertTrue(store.loadArtworkPreferences().showsArtwork)
    }

    func testSettingSameVisibilityDoesNotSaveAgain() {
        model.setShowsTrackArtwork(true)
        XCTAssertEqual(store.saveCount, 0)
    }

    func testDetailPresentationRequiresVisibleArtworkArea() {
        model.setShowsTrackArtwork(false)
        model.presentArtworkDetail()
        XCTAssertFalse(model.isArtworkDetailPresented)
    }

    func testSavingArtworkWritesImageAndReportsFileName() async {
        await model.refreshCurrentTrackArtwork()
        XCTAssertEqual(model.suggestedArtworkFileName, "Episode Artwork.png")
        let destination = directory.appendingPathComponent(model.suggestedArtworkFileName)
        XCTAssertTrue(model.saveCurrentTrackArtwork(to: destination))
        XCTAssertEqual(try? Data(contentsOf: destination), png)
        XCTAssertEqual(model.artworkExportStatus, "Saved artwork to Episode Artwork.png")
    }

    func testSavingWithoutArtworkFailsWithMessage() {
        let destination = directory.appendingPathComponent("none.png")
        XCTAssertFalse(model.saveCurrentTrackArtwork(to: destination))
        XCTAssertEqual(model.artworkExportStatus, "There is no artwork to save")
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
    }

    func testSavingToUnwritableLocationReportsFailure() async {
        await model.refreshCurrentTrackArtwork()
        let destination = directory.appendingPathComponent("missing-folder/art.png")
        XCTAssertFalse(model.saveCurrentTrackArtwork(to: destination))
        XCTAssertEqual(model.artworkExportStatus, "Could not save artwork to art.png")
    }

    func testCopyingArtworkPutsImageOnPasteboard() async {
        await model.refreshCurrentTrackArtwork()
        XCTAssertTrue(model.copyCurrentTrackArtwork())
        XCTAssertEqual(model.artworkExportStatus, "Copied artwork")
        XCTAssertNotNil(NSImage(pasteboard: NSPasteboard.general))
    }

    func testRowArtworkImageDecodesSidecarData() async {
        let image = await model.artworkImage(for: episode)
        XCTAssertNotNil(image)
        let missing = await model.artworkImage(for: nextEpisode)
        XCTAssertNil(missing)
    }
}
