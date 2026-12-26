import XCTest
@testable import AudioPlayerCore

final class AudioEqualizerTests: XCTestCase {
    func testBuiltInPresetsAndCanonicalBandOrdering() {
        XCTAssertEqual(AudioEQPreset.builtInPresets.count, 6)
        XCTAssertEqual(AudioEQPreset.flat.acousticSummary, "Flat (0.0 dB)")
        XCTAssertTrue(AudioEQPreset.voiceClarity.voiceBoostEnabled)

        let unordered = [
            AudioEQBandGain(frequency: .hz14000, gainDB: 3.0),
            AudioEQBandGain(frequency: .hz60, gainDB: -2.0)
        ]
        let canonical = AudioEQEngine.canonicalBands(from: unordered)
        XCTAssertEqual(canonical.map(\.frequency), AudioEQBandFrequency.allCases)
        XCTAssertEqual(canonical[0].gainDB, -2.0, accuracy: 0.001)
        XCTAssertEqual(canonical[1].gainDB, 0.0, accuracy: 0.001)
        XCTAssertEqual(canonical[4].gainDB, 3.0, accuracy: 0.001)
    }

    func testCreateUpdateDuplicateAndDeleteCustomPresetValidation() throws {
        var prefs = AudioEQPreferences.standard
        let validBands = [
            AudioEQBandGain(frequency: .hz60, gainDB: -4.0),
            AudioEQBandGain(frequency: .hz230, gainDB: -2.0),
            AudioEQBandGain(frequency: .hz910, gainDB: 2.0),
            AudioEQBandGain(frequency: .hz3600, gainDB: 4.0),
            AudioEQBandGain(frequency: .hz14000, gainDB: 1.0)
        ]

        if case .failure(let err) = AudioEQEngine.createCustomPreset(
            name: "   ",
            bands: validBands,
            existing: prefs
        ) {
            XCTAssertEqual(err, .emptyPresetName)
        } else {
            return XCTFail("Expected emptyPresetName")
        }

        if case .failure(let err) = AudioEQEngine.createCustomPreset(
            name: "voice clarity",
            bands: validBands,
            existing: prefs
        ) {
            XCTAssertEqual(err, .duplicatePresetName("voice clarity"))
        } else {
            return XCTFail("Expected duplicatePresetName")
        }

        if case .failure(let err) = AudioEQEngine.createCustomPreset(
            name: "Bad Bands",
            bands: [AudioEQBandGain(frequency: .hz60, gainDB: 0)],
            existing: prefs
        ) {
            XCTAssertEqual(err, .invalidBandCount(1))
        } else {
            return XCTFail("Expected invalidBandCount")
        }

        if case .failure(let err) = AudioEQEngine.createCustomPreset(
            name: "Bad Preamp",
            bands: validBands,
            preampDB: 18.0,
            existing: prefs
        ) {
            XCTAssertEqual(err, .preampOutOfRange(18.0))
        } else {
            return XCTFail("Expected preampOutOfRange")
        }

        let created = try AudioEQEngine.createCustomPreset(
            name: "Commute Podcast",
            bands: validBands,
            preampDB: 1.5,
            voiceBoostEnabled: true,
            monoDownmixEnabled: true,
            loudnessNormalizationEnabled: true,
            existing: prefs
        ).get()
        prefs.customPresets.append(created)
        prefs.globalPresetID = created.id

        let updated = try AudioEQEngine.updateCustomPreset(
            id: created.id,
            name: "Commute Speech",
            bands: validBands,
            preampDB: 0.5,
            voiceBoostEnabled: true,
            monoDownmixEnabled: false,
            loudnessNormalizationEnabled: true,
            existing: prefs
        ).get()
        prefs.customPresets[0] = updated
        XCTAssertEqual(updated.name, "Commute Speech")

        if case .failure(let err) = AudioEQEngine.deleteCustomPreset(id: AudioEQPreset.flat.id, in: prefs) {
            XCTAssertEqual(err, .builtInPresetImmutable)
        } else {
            return XCTFail("Expected builtInPresetImmutable")
        }

        let duplicated = try AudioEQEngine.duplicatePreset(
            id: AudioEQPreset.lateNight.id,
            newName: "Bedtime Copy",
            existing: prefs
        ).get()
        XCTAssertFalse(duplicated.isBuiltIn)
        XCTAssertEqual(duplicated.name, "Bedtime Copy")

        prefs = try AudioEQEngine.assignShowPreset(
            showKey: "album:swift",
            showName: "Swift Talk",
            presetID: updated.id,
            in: prefs
        ).get()
        XCTAssertEqual(prefs.showAssignments.count, 1)

        let afterDelete = try AudioEQEngine.deleteCustomPreset(id: updated.id, in: prefs).get()
        XCTAssertTrue(afterDelete.customPresets.isEmpty)
        XCTAssertTrue(afterDelete.showAssignments.isEmpty)
        XCTAssertEqual(afterDelete.globalPresetID, AudioEQPreset.flat.id)
    }

    func testEffectiveResolutionAndJSONRoundTrip() throws {
        var prefs = AudioEQPreferences.standard
        prefs.globalPresetID = AudioEQPreset.voiceClarity.id
        prefs = try AudioEQEngine.assignShowPreset(
            showKey: "album:deep",
            showName: "Deep Dive",
            presetID: AudioEQPreset.podcastDeMud.id,
            in: prefs
        ).get()

        let showRes = AudioEQEngine.resolveEffectiveEQ(
            forShowKey: "album:deep",
            showName: "Deep Dive",
            preferences: prefs
        )
        XCTAssertTrue(showRes.isActive)
        XCTAssertEqual(showRes.preset.id, AudioEQPreset.podcastDeMud.id)
        XCTAssertEqual(showRes.source, .showOverride(showName: "Deep Dive"))

        let globalRes = AudioEQEngine.resolveEffectiveEQ(
            forShowKey: "album:other",
            showName: "Other Show",
            preferences: prefs
        )
        XCTAssertEqual(globalRes.preset.id, AudioEQPreset.voiceClarity.id)
        XCTAssertEqual(globalRes.source, .globalDefault)

        prefs.isEnabled = false
        let bypassed = AudioEQEngine.resolveEffectiveEQ(
            forShowKey: "album:deep",
            showName: "Deep Dive",
            preferences: prefs
        )
        XCTAssertFalse(bypassed.isActive)
        XCTAssertEqual(bypassed.source, .bypassed)
        XCTAssertEqual(bypassed.preset.id, AudioEQPreset.flat.id)

        if case .failure(let err) = AudioEQEngine.exportCustomPresetsJSON(from: prefs) {
            XCTAssertEqual(err, .noCustomPresetsToExport)
        } else {
            return XCTFail("Expected noCustomPresetsToExport")
        }

        let custom = try AudioEQEngine.createCustomPreset(
            name: "Studio Vocal",
            bands: AudioEQPreset.voiceClarity.bands,
            preampDB: 2.0,
            voiceBoostEnabled: true,
            existing: prefs
        ).get()
        prefs.customPresets.append(custom)

        let json = try AudioEQEngine.exportCustomPresetsJSON(from: prefs).get()
        let imported = try AudioEQEngine.importCustomPresetsJSON(json, into: prefs).get()
        XCTAssertEqual(imported.importedCount, 1)
        XCTAssertEqual(imported.preferences.customPresets.count, 2)
        XCTAssertEqual(imported.preferences.customPresets[1].name, "Studio Vocal (2)")

        if case .failure = AudioEQEngine.importCustomPresetsJSON("not-json", into: prefs) {
        } else {
            return XCTFail("Expected importInvalidJSON")
        }

        let encoded = try JSONEncoder().encode(imported.preferences)
        let decoded = try JSONDecoder().decode(AudioEQPreferences.self, from: encoded)
        XCTAssertEqual(decoded, imported.preferences)
    }
}
