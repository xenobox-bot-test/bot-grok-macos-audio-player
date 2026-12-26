import XCTest
import SwiftUI
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelTrackColorLabelTests: XCTestCase {
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var third: AudioTrack!

    override func setUp() async throws {
        first = AudioTrack(url: URL(fileURLWithPath: "/tmp/color-first.mp3"), title: "First", album: "Daily Show", duration: 300, kind: .podcast)
        second = AudioTrack(url: URL(fileURLWithPath: "/tmp/color-second.mp3"), title: "Second", album: "Daily Show", duration: 600, kind: .podcast)
        third = AudioTrack(url: URL(fileURLWithPath: "/tmp/color-third.mp3"), title: "Third", album: "Other Show", duration: 900, kind: .podcast)
    }

    private func makeModel(store: InMemoryTrackColorLabelStore? = nil) -> PlayerViewModel {
        let list = [first!, second!, third!]
        let controller = PlaybackController(
            playlist: Playlist(tracks: list, currentTrackID: first.id),
            engine: StubAudioEngine()
        )
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: list, controller: controller, trackColorLabelStore: store)
    }

    func testTracksStartWithoutColorLabels() {
        let model = makeModel()
        XCTAssertNil(model.trackColorLabel(for: first.id))
        XCTAssertNil(model.trackColorLabelDisplayColor(for: first.id))
        XCTAssertFalse(model.canClearTrackColorLabel(for: first.id))
        XCTAssertEqual(model.libraryColorLabelFilterMenuTitle, "Color Label")
        XCTAssertEqual(model.visibleTracks.count, 3)
    }

    func testSettingAColorLabelShowsItOnTheTrackAndSavesIt() {
        let store = InMemoryTrackColorLabelStore()
        let model = makeModel(store: store)
        XCTAssertTrue(model.setTrackColorLabel(.green, for: first.id))
        XCTAssertEqual(model.trackColorLabel(for: first.id), .green)
        XCTAssertEqual(model.trackColorLabelDisplayColor(for: first.id), Color.green)
        XCTAssertEqual(model.trackColorLabelHelp(for: first.id), "Color label: Green")
        XCTAssertEqual(model.trackColorLabelChoiceTitle(.green, for: first.id), "Green (Current)")
        XCTAssertTrue(model.canClearTrackColorLabel(for: first.id))
        XCTAssertEqual(store.savedSettings.assignments, [TrackColorLabelAssignment(trackID: first.id, color: .green)])
        XCTAssertFalse(model.setTrackColorLabel(.green, for: first.id))
    }

    func testLabelingAnUnknownTrackReportsAnError() {
        let model = makeModel()
        XCTAssertFalse(model.setTrackColorLabel(.red, for: UUID()))
        XCTAssertEqual(model.trackColorLabelErrorText, "That track is no longer in the library")
    }

    func testRemovingAColorLabelClearsTheTrack() {
        let model = makeModel()
        model.setTrackColorLabel(.purple, for: second.id)
        XCTAssertTrue(model.clearTrackColorLabel(for: second.id))
        XCTAssertNil(model.trackColorLabel(for: second.id))
        XCTAssertFalse(model.clearTrackColorLabel(for: second.id))
    }

    func testColorFilterShowsOnlyTracksWithTheChosenLabelAndPersists() {
        let store = InMemoryTrackColorLabelStore()
        let model = makeModel(store: store)
        model.setTrackColorLabel(.blue, for: first.id)
        model.setTrackColorLabel(.blue, for: third.id)
        XCTAssertTrue(model.setLibraryColorLabelFilter(.color(.blue)))
        XCTAssertEqual(Set(model.visibleTracks.map(\.id)), [first.id, third.id])
        XCTAssertEqual(model.libraryColorLabelFilterMenuTitle, "Color: Blue")
        XCTAssertEqual(store.savedSettings.filter, .color(.blue))
        XCTAssertTrue(model.setLibraryColorLabelFilter(.unlabeled))
        XCTAssertEqual(model.visibleTracks.map(\.id), [second.id])
        XCTAssertTrue(model.resetLibraryColorLabelFilter())
        XCTAssertEqual(model.visibleTracks.count, 3)
    }

    func testFilterOptionTitlesIncludeMatchingTrackCounts() {
        let model = makeModel()
        model.setTrackColorLabel(.red, for: first.id)
        XCTAssertEqual(model.libraryColorLabelFilterOptionTitle(.color(.red)), "Red (1)")
        XCTAssertEqual(model.libraryColorLabelFilterOptionTitle(.unlabeled), "No Color Label (2)")
        XCTAssertEqual(model.libraryColorLabelFilterOptionTitle(.anyLabel), "Any Color Label (3)")
    }

    func testEmptyFilterExplainsWhichColorHasNoTracks() {
        let model = makeModel()
        model.setLibraryColorLabelFilter(.color(.yellow))
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertEqual(model.libraryColorLabelFilterEmptyText, "No tracks labeled Yellow")
        model.setLibraryColorLabelFilter(.unlabeled)
        model.setTrackColorLabel(.red, for: first.id)
        model.setTrackColorLabel(.red, for: second.id)
        model.setTrackColorLabel(.red, for: third.id)
        XCTAssertEqual(model.libraryColorLabelFilterEmptyText, "No tracks without a color label")
    }

    func testRenamingAColorChangesMenusAndHelp() {
        let store = InMemoryTrackColorLabelStore()
        let model = makeModel(store: store)
        model.setTrackColorLabel(.orange, for: first.id)
        XCTAssertTrue(model.renameTrackColorLabel(.orange, to: "  Commute  "))
        XCTAssertEqual(model.trackColorLabelName(for: .orange), "Commute")
        XCTAssertEqual(model.trackColorLabelHelp(for: first.id), "Color label: Commute")
        XCTAssertEqual(model.libraryColorLabelFilterTitle(.color(.orange)), "Commute")
        XCTAssertEqual(model.trackColorLabelStatusText, "Renamed Orange to Commute")
        XCTAssertEqual(store.savedSettings.customNames, ["orange": "Commute"])
        XCTAssertFalse(model.renameTrackColorLabel(.orange, to: "Commute"))
        XCTAssertTrue(model.hasCustomTrackColorLabelNames)
        XCTAssertTrue(model.resetTrackColorLabelNames())
        XCTAssertEqual(model.trackColorLabelName(for: .orange), "Orange")
    }

    func testClearingAllColorLabelsKeepsCustomNames() {
        let model = makeModel()
        model.setTrackColorLabel(.gray, for: first.id)
        model.setTrackColorLabel(.gray, for: second.id)
        model.renameTrackColorLabel(.gray, to: "Archive")
        XCTAssertEqual(model.labeledTrackCount, 2)
        XCTAssertTrue(model.clearAllTrackColorLabels())
        XCTAssertEqual(model.labeledTrackCount, 0)
        XCTAssertEqual(model.trackColorLabelStatusText, "Cleared 2 color labels")
        XCTAssertEqual(model.trackColorLabelName(for: .gray), "Archive")
        XCTAssertFalse(model.clearAllTrackColorLabels())
    }

    func testSavedLabelsAndFilterAreRestoredOnLaunch() {
        let store = InMemoryTrackColorLabelStore(settings: TrackColorLabelSettings(
            assignments: [TrackColorLabelAssignment(trackID: second.id, color: .purple)],
            customNames: ["purple": "Night"],
            filter: .color(.purple)
        ))
        let model = makeModel(store: store)
        XCTAssertEqual(model.trackColorLabel(for: second.id), .purple)
        XCTAssertEqual(model.visibleTracks.map(\.id), [second.id])
        XCTAssertEqual(model.libraryColorLabelFilterMenuTitle, "Color: Night")
    }

    func testRecoveryWarningFromTheStoreIsShownAndCanBeDismissed() {
        let store = InMemoryTrackColorLabelStore(simulatedRecoveryWarning: "Color label settings were corrupted and reset.")
        let model = makeModel(store: store)
        XCTAssertEqual(model.trackColorLabelRecoveryWarningText, "Color label settings were corrupted and reset.")
        model.dismissTrackColorLabelRecoveryWarning()
        XCTAssertNil(model.trackColorLabelRecoveryWarningText)
    }

    func testNamesEditorPresentationToggles() {
        let model = makeModel()
        model.presentTrackColorLabelNamesEditor()
        XCTAssertTrue(model.isTrackColorLabelNamesEditorPresented)
        model.dismissTrackColorLabelNamesEditor()
        XCTAssertFalse(model.isTrackColorLabelNamesEditorPresented)
    }
}
