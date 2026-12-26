import XCTest
@testable import AudioPlayerCore

final class SpeedPresetTests: XCTestCase {
    func testParsingAcceptsCommonSpeedTextAndRejectsOutOfRange() {
        XCTAssertEqual(SpeedPresetLibrary.parseRate("1.35"), 1.35)
        XCTAssertEqual(SpeedPresetLibrary.parseRate(" 1.35x "), 1.35)
        XCTAssertEqual(SpeedPresetLibrary.parseRate("1,2X"), 1.2)
        XCTAssertEqual(SpeedPresetLibrary.parseRate("1.333"), 1.33)
        XCTAssertEqual(SpeedPresetLibrary.parseRate("0.5"), 0.5)
        XCTAssertEqual(SpeedPresetLibrary.parseRate("2"), 2)
        XCTAssertNil(SpeedPresetLibrary.parseRate(""))
        XCTAssertNil(SpeedPresetLibrary.parseRate("fast"))
        XCTAssertNil(SpeedPresetLibrary.parseRate("0.25"))
        XCTAssertNil(SpeedPresetLibrary.parseRate("2.5"))
        XCTAssertNil(SpeedPresetLibrary.parseRate("nan"))
        XCTAssertEqual(SpeedPresetLibrary.cleanedName("  Night \n  listen "), "Night listen")
        XCTAssertEqual(SpeedPresetLibrary.cleanedName(String(repeating: "a", count: 60)).count, SpeedPresetLibrary.maximumNameLength)
        XCTAssertEqual(SpeedPresetLibrary.rateLabel(1.5), "1.5x")
        XCTAssertEqual(SpeedPresetLibrary.rateLabel(1.35), "1.35x")
    }

    func testAddingRejectsDuplicatesInvalidRatesAndLimit() {
        var library = SpeedPresetLibrary.standard
        var result: SpeedPresetChangeResult
        (library, result) = SpeedPresetEditor.adding(rate: 1.35, name: "Night", to: library)
        guard case .saved(let night) = result else { return XCTFail("expected saved") }
        XCTAssertEqual(night.name, "Night")
        (library, result) = SpeedPresetEditor.adding(rate: 1.1, name: "", to: library)
        guard case .saved(let plain) = result else { return XCTFail("expected saved") }
        XCTAssertEqual(plain.displayName, "1.1x")
        (library, result) = SpeedPresetEditor.adding(rate: 1.3504, name: "Other", to: library)
        XCTAssertEqual(result, .duplicateRate(night))
        (library, result) = SpeedPresetEditor.adding(rate: 1.6, name: "night", to: library)
        XCTAssertEqual(result, .duplicateName)
        (library, result) = SpeedPresetEditor.adding(rate: nil, name: "", to: library)
        XCTAssertEqual(result, .invalidRate)
        (library, result) = SpeedPresetEditor.adding(rate: 3, name: "", to: library)
        XCTAssertEqual(result, .invalidRate)
        XCTAssertEqual(library.presets.count, 2)

        for rate: Float in [0.6, 0.7, 0.8, 0.9, 1.2, 1.3, 1.4, 1.6, 1.7, 1.8] {
            (library, result) = SpeedPresetEditor.adding(rate: rate, name: "", to: library)
        }
        XCTAssertEqual(library.presets.count, SpeedPresetLibrary.maximumPresetCount)
        (library, result) = SpeedPresetEditor.adding(rate: 1.9, name: "", to: library)
        XCTAssertEqual(result, .limitReached)
    }

    func testUpdatingMovingRemovingAndSorting() {
        let a = SpeedPreset(name: "Slow", rate: 0.9)
        let b = SpeedPreset(name: "Medium", rate: 1.35)
        let c = SpeedPreset(name: "", rate: 1.8)
        var library = SpeedPresetLibrary(presets: [c, a, b])
        var result: SpeedPresetChangeResult

        (library, result) = SpeedPresetEditor.moving(id: c.id, by: -1, in: library)
        XCTAssertEqual(result, .unchanged)
        (library, result) = SpeedPresetEditor.moving(id: c.id, by: 1, in: library)
        XCTAssertEqual(library.presets.map(\.id), [a.id, c.id, b.id])
        (library, result) = SpeedPresetEditor.sortingByRate(library)
        XCTAssertEqual(library.presets.map(\.id), [a.id, b.id, c.id])
        (library, result) = SpeedPresetEditor.sortingByRate(library)
        XCTAssertEqual(result, .unchanged)

        (library, result) = SpeedPresetEditor.updating(id: b.id, rate: 0.9, name: "Medium", in: library)
        XCTAssertEqual(result, .duplicateRate(a))
        (library, result) = SpeedPresetEditor.updating(id: b.id, rate: 1.4, name: "Slow", in: library)
        XCTAssertEqual(result, .duplicateName)
        (library, result) = SpeedPresetEditor.updating(id: b.id, rate: 1.35, name: "Medium", in: library)
        XCTAssertEqual(result, .unchanged)
        (library, result) = SpeedPresetEditor.updating(id: b.id, rate: 1.45, name: "Commute", in: library)
        guard case .updated(let updated) = result else { return XCTFail("expected updated") }
        XCTAssertEqual(updated.rate, 1.45)
        XCTAssertEqual(updated.name, "Commute")
        XCTAssertEqual(updated.id, b.id)

        (library, result) = SpeedPresetEditor.removing(id: a.id, from: library)
        XCTAssertEqual(result, .removed(a))
        (library, result) = SpeedPresetEditor.removing(id: a.id, from: library)
        XCTAssertEqual(result, .notFound)
        (library, result) = SpeedPresetEditor.updating(id: UUID(), rate: 1, name: "", in: library)
        XCTAssertEqual(result, .notFound)
        XCTAssertEqual(library.presets.count, 2)
    }

    func testMenuRatesAndShortcutStepsIncludePresets() {
        let library = SpeedPresetLibrary(presets: [SpeedPreset(name: "Fast", rate: 1.8), SpeedPreset(name: "", rate: 1.1)])
        XCTAssertEqual(library.speedMenuRates(including: 1.0), [0.5, 0.75, 1.0, 1.1, 1.25, 1.5, 1.75, 1.8, 2.0])
        XCTAssertEqual(library.speedMenuRates(including: 1.6), [0.5, 0.75, 1.0, 1.1, 1.25, 1.5, 1.6, 1.75, 1.8, 2.0])
        var hidden = library
        hidden.showsPresetsInSpeedMenu = false
        XCTAssertEqual(hidden.speedMenuRates(including: 1.1), [0.5, 0.75, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0])

        let fallback: [Float] = [0.5, 1.0, 1.5, 2.0]
        XCTAssertEqual(library.shortcutSteps(fallback: fallback), fallback)
        var shortcuts = library
        shortcuts.usesPresetsForSpeedShortcuts = true
        XCTAssertEqual(shortcuts.shortcutSteps(fallback: fallback), [1.0, 1.1, 1.8])
        XCTAssertEqual(shortcuts.nextShortcutRate(from: 1.0, faster: true, fallback: fallback), 1.1)
        XCTAssertEqual(shortcuts.nextShortcutRate(from: 1.5, faster: false, fallback: fallback), 1.1)
        XCTAssertNil(shortcuts.nextShortcutRate(from: 1.8, faster: true, fallback: fallback))
        XCTAssertEqual(library.nextShortcutRate(from: 1.0, faster: true, fallback: fallback), 1.5)
        XCTAssertEqual(library.summary, "2 saved speeds, In speed menu")
        XCTAssertEqual(shortcuts.summary, "2 saved speeds, In speed menu, Used by speed shortcuts")
        XCTAssertEqual(SpeedPresetLibrary.standard.summary, "No saved speeds")
    }

    func testDecodingDropsInvalidPresetsAndRoundTrips() throws {
        let json = #"{"presets": [{"name": "Good", "rate": 1.35}, {"name": "Too fast", "rate": 4}, "junk", {"rate": 1.35}, {"rate": 0.8}], "showsPresetsInSpeedMenu": false}"#
        let decoded = try JSONDecoder().decode(SpeedPresetLibrary.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.presets.map(\.rate), [1.35, 0.8])
        XCTAssertEqual(decoded.presets.first?.name, "Good")
        XCTAssertFalse(decoded.showsPresetsInSpeedMenu)
        XCTAssertFalse(decoded.usesPresetsForSpeedShortcuts)
        XCTAssertNotNil(decoded.presets.first?.id)
        let empty = try JSONDecoder().decode(SpeedPresetLibrary.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, .standard)
        let full = SpeedPresetLibrary(presets: [SpeedPreset(name: "A", rate: 1.2)], usesPresetsForSpeedShortcuts: true)
        XCTAssertEqual(try JSONDecoder().decode(SpeedPresetLibrary.self, from: JSONEncoder().encode(full)), full)
    }

    func testFileStoreRoundTripAndCorruptRecovery() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("speed-presets.json")
        let store = FileSpeedPresetStore(fileURL: fileURL)
        let missing = store.loadSpeedPresetLibraryWithRecovery()
        XCTAssertEqual(missing.library, .standard)
        XCTAssertNil(missing.recoveryWarning)

        let saved = SpeedPresetLibrary(presets: [SpeedPreset(name: "Night", rate: 1.15)], showsPresetsInSpeedMenu: false)
        store.saveSpeedPresetLibrary(saved)
        XCTAssertEqual(store.loadSpeedPresetLibraryWithRecovery().library, saved)

        try Data("not json".utf8).write(to: fileURL)
        let recovered = store.loadSpeedPresetLibraryWithRecovery()
        XCTAssertEqual(recovered.library, .standard)
        XCTAssertEqual(recovered.recoveryWarning, "Speed Presets were corrupted and backed up to speed-presets.json.corrupt.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        let memory = InMemorySpeedPresetStore(simulatedRecoveryWarning: "warn")
        XCTAssertEqual(memory.loadSpeedPresetLibraryWithRecovery().recoveryWarning, "warn")
        memory.saveSpeedPresetLibrary(saved)
        XCTAssertEqual(memory.savedLibrary, saved)
        XCTAssertEqual(memory.saveCount, 1)
    }
}
