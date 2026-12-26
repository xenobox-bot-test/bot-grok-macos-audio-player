import XCTest
@testable import AudioPlayerCore

final class MiniPlayerShowPreferencesTests: XCTestCase {
    private func state(
        hasTrack: Bool = true,
        showName: String? = "Daily Show",
        currentSpeed: Float = 1.0,
        rememberedSpeed: Float? = nil,
        intro: TimeInterval = 0,
        outro: TimeInterval = 0,
        silenceEnabled: Bool = false,
        silenceRemembered: Bool = false,
        backward: Int = 15,
        forward: Int = 15,
        skipRemembered: Bool = false,
        volume: Float = 1,
        rememberedVolume: Float? = nil
    ) -> MiniPlayerShowPreferencesState {
        MiniPlayerShowPreferencesState(
            hasTrack: hasTrack,
            showName: showName,
            currentSpeed: currentSpeed,
            rememberedSpeed: rememberedSpeed,
            defaultSpeed: 1.0,
            introSeconds: intro,
            outroSeconds: outro,
            silenceEnabled: silenceEnabled,
            silenceRemembered: silenceRemembered,
            defaultSilenceEnabled: false,
            backwardSkipSeconds: backward,
            forwardSkipSeconds: forward,
            skipIntervalsRemembered: skipRemembered,
            defaultBackwardSkipSeconds: 15,
            defaultForwardSkipSeconds: 15,
            volume: volume,
            rememberedVolume: rememberedVolume,
            defaultVolume: 1
        )
    }

    func testBadgeCountsEachRememberedPreferenceAndHighlightsOnlyWhenSomethingIsRemembered() {
        XCTAssertEqual(MiniPlayerShowPreferences.badgeText(state()), "Show")
        XCTAssertFalse(MiniPlayerShowPreferences.isHighlighted(state()))
        let two = state(rememberedSpeed: 1.5, rememberedVolume: 0.5)
        XCTAssertEqual(MiniPlayerShowPreferences.rememberedCount(two), 2)
        XCTAssertEqual(MiniPlayerShowPreferences.badgeText(two), "Show 2")
        XCTAssertTrue(MiniPlayerShowPreferences.isHighlighted(two))
        let all = state(rememberedSpeed: 1.25, intro: 30, silenceRemembered: true, skipRemembered: true, rememberedVolume: 0.75)
        XCTAssertEqual(MiniPlayerShowPreferences.rememberedCount(all), 5)
        XCTAssertEqual(MiniPlayerShowPreferences.badgeText(all), "Show 5")
        XCTAssertEqual(MiniPlayerShowPreferences.rememberedCount(state(showName: nil, rememberedSpeed: 1.5)), 0)
    }

    func testSummaryAndTitleNameTheShowOrExplainWhyPreferencesAreUnavailable() {
        XCTAssertEqual(MiniPlayerShowPreferences.title(state()), "Daily Show Preferences")
        XCTAssertEqual(MiniPlayerShowPreferences.summaryText(state()), "Daily Show uses the default settings for every preference")
        XCTAssertEqual(MiniPlayerShowPreferences.summaryText(state(outro: 60)), "Daily Show remembers 1 of 5 preferences")
        XCTAssertEqual(MiniPlayerShowPreferences.summaryText(state(hasTrack: false, showName: nil)), "Play an episode to see its show preferences")
        XCTAssertEqual(MiniPlayerShowPreferences.summaryText(state(showName: nil)), "This track does not belong to a show")
        XCTAssertEqual(MiniPlayerShowPreferences.buttonHelp(state(rememberedSpeed: 1.5)), "Show preferences for Daily Show, 1 of 5 remembered")
        XCTAssertEqual(MiniPlayerShowPreferences.buttonHelp(state(showName: nil)), "This track does not belong to a show")
    }

    func testDetailLinesSayWhetherEachValueIsRememberedForTheShowOrComesFromTheDefault() {
        XCTAssertEqual(MiniPlayerShowPreferences.speedText(state(currentSpeed: 1.5, rememberedSpeed: 1.5)), "1.5x, remembered for this show")
        XCTAssertEqual(MiniPlayerShowPreferences.speedText(state(currentSpeed: 1.25, rememberedSpeed: 1.5)), "Playing at 1.25x, this show remembers 1.5x")
        XCTAssertEqual(MiniPlayerShowPreferences.speedText(state()), "1.0x, default 1.0x")
        XCTAssertEqual(MiniPlayerShowPreferences.trimText(state()), "No intro or outro skip")
        XCTAssertEqual(MiniPlayerShowPreferences.trimText(state(intro: 30, outro: 90)), "Skips intro 0:30, outro 1:30")
        XCTAssertEqual(MiniPlayerShowPreferences.silenceText(state(silenceEnabled: true, silenceRemembered: true)), "On, remembered for this show")
        XCTAssertEqual(MiniPlayerShowPreferences.silenceText(state()), "Off, default off")
        XCTAssertEqual(MiniPlayerShowPreferences.skipIntervalsText(state(backward: 10, forward: 30, skipRemembered: true)), "Back 10s, forward 30s, remembered for this show")
        XCTAssertEqual(MiniPlayerShowPreferences.skipIntervalsText(state()), "Back 15s, forward 15s, default back 15s, forward 15s")
        XCTAssertEqual(MiniPlayerShowPreferences.volumeText(state(volume: 0.5, rememberedVolume: 0.5)), "50%, remembered for this show")
        XCTAssertEqual(MiniPlayerShowPreferences.volumeText(state(volume: 0.75, rememberedVolume: 0.5)), "Playing at 75%, this show remembers 50%")
        XCTAssertEqual(MiniPlayerShowPreferences.trimPresetTitle(0), "Off")
        XCTAssertEqual(MiniPlayerShowPreferences.trimPresetTitle(60), "1:00")
    }
}
