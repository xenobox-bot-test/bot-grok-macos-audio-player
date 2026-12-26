import XCTest
@testable import AudioPlayerCore

final class PlayerAppearanceTests: XCTestCase {
    func testDefaultsMatchSystemThemeAndRegularLayout() {
        let settings = PlayerAppearanceSettings.standard
        XCTAssertEqual(settings.theme, .system)
        XCTAssertEqual(settings.accent, .system)
        XCTAssertEqual(settings.density, .regular)
        XCTAssertEqual(settings.textSize, .standard)
        XCTAssertFalse(settings.usesAlternatingRowBackgrounds)
        XCTAssertTrue(settings.isStandard)
    }

    func testTitlesAreReadableForEveryChoice() {
        XCTAssertEqual(PlayerAppearanceTheme.allCases.map(\.title), ["Match System", "Light", "Dark"])
        XCTAssertEqual(PlayerAppearanceAccent.allCases.count, 10)
        XCTAssertEqual(PlayerAppearanceAccent.graphite.title, "Graphite")
        XCTAssertEqual(PlayerAppearanceDensity.allCases.map(\.title), ["Compact", "Regular", "Spacious"])
        XCTAssertEqual(PlayerAppearanceTextSize.allCases.map(\.stepFromStandard), [-1, 0, 1, 2])
    }

    func testSummaryDescribesChangedChoices() {
        let settings = PlayerAppearanceSettings(
            theme: .dark,
            accent: .teal,
            density: .compact,
            textSize: .large,
            usesAlternatingRowBackgrounds: true
        )
        XCTAssertFalse(settings.isStandard)
        XCTAssertEqual(settings.summary, "Dark, Teal, Compact density, Large text, Alternating rows")
        XCTAssertEqual(PlayerAppearanceSettings.standard.summary, "Match System, System Accent, Regular density, Standard text")
    }

    func testCodableRoundTripKeepsEveryChoice() throws {
        let settings = PlayerAppearanceSettings(
            theme: .light,
            accent: .pink,
            density: .spacious,
            textSize: .extraLarge,
            usesAlternatingRowBackgrounds: true
        )
        let data = try JSONEncoder().encode(settings)
        XCTAssertEqual(try JSONDecoder().decode(PlayerAppearanceSettings.self, from: data), settings)
    }

    func testDecodingPartialOrUnknownValuesFallsBackPerField() throws {
        let partial = try JSONDecoder().decode(PlayerAppearanceSettings.self, from: Data(#"{"theme": "dark"}"#.utf8))
        XCTAssertEqual(partial.theme, .dark)
        XCTAssertEqual(partial.accent, .system)
        XCTAssertEqual(partial.density, .regular)

        let unknown = try JSONDecoder().decode(
            PlayerAppearanceSettings.self,
            from: Data(#"{"theme": "sepia", "accent": "purple", "textSize": 4}"#.utf8)
        )
        XCTAssertEqual(unknown.theme, .system)
        XCTAssertEqual(unknown.accent, .purple)
        XCTAssertEqual(unknown.textSize, .standard)
    }

    func testFileStoreRoundTripsAndBacksUpCorruptJSON() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("player-appearance.json")
        let store = FilePlayerAppearanceStore(fileURL: fileURL)

        XCTAssertEqual(store.loadPlayerAppearanceSettingsWithRecovery(), PlayerAppearanceStoreLoadResult(settings: .standard))

        let settings = PlayerAppearanceSettings(theme: .dark, accent: .orange, density: .spacious)
        store.savePlayerAppearanceSettings(settings)
        XCTAssertEqual(store.loadPlayerAppearanceSettingsWithRecovery().settings, settings)

        try Data("[not json".utf8).write(to: fileURL)
        let recovered = store.loadPlayerAppearanceSettingsWithRecovery()
        XCTAssertEqual(recovered.settings, .standard)
        XCTAssertEqual(recovered.recoveryWarning, "Appearance settings were corrupted and backed up to player-appearance.json.corrupt.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: CorruptStoreBackup.backupURL(for: fileURL).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
        XCTAssertEqual(store.loadPlayerAppearanceSettingsWithRecovery(), PlayerAppearanceStoreLoadResult(settings: .standard))
    }

    func testInMemoryStoreTracksSavesAndSimulatedWarning() {
        let store = InMemoryPlayerAppearanceStore(simulatedRecoveryWarning: "Appearance settings were corrupted and reset.")
        XCTAssertEqual(store.loadPlayerAppearanceSettingsWithRecovery().recoveryWarning, "Appearance settings were corrupted and reset.")
        store.savePlayerAppearanceSettings(PlayerAppearanceSettings(theme: .light))
        XCTAssertEqual(store.saveCount, 1)
        XCTAssertEqual(store.loadPlayerAppearanceSettingsWithRecovery().settings.theme, .light)
    }
}
