import Foundation
import XCTest
@testable import AudioPlayerCore

final class MiniPlayerTests: XCTestCase {
    private func temporaryFileURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("mini-player-tests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("mini-player.json")
    }

    func testDefaultsKeepMiniPlayerClosedMediumAndOnTop() {
        let settings = MiniPlayerSettings.standard
        XCTAssertFalse(settings.isOpen)
        XCTAssertEqual(settings.size, .medium)
        XCTAssertTrue(settings.staysOnTop)
        XCTAssertEqual(settings.opacity, 1)
        XCTAssertEqual(settings.skipInterval, .fifteen)
        XCTAssertTrue(settings.showsArtwork)
        XCTAssertTrue(settings.showsProgress)
        XCTAssertTrue(settings.showsVolume)
        XCTAssertFalse(settings.showsUpNext)
        XCTAssertEqual(settings.upNextLimit, 3)
        XCTAssertFalse(settings.hasCustomPreferences)
        XCTAssertEqual(settings.summary, "Closed, Medium size, Always on top, Skip 15 sec")
    }

    func testSizesAndSkipIntervalsExposeDimensionsTitlesAndSymbols() {
        XCTAssertEqual(MiniPlayerSize.allCases.map(\.title), ["Small", "Medium", "Large"])
        XCTAssertEqual(MiniPlayerSize.allCases.map(\.width), [300, 380, 480])
        XCTAssertLessThan(MiniPlayerSize.small.artworkSide, MiniPlayerSize.large.artworkSide)
        XCTAssertLessThan(MiniPlayerSize.small.titleFontSize, MiniPlayerSize.medium.titleFontSize)
        XCTAssertLessThan(MiniPlayerSize.medium.controlSymbolSize, MiniPlayerSize.large.controlSymbolSize)
        XCTAssertEqual(MiniPlayerSkipInterval.allCases.map(\.rawValue), [10, 15, 30, 60])
        XCTAssertEqual(MiniPlayerSkipInterval.ten.title, "10 sec")
        XCTAssertEqual(MiniPlayerSkipInterval.thirty.seconds, 30)
        XCTAssertEqual(MiniPlayerSkipInterval.ten.backwardSymbolName, "gobackward.10")
        XCTAssertEqual(MiniPlayerSkipInterval.sixty.forwardSymbolName, "goforward.60")
    }

    func testOpacityAndUpNextLimitAreClampedAndNonFiniteOpacityFallsBackToOpaque() {
        XCTAssertEqual(MiniPlayerSettings(opacity: 0.1).opacity, 0.4)
        XCTAssertEqual(MiniPlayerSettings(opacity: 3).opacity, 1)
        XCTAssertEqual(MiniPlayerSettings(opacity: .nan).opacity, 1)
        XCTAssertEqual(MiniPlayerSettings(opacity: 0.65).opacityPercent, 65)
        XCTAssertEqual(MiniPlayerSettings(upNextLimit: 0).upNextLimit, 1)
        XCTAssertEqual(MiniPlayerSettings(upNextLimit: 20).upNextLimit, 6)
        XCTAssertEqual(MiniPlayerSettings.clampedUpNextLimit(4), 4)
    }

    func testSummaryDescribesCustomChoicesAndPreferencesIgnoreOpenFlag() {
        let settings = MiniPlayerSettings(isOpen: true, size: .large, staysOnTop: false, opacity: 0.7, skipInterval: .thirty, showsArtwork: false, showsVolume: false, showsUpNext: true, upNextLimit: 5, showsProgress: false)
        XCTAssertEqual(settings.summary, "Open, Large size, Normal level, Opacity 70%, Skip 30 sec, Artwork hidden, Progress hidden, Volume hidden, Up Next 5")
        XCTAssertTrue(settings.hasCustomPreferences)
        XCTAssertFalse(settings.preferencesOnly.isOpen)
        XCTAssertEqual(settings.preferencesOnly.size, .large)
        XCTAssertFalse(MiniPlayerSettings(isOpen: true).hasCustomPreferences)
    }

    func testDecodingPartialOrUnknownValuesUsesDefaultsAndClamps() throws {
        let partial = Data(#"{"isOpen": true, "size": "giant", "skipInterval": 7, "opacity": 0.2}"#.utf8)
        let decoded = try JSONDecoder().decode(MiniPlayerSettings.self, from: partial)
        XCTAssertTrue(decoded.isOpen)
        XCTAssertEqual(decoded.size, .medium)
        XCTAssertEqual(decoded.skipInterval, .fifteen)
        XCTAssertEqual(decoded.opacity, 0.4)
        XCTAssertTrue(decoded.staysOnTop)
        let empty = try JSONDecoder().decode(MiniPlayerSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, .standard)
    }

    func testEncodingRoundTripKeepsEveryChoice() throws {
        let settings = MiniPlayerSettings(isOpen: true, size: .small, staysOnTop: false, opacity: 0.5, skipInterval: .sixty, showsArtwork: false, showsVolume: false, showsUpNext: true, upNextLimit: 2, showsProgress: false)
        let data = try JSONEncoder().encode(settings)
        XCTAssertEqual(try JSONDecoder().decode(MiniPlayerSettings.self, from: data), settings)
    }

    func testTimeTextFormatsClockRemainingAndFraction() {
        XCTAssertEqual(MiniPlayerTimeText.clock(0), "0:00")
        XCTAssertEqual(MiniPlayerTimeText.clock(-5), "0:00")
        XCTAssertEqual(MiniPlayerTimeText.clock(.infinity), "0:00")
        XCTAssertEqual(MiniPlayerTimeText.clock(75.9), "1:15")
        XCTAssertEqual(MiniPlayerTimeText.clock(3723), "1:02:03")
        XCTAssertEqual(MiniPlayerTimeText.remaining(currentTime: 100, duration: 600), 500)
        XCTAssertEqual(MiniPlayerTimeText.remaining(currentTime: 900, duration: 600), 0)
        XCTAssertEqual(MiniPlayerTimeText.remaining(currentTime: 10, duration: 0), 0)
        XCTAssertEqual(MiniPlayerTimeText.fraction(currentTime: 150, duration: 600), 0.25)
        XCTAssertEqual(MiniPlayerTimeText.fraction(currentTime: 900, duration: 600), 1)
        XCTAssertEqual(MiniPlayerTimeText.fraction(currentTime: 10, duration: 0), 0)
        XCTAssertEqual(MiniPlayerTimeText.fraction(currentTime: .nan, duration: 600), 0)
    }

    func testFileStoreReturnsDefaultsWhenMissingAndRoundTripsSavedSettings() {
        let url = temporaryFileURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = FileMiniPlayerStore(fileURL: url)
        let missing = store.loadMiniPlayerSettingsWithRecovery()
        XCTAssertEqual(missing.settings, .standard)
        XCTAssertNil(missing.recoveryWarning)
        let saved = MiniPlayerSettings(isOpen: true, size: .large, opacity: 0.8, showsUpNext: true)
        store.saveMiniPlayerSettings(saved)
        let loaded = FileMiniPlayerStore(fileURL: url).loadMiniPlayerSettingsWithRecovery()
        XCTAssertEqual(loaded.settings, saved)
        XCTAssertNil(loaded.recoveryWarning)
    }

    func testFileStoreBacksUpCorruptedSettingsAndResets() throws {
        let url = temporaryFileURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        let loaded = FileMiniPlayerStore(fileURL: url).loadMiniPlayerSettingsWithRecovery()
        XCTAssertEqual(loaded.settings, .standard)
        let warning = try XCTUnwrap(loaded.recoveryWarning)
        XCTAssertTrue(warning.hasPrefix("Mini Player settings were corrupted"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testInMemoryStoreTracksSavesAndRecoveryWarning() {
        let store = InMemoryMiniPlayerStore(settings: MiniPlayerSettings(size: .small), simulatedRecoveryWarning: "warn")
        let loaded = store.loadMiniPlayerSettingsWithRecovery()
        XCTAssertEqual(loaded.settings.size, .small)
        XCTAssertEqual(loaded.recoveryWarning, "warn")
        store.saveMiniPlayerSettings(MiniPlayerSettings(size: .large))
        XCTAssertEqual(store.savedSettings.size, .large)
        XCTAssertEqual(store.saveCount, 1)
    }
}
