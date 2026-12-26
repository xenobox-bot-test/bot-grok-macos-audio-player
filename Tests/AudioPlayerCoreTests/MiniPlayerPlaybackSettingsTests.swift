import XCTest
@testable import AudioPlayerCore

final class MiniPlayerPlaybackSettingsTests: XCTestCase {
    func testChoicesListTheQuickPresetsAndMarkTheCurrentSpeed() {
        let choices = MiniPlayerPlaybackSettingsMath.choices(current: 1.25)
        XCTAssertEqual(choices.map(\.rate), [0.75, 1.0, 1.25, 1.5, 1.75, 2.0])
        XCTAssertEqual(choices.map(\.label), ["0.75x", "1.0x", "1.25x", "1.5x", "1.75x", "2.0x"])
        XCTAssertEqual(choices.filter(\.isSelected).map(\.rate), [1.25])
    }

    func testNoChoiceIsSelectedWhenTheSpeedIsBetweenPresets() {
        XCTAssertTrue(MiniPlayerPlaybackSettingsMath.choices(current: 0.5).allSatisfy { !$0.isSelected })
    }

    func testSlowerMovesToThePreviousBuiltInStep() {
        XCTAssertEqual(MiniPlayerPlaybackSettingsMath.slowerRate(from: 1.5), 1.25)
        XCTAssertEqual(MiniPlayerPlaybackSettingsMath.slowerRate(from: 0.75), 0.5)
    }

    func testSlowerFromASpeedBetweenStepsLandsOnTheStepBelow() {
        XCTAssertEqual(MiniPlayerPlaybackSettingsMath.slowerRate(from: 1.1), 1.0)
    }

    func testSlowerStopsAtTheSlowestSpeed() {
        XCTAssertNil(MiniPlayerPlaybackSettingsMath.slowerRate(from: 0.5))
    }

    func testFasterMovesToTheNextBuiltInStep() {
        XCTAssertEqual(MiniPlayerPlaybackSettingsMath.fasterRate(from: 1.0), 1.25)
        XCTAssertEqual(MiniPlayerPlaybackSettingsMath.fasterRate(from: 1.1), 1.25)
    }

    func testFasterStopsAtTheFastestSpeed() {
        XCTAssertNil(MiniPlayerPlaybackSettingsMath.fasterRate(from: 2.0))
    }

    func testHighlightAppearsWhenSpeedIsNotNormalOrSilenceSkipIsOn() {
        XCTAssertFalse(MiniPlayerPlaybackSettingsMath.isHighlighted(rate: 1.0, silenceSkipping: false))
        XCTAssertTrue(MiniPlayerPlaybackSettingsMath.isHighlighted(rate: 1.5, silenceSkipping: false))
        XCTAssertTrue(MiniPlayerPlaybackSettingsMath.isHighlighted(rate: 1.0, silenceSkipping: true))
    }

    func testBadgeAddsSkipOnlyWhenSilenceSkipIsOn() {
        XCTAssertEqual(MiniPlayerPlaybackSettingsText.badgeText(rate: 1.25, silenceSkipping: false), "1.25x")
        XCTAssertEqual(MiniPlayerPlaybackSettingsText.badgeText(rate: 1.25, silenceSkipping: true), "1.25x Skip")
    }

    func testButtonHelpNamesTheSpeedAndSilenceSkipState() {
        XCTAssertEqual(MiniPlayerPlaybackSettingsText.buttonHelp(rate: 1.0, silenceSkipping: false), "Playback Settings, 1.0x, Skip Silence off")
        XCTAssertEqual(MiniPlayerPlaybackSettingsText.buttonHelp(rate: 1.75, silenceSkipping: true), "Playback Settings, 1.75x, Skip Silence on")
    }

    func testStatusTextsNameTheChosenSpeed() {
        XCTAssertEqual(MiniPlayerPlaybackSettingsText.speedChangedStatus(rate: 1.5), "Speed set to 1.5x from the Mini Player")
        XCTAssertEqual(MiniPlayerPlaybackSettingsText.speedAlreadyStatus(rate: 2.0), "Speed is already 2.0x")
        XCTAssertEqual(MiniPlayerPlaybackSettingsText.silenceSkipStatus(enabled: true), "Skip Silence turned on from the Mini Player")
        XCTAssertEqual(MiniPlayerPlaybackSettingsText.silenceSkipStatus(enabled: false), "Skip Silence turned off from the Mini Player")
    }

    func testRememberShowTextsNameTheShowAndSpeed() {
        XCTAssertEqual(MiniPlayerPlaybackSettingsText.rememberShowTitle(showName: "Daily", rate: 1.5), "Remember 1.5x for Daily")
        XCTAssertEqual(MiniPlayerPlaybackSettingsText.rememberShowTitle(showName: nil, rate: 1.5), "Remember 1.5x for this show")
        XCTAssertEqual(MiniPlayerPlaybackSettingsText.rememberedShowStatus(showName: "Daily", rate: 1.5), "Daily will play at 1.5x from now on")
        XCTAssertEqual(MiniPlayerPlaybackSettingsText.rememberedShowNote(showName: "Daily", rate: 0.75), "Daily remembers 0.75x")
    }
}
