import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelAudioEQTests: XCTestCase {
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

    func testCustomPresetShowOverridePersistenceAndJSONImport() throws {
        let storeURL = tempDir.appendingPathComponent("library.json")
        let audioURL = tempDir.appendingPathComponent("ep1.mp3")
        try Data(repeating: 1, count: 64).write(to: audioURL)
        let track = AudioTrack(url: audioURL, title: "Audio Craft 1", album: "Audio Craft", duration: 1200, kind: .podcast)

        let fileStore = FileLibraryStore(fileURL: storeURL)
        let model = makeModel(tracks: [track], store: fileStore)
        model.presentAudioEQ()
        XCTAssertTrue(model.isAudioEQPresented)

        XCTAssertTrue(model.selectGlobalAudioEQPreset(id: AudioEQPreset.voiceClarity.id))
        XCTAssertEqual(model.effectiveAudioEQForCurrentTrack.preset.id, AudioEQPreset.voiceClarity.id)

        let created = try XCTUnwrap(model.createCustomAudioEQPreset(
            name: "Train Commute",
            bands: AudioEQPreset.podcastDeMud.bands,
            preampDB: 1.5,
            voiceBoostEnabled: true,
            monoDownmixEnabled: true,
            loudnessNormalizationEnabled: true
        ))
        XCTAssertEqual(model.audioEQPreferences.customPresets.count, 1)

        let showKey = try XCTUnwrap(ShowIdentity.key(for: track))
        XCTAssertTrue(model.assignAudioEQPreset(created.id, toShowKey: showKey, showName: "Audio Craft"))

        let json = try XCTUnwrap(model.copyCustomAudioEQPresetsJSON())
        XCTAssertEqual(model.importCustomAudioEQPresetsJSON(json), 1)
        XCTAssertEqual(model.audioEQPreferences.customPresets.count, 2)

        let reloaded = FileLibraryStore(fileURL: storeURL).loadAudioEQPreferences()
        XCTAssertEqual(reloaded.customPresets.count, 2)
        XCTAssertEqual(reloaded.showAssignments.count, 1)

        model.setAudioEQEnabled(false)
        XCTAssertEqual(model.audioEQButtonTitle, "EQ (Off)")
        XCTAssertFalse(model.effectiveAudioEQForCurrentTrack.isActive)

        model.clearAudioEQPreset(forShowKey: showKey)
        XCTAssertTrue(model.audioEQPreferences.showAssignments.isEmpty)
    }

    func testErrorHandlingAndCorruptStoreGuard() throws {
        let corruptURL = tempDir.appendingPathComponent("corrupt.json")
        try Data("invalid".utf8).write(to: corruptURL)
        let corruptStore = FileLibraryStore(fileURL: corruptURL)
        _ = corruptStore.loadLibrary()
        XCTAssertNotNil(corruptStore.corruptionBackupURL)

        let model = makeModel(tracks: [], store: corruptStore)
        XCTAssertNil(model.createCustomAudioEQPreset(name: "  ", bands: AudioEQPreset.flat.bands))
        XCTAssertNotNil(model.audioEQErrorText)

        XCTAssertFalse(model.deleteCustomAudioEQPreset(id: AudioEQPreset.flat.id))
        XCTAssertNotNil(model.audioEQErrorText)

        XCTAssertNotNil(model.createCustomAudioEQPreset(name: "Blocked Save", bands: AudioEQPreset.flat.bands))
        XCTAssertTrue(corruptStore.loadAudioEQPreferences().customPresets.isEmpty)
    }
}
