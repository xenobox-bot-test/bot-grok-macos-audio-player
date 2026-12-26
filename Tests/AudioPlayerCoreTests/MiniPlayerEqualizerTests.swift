import XCTest
@testable import AudioPlayerCore

final class MiniPlayerEqualizerTests: XCTestCase {
    func testChoicesListBuiltInAndCustomPresetsAndMarkTheEffectiveOne() {
        let custom = AudioEQPreset(name: "Commute", bands: [], voiceBoostEnabled: true)
        let preferences = AudioEQPreferences(isEnabled: true, globalPresetID: custom.id, customPresets: [custom])
        let choices = MiniPlayerEqualizerMath.choices(preferences: preferences, effectivePresetID: custom.id)
        XCTAssertEqual(choices.count, AudioEQPreset.builtInPresets.count + 1)
        XCTAssertEqual(choices.filter(\.isSelected).map(\.name), ["Commute"])
        XCTAssertEqual(choices.last?.voiceBoostEnabled, true)
    }

    func testNoChoiceIsSelectedWhileTheEqualizerIsBypassed() {
        let preferences = AudioEQPreferences(isEnabled: false, globalPresetID: AudioEQPreset.bassBoost.id)
        let choices = MiniPlayerEqualizerMath.choices(preferences: preferences, effectivePresetID: AudioEQPreset.flat.id)
        XCTAssertTrue(choices.allSatisfy { !$0.isSelected })
    }

    func testBadgeShowsOffFlatOrThePresetName() {
        XCTAssertEqual(MiniPlayerEqualizerText.badgeText(enabled: false, preset: .bassBoost), "EQ Off")
        XCTAssertEqual(MiniPlayerEqualizerText.badgeText(enabled: true, preset: .flat), "EQ")
        XCTAssertEqual(MiniPlayerEqualizerText.badgeText(enabled: true, preset: .voiceClarity), "Voice Clarity")
    }

    func testHighlightAppearsOnlyWhenAnEnabledPresetChangesTheSound() {
        XCTAssertFalse(MiniPlayerEqualizerMath.isHighlighted(enabled: false, preset: .bassBoost))
        XCTAssertFalse(MiniPlayerEqualizerMath.isHighlighted(enabled: true, preset: .flat))
        XCTAssertTrue(MiniPlayerEqualizerMath.isHighlighted(enabled: true, preset: .podcastDeMud))
    }

    func testScopeFollowsTheShowOnlyWhenTheShowRemembersAnEQ() {
        var preferences = AudioEQPreferences.standard
        XCTAssertEqual(MiniPlayerEqualizerMath.scope(showKey: "album:daily show", showName: "Daily Show", preferences: preferences), .global)
        preferences.showAssignments = [ShowEQAssignment(showKey: "album:daily show", showName: "Daily Show", presetID: AudioEQPreset.lateNight.id, updatedAt: Date())]
        XCTAssertEqual(
            MiniPlayerEqualizerMath.scope(showKey: "album:daily show", showName: "Daily Show", preferences: preferences),
            .show(key: "album:daily show", name: "Daily Show")
        )
        XCTAssertEqual(MiniPlayerEqualizerMath.scope(showKey: nil, showName: nil, preferences: preferences), .global)
        XCTAssertTrue(MiniPlayerEqualizerMath.showHasRememberedEQ(showKey: "album:daily show", preferences: preferences))
        XCTAssertFalse(MiniPlayerEqualizerMath.showHasRememberedEQ(showKey: "album:other", preferences: preferences))
    }

    func testVoiceBoostCounterpartKeepsBandsAndFlipsOnlyVoiceBoost() {
        let preferences = AudioEQPreferences.standard
        XCTAssertNil(MiniPlayerEqualizerMath.voiceBoostCounterpart(of: .voiceClarity, voiceBoost: false, in: preferences))
        let variant = AudioEQPreset(
            name: "Voice Clarity No Voice Boost",
            bands: AudioEQPreset.voiceClarity.bands,
            preampDB: AudioEQPreset.voiceClarity.preampDB,
            voiceBoostEnabled: false,
            loudnessNormalizationEnabled: true
        )
        var withVariant = preferences
        withVariant.customPresets = [variant]
        XCTAssertEqual(MiniPlayerEqualizerMath.voiceBoostCounterpart(of: .voiceClarity, voiceBoost: false, in: withVariant)?.id, variant.id)
        XCTAssertEqual(MiniPlayerEqualizerMath.voiceBoostCounterpart(of: variant, voiceBoost: true, in: withVariant)?.id, AudioEQPreset.voiceClarity.id)
    }

    func testVoiceBoostVariantNameAvoidsExistingNames() {
        var preferences = AudioEQPreferences.standard
        XCTAssertEqual(
            MiniPlayerEqualizerMath.availableVoiceBoostVariantName(baseName: "Flat", voiceBoost: true, in: preferences),
            "Flat Voice Boost"
        )
        preferences.customPresets = [AudioEQPreset(name: "flat voice boost", bands: [])]
        XCTAssertEqual(
            MiniPlayerEqualizerMath.availableVoiceBoostVariantName(baseName: "Flat", voiceBoost: true, in: preferences),
            "Flat Voice Boost 2"
        )
        XCTAssertEqual(
            MiniPlayerEqualizerMath.availableVoiceBoostVariantName(baseName: "Bass Boost", voiceBoost: false, in: preferences),
            "Bass Boost No Voice Boost"
        )
    }

    func testSourceNoteAndButtonHelpDescribeTheEqualizerState() {
        XCTAssertEqual(MiniPlayerEqualizerText.sourceNote(enabled: false, source: .bypassed), "The equalizer is bypassed")
        XCTAssertEqual(MiniPlayerEqualizerText.sourceNote(enabled: true, source: .globalDefault), "Using the default EQ")
        XCTAssertEqual(MiniPlayerEqualizerText.sourceNote(enabled: true, source: .showOverride(showName: "Daily Show")), "Using the EQ remembered for Daily Show")
        XCTAssertEqual(MiniPlayerEqualizerText.buttonHelp(enabled: true, preset: .lateNight, voiceBoost: true), "Equalizer, Late Night, Voice Boost on")
        XCTAssertEqual(MiniPlayerEqualizerText.buttonHelp(enabled: false, preset: .flat, voiceBoost: false), "Equalizer, off")
    }

    func testStatusTextsNameThePresetAndTheShow() {
        XCTAssertEqual(MiniPlayerEqualizerText.presetChangedStatus(presetName: "Bass Boost", scope: .global), "EQ set to Bass Boost from the Mini Player")
        XCTAssertEqual(MiniPlayerEqualizerText.presetChangedStatus(presetName: "Bass Boost", scope: .show(key: "k", name: "Daily Show")), "Daily Show now uses Bass Boost")
        XCTAssertEqual(MiniPlayerEqualizerText.rememberShowTitle(showName: "Daily Show", presetName: "Late Night"), "Remember Late Night for Daily Show")
        XCTAssertEqual(MiniPlayerEqualizerText.forgotShowStatus(showName: "Daily Show", presetName: "Flat"), "Daily Show uses the default EQ again, Flat")
    }
}
