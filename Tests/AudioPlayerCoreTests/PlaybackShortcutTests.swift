import XCTest
@testable import AudioPlayerCore

final class PlaybackShortcutTests: XCTestCase {
    func testEveryActionHasAUniqueDefaultShortcut() {
        let bindings = PlaybackShortcutAction.allCases.compactMap { PlaybackShortcutMap.defaults[$0] }
        XCTAssertEqual(bindings.count, PlaybackShortcutAction.allCases.count)
        XCTAssertEqual(Set(bindings).count, bindings.count)
    }

    func testDefaultShortcutsUseANonShiftModifierAndAvoidSystemShortcuts() {
        for binding in PlaybackShortcutMap.defaults.values {
            XCTAssertTrue(binding.hasNonShiftModifier, binding.displayText)
            XCTAssertFalse(binding.isReservedBySystem, binding.displayText)
        }
    }

    func testEveryActionBelongsToExactlyOneGroup() {
        let grouped = PlaybackShortcutGroup.allCases.flatMap(\.actions)
        XCTAssertEqual(grouped.count, PlaybackShortcutAction.allCases.count)
        XCTAssertEqual(Set(grouped), Set(PlaybackShortcutAction.allCases))
    }

    func testDisplayTextUsesMacModifierOrder() {
        let binding = PlaybackShortcutBinding(key: .leftArrow, modifiers: [.shift, .command, .option, .control])
        XCTAssertEqual(binding.displayText, "⌃⌥⇧⌘←")
        XCTAssertEqual(PlaybackShortcutMap.defaults[.togglePlayPause]?.displayText, "⌘K")
        XCTAssertEqual(PlaybackShortcutMap.defaults[.showShortcutList]?.displayText, "⌘/")
        XCTAssertEqual(PlaybackShortcutMap.defaults[.toggleMute]?.spokenText, "Option Command M")
    }

    func testKeyStorageRoundTripsAndRejectsUnknownKeys() throws {
        for key in PlaybackShortcutKey.selectableKeys {
            XCTAssertEqual(PlaybackShortcutKey(storageValue: key.storageValue), key)
        }
        XCTAssertEqual(PlaybackShortcutKey(storageValue: "K"), .character("k"))
        XCTAssertNil(PlaybackShortcutKey(storageValue: "escape"))
        XCTAssertNil(PlaybackShortcutKey(storageValue: "ab"))
        let encoded = try JSONEncoder().encode(PlaybackShortcutBinding(key: .space, modifiers: [.option]))
        let decoded = try JSONDecoder().decode(PlaybackShortcutBinding.self, from: encoded)
        XCTAssertEqual(decoded, PlaybackShortcutBinding(key: .space, modifiers: [.option]))
    }

    func testAssigningAFreeShortcutStoresItAsCustom() {
        let binding = PlaybackShortcutBinding.character("j", .control)
        let outcome = PlaybackShortcutMap.assigning(binding, to: .togglePlayPause, in: [:])
        XCTAssertEqual(outcome.result, .changed)
        XCTAssertEqual(PlaybackShortcutMap.binding(for: .togglePlayPause, in: outcome.assignments), binding)
    }

    func testAssigningTheDefaultShortcutBackRemovesTheCustomEntry() {
        var assignments: [PlaybackShortcutAction: PlaybackShortcutAssignment] = [.togglePlayPause: .bound(.character("j", .control))]
        assignments = PlaybackShortcutMap.assigning(.character("k", .command), to: .togglePlayPause, in: assignments).assignments
        XCTAssertNil(assignments[.togglePlayPause])
        XCTAssertEqual(PlaybackShortcutMap.binding(for: .togglePlayPause, in: assignments), .character("k", .command))
    }

    func testAssigningTheCurrentShortcutIsUnchanged() {
        let outcome = PlaybackShortcutMap.assigning(.character("k", .command), to: .togglePlayPause, in: [:])
        XCTAssertEqual(outcome.result, .unchanged)
    }

    func testShortcutWithoutCommandOptionOrControlIsRejected() {
        XCTAssertEqual(PlaybackShortcutMap.assigning(.character("j"), to: .stop, in: [:]).result, .needsModifier)
        XCTAssertEqual(PlaybackShortcutMap.assigning(.character("j", .shift), to: .stop, in: [:]).result, .needsModifier)
        XCTAssertEqual(PlaybackShortcutMap.assigning(PlaybackShortcutBinding(key: .space, modifiers: []), to: .stop, in: [:]).result, .needsModifier)
    }

    func testSystemShortcutIsRejected() {
        XCTAssertEqual(PlaybackShortcutMap.assigning(.character("q", .command), to: .stop, in: [:]).result, .reservedBySystem)
        XCTAssertEqual(PlaybackShortcutMap.assigning(.character("z", .command, .shift), to: .stop, in: [:]).result, .reservedBySystem)
        XCTAssertEqual(PlaybackShortcutMap.assigning(.character("q", .command, .option), to: .stop, in: [:]).result, .changed)
    }

    func testShortcutUsedByAnotherActionIsRejectedWithThatAction() {
        let outcome = PlaybackShortcutMap.assigning(.character("k", .command), to: .stop, in: [:])
        XCTAssertEqual(outcome.result, .conflictsWith(.togglePlayPause))
        XCTAssertTrue(outcome.assignments.isEmpty)
    }

    func testShortcutClearedFromAnotherActionCanBeReused() {
        let cleared = PlaybackShortcutMap.clearing(.togglePlayPause, in: [:]).assignments
        XCTAssertNil(PlaybackShortcutMap.binding(for: .togglePlayPause, in: cleared))
        let outcome = PlaybackShortcutMap.assigning(.character("k", .command), to: .stop, in: cleared)
        XCTAssertEqual(outcome.result, .changed)
        XCTAssertEqual(PlaybackShortcutMap.binding(for: .stop, in: outcome.assignments), .character("k", .command))
    }

    func testClearingAnAlreadyClearedShortcutIsUnchanged() {
        let cleared = PlaybackShortcutMap.clearing(.stop, in: [:]).assignments
        XCTAssertEqual(cleared[.stop], .cleared)
        XCTAssertEqual(PlaybackShortcutMap.clearing(.stop, in: cleared).result, .unchanged)
    }

    func testResettingRestoresDefaultUnlessAnotherActionTookIt() {
        var assignments = PlaybackShortcutMap.clearing(.stop, in: [:]).assignments
        XCTAssertEqual(PlaybackShortcutMap.resetting(.stop, in: assignments).result, .changed)
        assignments = PlaybackShortcutMap.assigning(.character(".", .command), to: .togglePlayPause, in: assignments).assignments
        XCTAssertEqual(PlaybackShortcutMap.binding(for: .togglePlayPause, in: assignments), .character(".", .command))
        XCTAssertEqual(PlaybackShortcutMap.resetting(.stop, in: assignments).result, .conflictsWith(.togglePlayPause))
        XCTAssertEqual(PlaybackShortcutMap.resetting(.nextTrack, in: assignments).result, .unchanged)
    }

    func testNormalizingDropsUnknownInvalidAndDuplicateStoredShortcuts() {
        let stored: [String: PlaybackShortcutAssignment] = [
            "unknownAction": .bound(.character("j", .control)),
            "stop": .bound(.character("j")),
            "toggleMute": .bound(.character("q", .command)),
            "nextTrack": .bound(PlaybackShortcutMap.defaults[.nextTrack]!),
            "speedUp": .bound(.character("j", .control)),
            "speedDown": .bound(.character("j", .control)),
            "volumeUp": .cleared
        ]
        let normalized = PlaybackShortcutMap.normalized(stored)
        XCTAssertEqual(normalized, [.speedUp: .bound(.character("j", .control)), .volumeUp: .cleared])
    }

    func testStoredShortcutThatTakesAnotherActionsDefaultIsKeptAndTheOtherFallsBackSafely() {
        let stored: [String: PlaybackShortcutAssignment] = [
            "stop": .bound(.character("k", .command))
        ]
        let normalized = PlaybackShortcutMap.normalized(stored)
        let stop = PlaybackShortcutMap.binding(for: .stop, in: normalized)
        let play = PlaybackShortcutMap.binding(for: .togglePlayPause, in: normalized)
        XCTAssertEqual(stop, .character("k", .command))
        XCTAssertNotEqual(play, stop)
    }

    func testSearchMatchesTitleGroupAndShortcutText() {
        XCTAssertTrue(PlaybackShortcutMap.matches(.skipForward, query: "  skip ", bindingText: "⌥⌘→"))
        XCTAssertTrue(PlaybackShortcutMap.matches(.volumeUp, query: "sound", bindingText: "⌘↑"))
        XCTAssertTrue(PlaybackShortcutMap.matches(.volumeUp, query: "⌘↑", bindingText: "⌘↑"))
        XCTAssertTrue(PlaybackShortcutMap.matches(.volumeUp, query: "", bindingText: "⌘↑"))
        XCTAssertFalse(PlaybackShortcutMap.matches(.volumeUp, query: "chapter", bindingText: "⌘↑"))
    }
}

@MainActor
final class PlaybackShortcutPreferencesTests: XCTestCase {
    func testPreferencesWithoutShortcutsDecodeToNoCustomShortcuts() throws {
        let json = #"{"rate":1.25,"volume":0.5}"#
        let decoded = try JSONDecoder().decode(PlaybackPreferences.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.shortcutAssignments, [:])
        XCTAssertEqual(decoded.rate, 1.25)
    }

    func testShortcutAssignmentsSurviveEncodingAndDecoding() throws {
        let preferences = PlaybackPreferences(shortcutAssignments: [
            "stop": .cleared,
            "togglePlayPause": .bound(.character("j", .control, .shift))
        ])
        let data = try JSONEncoder().encode(preferences)
        let decoded = try JSONDecoder().decode(PlaybackPreferences.self, from: data)
        XCTAssertEqual(decoded.shortcutAssignments, preferences.shortcutAssignments)
        XCTAssertEqual(decoded, preferences)
    }

    func testMalformedShortcutStorageDoesNotDiscardOtherPreferences() throws {
        let json = #"{"rate":1.5,"shortcutAssignments":{"stop":{"bound":{"key":"escape","modifiers":["command"]}}}}"#
        let decoded = try JSONDecoder().decode(PlaybackPreferences.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.rate, 1.5)
        XCTAssertNil(decoded.shortcutAssignments["stop"])
        XCTAssertEqual(
            PlaybackShortcutMap.binding(for: .stop, in: PlaybackShortcutMap.normalized(decoded.shortcutAssignments)),
            PlaybackShortcutMap.defaults[.stop]
        )
    }

    func testUnreadableStoredShortcutRestoresItsDefaultAndKeepsOtherCustomShortcuts() throws {
        let json = #"{"shortcutAssignments":{"stop":{"bound":{"key":"escape","modifiers":["command"]}},"togglePlayPause":{"bound":{"key":"j","modifiers":["control"]}},"volumeUp":{"cleared":true}}}"#
        let decoded = try JSONDecoder().decode(PlaybackPreferences.self, from: Data(json.utf8))
        XCTAssertNil(decoded.shortcutAssignments["stop"])
        XCTAssertEqual(decoded.shortcutAssignments["togglePlayPause"], .bound(.character("j", .control)))
        XCTAssertEqual(decoded.shortcutAssignments["volumeUp"], .cleared)
        let normalized = PlaybackShortcutMap.normalized(decoded.shortcutAssignments)
        XCTAssertEqual(PlaybackShortcutMap.binding(for: .stop, in: normalized), .character(".", .command))
        XCTAssertEqual(PlaybackShortcutMap.binding(for: .togglePlayPause, in: normalized), .character("j", .control))
        XCTAssertNil(PlaybackShortcutMap.binding(for: .volumeUp, in: normalized))
    }

    func testStoredShortcutEntryThatIsNotAnAssignmentRestoresItsDefault() throws {
        let json = #"{"shortcutAssignments":{"nextTrack":"broken","stop":{"bound":null},"addBookmark":{"cleared":true}}}"#
        let decoded = try JSONDecoder().decode(PlaybackPreferences.self, from: Data(json.utf8))
        XCTAssertNil(decoded.shortcutAssignments["nextTrack"])
        XCTAssertNil(decoded.shortcutAssignments["stop"])
        XCTAssertEqual(decoded.shortcutAssignments["addBookmark"], .cleared)
        let normalized = PlaybackShortcutMap.normalized(decoded.shortcutAssignments)
        XCTAssertEqual(PlaybackShortcutMap.binding(for: .nextTrack, in: normalized), PlaybackShortcutMap.defaults[.nextTrack])
        XCTAssertEqual(PlaybackShortcutMap.binding(for: .stop, in: normalized), PlaybackShortcutMap.defaults[.stop])
        XCTAssertNil(PlaybackShortcutMap.binding(for: .addBookmark, in: normalized))
    }

    func testFileStoreKeepsShortcutsAcrossReload() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("preferences.json")
        let store = FilePlaybackPreferencesStore(fileURL: url)
        store.savePreferences(PlaybackPreferences(volume: 0.3, shortcutAssignments: ["addBookmark": .bound(.character("y", .option, .command))]))
        let reloaded = FilePlaybackPreferencesStore(fileURL: url).loadPreferences()
        XCTAssertEqual(reloaded.shortcutAssignments["addBookmark"], .bound(.character("y", .option, .command)))
        XCTAssertEqual(reloaded.volume, 0.3)
        XCTAssertFalse(store.recoveredFromCorruption)
    }
}
