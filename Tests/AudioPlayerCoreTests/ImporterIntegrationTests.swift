import XCTest
@testable import AudioPlayerCore

@MainActor
final class ImporterEdgeCaseTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("importer-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func wav(_ relative: String, seconds: Double = 2) throws -> URL {
        let url = directory.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try SilentWAV.data(duration: seconds).write(to: url)
        return url
    }

    func testSymbolicLinkToAudioFileIsImported() async throws {
        let target = try wav("target.wav")
        let link = directory.appendingPathComponent("link.wav")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let result = await AudioLibraryImporter.scan([link])
        XCTAssertEqual(result.tracks.count, 1)
        XCTAssertTrue(result.rejections.isEmpty)
    }

    func testSymbolicLinkAndOriginalAreTreatedAsDuplicates() async throws {
        let target = try wav("target.wav")
        let link = directory.appendingPathComponent("alias.wav")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let result = await AudioLibraryImporter.scan([target, link])
        XCTAssertEqual(result.tracks.count, 1)
        XCTAssertEqual(result.duplicateCount, 1)
    }

    func testBrokenSymbolicLinkIsRejectedAsMissing() async throws {
        let link = directory.appendingPathComponent("dangling.wav")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: directory.appendingPathComponent("nowhere.wav"))
        let result = await AudioLibraryImporter.scan([link])
        XCTAssertTrue(result.tracks.isEmpty)
        XCTAssertEqual(result.rejections.map(\.reason), [.missingFile])
    }

    func testSymbolicLinkToFolderPassedDirectlyIsRejectedAsUnsupported() async throws {
        _ = try wav("real/one.wav")
        let link = directory.appendingPathComponent("linkedFolder")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: directory.appendingPathComponent("real"))
        let result = await AudioLibraryImporter.scan([link])
        XCTAssertTrue(result.tracks.isEmpty)
        XCTAssertEqual(result.rejections, [ImportRejection(url: link, reason: .unsupportedFormat)])
        let direct = await AudioLibraryImporter.scan([directory.appendingPathComponent("real")])
        XCTAssertEqual(direct.tracks.map(\.title), ["one"])
    }

    func testDotAndParentPathComponentsAreNormalizedForDuplicates() async throws {
        let a = try wav("sub/a.wav")
        let dotted = directory.appendingPathComponent("sub/./a.wav")
        let parent = directory.appendingPathComponent("sub/../sub/a.wav")
        let result = await AudioLibraryImporter.scan([a, dotted, parent])
        XCTAssertEqual(result.tracks.count, 1)
        XCTAssertEqual(result.duplicateCount, 2)
    }

    func testHiddenSubfolderContentsAreSkipped() async throws {
        _ = try wav("visible.wav")
        _ = try wav(".cache/secret.wav")
        let result = await AudioLibraryImporter.scanFolder(directory)
        XCTAssertEqual(result.tracks.map(\.title), ["visible"])
        XCTAssertTrue(result.rejections.isEmpty)
    }

    func testUppercaseAudioExtensionsAreImported() async throws {
        _ = try wav("LOUD.WAV")
        _ = try wav("Mixed.Wav")
        let result = await AudioLibraryImporter.scanFolder(directory)
        XCTAssertEqual(Set(result.tracks.map(\.title)), ["LOUD", "Mixed"])
        XCTAssertTrue(result.rejections.isEmpty)
    }

    func testDirectoryWithAudioExtensionIsScannedAsFolder() async throws {
        let package = directory.appendingPathComponent("bundle.wav")
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        try SilentWAV.data(duration: 1).write(to: package.appendingPathComponent("inner.wav"))
        let result = await AudioLibraryImporter.scan([package])
        XCTAssertEqual(result.tracks.map(\.title), ["inner"])
        XCTAssertTrue(result.rejections.isEmpty)
    }

    func testFolderContainingOnlyEmptySubfoldersIsEmpty() async throws {
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("a/b/c"), withIntermediateDirectories: true)
        let result = await AudioLibraryImporter.scanFolder(directory)
        XCTAssertTrue(result.isEmpty)
    }

    func testMultipleFoldersAndFilesInOneScan() async throws {
        _ = try wav("one/a.wav")
        _ = try wav("two/b.wav")
        let single = try wav("c.wav")
        let result = await AudioLibraryImporter.scan([
            directory.appendingPathComponent("one"),
            directory.appendingPathComponent("two"),
            single,
            directory.appendingPathComponent("missing")
        ])
        XCTAssertEqual(result.tracks.map(\.title), ["a", "b", "c"])
        XCTAssertEqual(result.rejections.map(\.reason), [.missingFile])
    }

    func testNonRecursiveScanStillRejectsUnsupportedTopLevelFiles() async throws {
        _ = try wav("ok.wav")
        try Data("x".utf8).write(to: directory.appendingPathComponent("notes.txt"))
        _ = try wav("sub/deep.wav")
        let result = await AudioLibraryImporter.scanFolder(directory, recursive: false)
        XCTAssertEqual(result.tracks.map(\.title), ["ok"])
        XCTAssertEqual(result.rejections.map { $0.url.lastPathComponent }, ["notes.txt"])
    }

    func testUnicodeAndSpaceFileNamesKeepTheirTitles() async throws {
        _ = try wav("밤 산책 🎵.wav")
        let result = await AudioLibraryImporter.scanFolder(directory)
        XCTAssertEqual(result.tracks.map(\.title), ["밤 산책 🎵"])
    }

    func testMetadataWithoutTagsFallsBackToFileName() async throws {
        let url = try wav("Plain Name.wav", seconds: 3)
        let metadata = await AudioLibraryImporter.readMetadata(at: url)
        XCTAssertNil(metadata?.title)
        XCTAssertEqual(metadata?.duration ?? 0, 3, accuracy: 0.05)
        let result = await AudioLibraryImporter.scan([url])
        XCTAssertEqual(result.tracks.first?.title, "Plain Name")
        XCTAssertEqual(result.tracks.first?.displayArtist, "Unknown Artist")
    }

    func testRejectionReasonsMapToEveryErrorKind() {
        XCTAssertEqual(ImportRejectionReason.missingFile.errorKind, .missingFile)
        XCTAssertEqual(ImportRejectionReason.unsupportedFormat.errorKind, .unsupportedFormat)
        XCTAssertEqual(ImportRejectionReason.corruptedFile.errorKind, .corruptedFile)
        XCTAssertEqual(ImportRejectionReason.unreadableFolder.errorKind, .corruptedFile)
    }
}

@MainActor
final class ImporterPlaybackIntegrationTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("importer-integration-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func wav(_ name: String, seconds: Double) throws -> URL {
        let url = directory.appendingPathComponent(name).appendingPathExtension("wav")
        try SilentWAV.data(duration: seconds).write(to: url)
        return url
    }

    private func importedQueue() async throws -> (PlaybackController, [AudioTrack], InMemoryResumePositionStore) {
        _ = try wav("01 broken", seconds: 2)
        try Data("junk".utf8).write(to: directory.appendingPathComponent("01 broken.wav"))
        try Data("text".utf8).write(to: directory.appendingPathComponent("02 notes.txt"))
        _ = try wav("03 episode", seconds: 30)
        _ = try wav("04 finale", seconds: 30)
        let imported = await AudioLibraryImporter.scanFolder(directory)
        let broken = AudioTrack(url: directory.appendingPathComponent("01 broken.wav"))
        let queue = [broken] + imported.tracks
        let store = InMemoryResumePositionStore()
        let controller = PlaybackController(
            playlist: Playlist(tracks: queue, currentTrackID: broken.id),
            engine: AVFoundationAudioEngine(),
            resumeStore: store
        )
        return (controller, queue, store)
    }

    func testImportQueueRecoveryResumeSilenceAndSleepTimerTogether() async throws {
        let (controller, queue, store) = try await importedQueue()
        XCTAssertEqual(queue.map(\.title), ["01 broken", "03 episode", "04 finale"])

        XCTAssertEqual(controller.playWithRecovery(), .recovered(trackID: queue[1].id, skippedTrackIDs: [queue[0].id]))
        XCTAssertEqual(controller.errorHistory.map(\.kind), [.corruptedFile])
        XCTAssertNil(store.position(for: queue[0].id))

        controller.analyzesSilenceOnLoad = false
        controller.setSilenceRanges([SilenceRange(start: 5, end: 8)])
        controller.setSilenceSkipping(enabled: true)
        XCTAssertTrue(controller.seek(to: 6))
        XCTAssertTrue(controller.skipSilenceIfNeeded())
        XCTAssertEqual(controller.currentTime, 8, accuracy: 0.05)

        controller.startSleepTimer(duration: 60)
        XCTAssertFalse(controller.tick(elapsed: 10))
        XCTAssertEqual(controller.sleepTimer.remaining, 50, accuracy: 0.001)
        XCTAssertTrue(controller.advanceSleepTimer(by: 50))
        XCTAssertEqual(controller.state, .paused)
        XCTAssertEqual(store.position(for: queue[1].id) ?? 0, 8, accuracy: 0.05)

        let restarted = PlaybackController(
            playlist: Playlist(tracks: queue, currentTrackID: queue[1].id),
            engine: AVFoundationAudioEngine(),
            resumeStore: store
        )
        XCTAssertTrue(restarted.loadCurrentTrack())
        XCTAssertEqual(restarted.currentTime, 8, accuracy: 0.05)
    }

    func testImportedQueueAdvancesPastBrokenTrackOnFinish() async throws {
        let (controller, queue, store) = try await importedQueue()
        XCTAssertTrue(controller.load(trackID: queue[1].id))
        controller.play()
        controller.startSleepTimerAtEndOfTrack()
        controller.trackDidFinish()
        XCTAssertEqual(controller.state, .stopped)
        XCTAssertFalse(controller.sleepTimer.isActive)
        XCTAssertNil(store.position(for: queue[1].id))
        XCTAssertEqual(controller.next(), .moved(queue[2]))
        XCTAssertEqual(controller.currentTrack?.id, queue[2].id)
    }

    func testRecoveryLimitStopsInsideImportedQueue() async throws {
        _ = try wav("a", seconds: 2)
        try Data("junk".utf8).write(to: directory.appendingPathComponent("a.wav"))
        _ = try wav("b", seconds: 2)
        try Data("junk".utf8).write(to: directory.appendingPathComponent("b.wav"))
        _ = try wav("c", seconds: 2)
        let brokenA = AudioTrack(url: directory.appendingPathComponent("a.wav"))
        let brokenB = AudioTrack(url: directory.appendingPathComponent("b.wav"))
        let imported = await AudioLibraryImporter.scanFolder(directory)
        XCTAssertEqual(imported.rejections.count, 2)
        let good = try XCTUnwrap(imported.tracks.first)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [brokenA, brokenB, good], currentTrackID: brokenA.id),
            engine: AVFoundationAudioEngine()
        )
        controller.errorRecoveryPolicy = ErrorRecoveryPolicy(consecutiveFailureLimit: 2)
        XCTAssertEqual(controller.playWithRecovery(), .stoppedAtFailureLimit(skippedTrackIDs: [brokenA.id, brokenB.id]))
        controller.errorRecoveryPolicy = .automatic
        XCTAssertEqual(controller.recoverFromCurrentError(), .recovered(trackID: good.id, skippedTrackIDs: [brokenB.id]))
    }
}
