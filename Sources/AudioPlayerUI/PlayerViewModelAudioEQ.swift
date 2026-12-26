import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var audioEQButtonTitle: String {
        guard audioEQPreferences.isEnabled else { return "EQ (Off)" }
        let effective = effectiveAudioEQForCurrentTrack
        return effective.preset.id == AudioEQPreset.flat.id ? "EQ" : "EQ: \(effective.preset.name)"
    }

    public var allAudioEQPresets: [AudioEQPreset] {
        AudioEQEngine.allPresets(in: audioEQPreferences)
    }

    public var selectedGlobalAudioEQPreset: AudioEQPreset {
        AudioEQEngine.preset(id: audioEQPreferences.globalPresetID, in: audioEQPreferences) ?? .flat
    }

    public var effectiveAudioEQForCurrentTrack: AudioEQResolution {
        let showKey = currentTrack.flatMap { ShowIdentity.key(for: $0) }
        let showName = currentTrack.flatMap { ShowIdentity.name(for: $0) }
        return AudioEQEngine.resolveEffectiveEQ(
            forShowKey: showKey,
            showName: showName,
            preferences: audioEQPreferences
        )
    }

    public var audioEQAvailableShows: [(key: String, name: String)] {
        var seen: [String: String] = [:]
        for track in library where !isTrackHidden(track.id) {
            guard let key = ShowIdentity.key(for: track),
                  let name = ShowIdentity.name(for: track) else { continue }
            if seen[key] == nil {
                seen[key] = name
            }
        }
        return seen
            .map { (key: $0.key, name: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func presentAudioEQ() {
        audioEQErrorText = nil
        audioEQStatusText = nil
        isAudioEQPresented = true
        touch()
    }

    public func closeAudioEQ() {
        isAudioEQPresented = false
    }

    public func setAudioEQEnabled(_ enabled: Bool) {
        audioEQPreferences.isEnabled = enabled
        persistAudioEQPreferences()
        audioEQErrorText = nil
        audioEQStatusText = enabled ? "Audio Equalizer enabled." : "Audio Equalizer bypassed."
        touch()
    }

    @discardableResult
    public func selectGlobalAudioEQPreset(id: UUID) -> Bool {
        guard let preset = AudioEQEngine.preset(id: id, in: audioEQPreferences) else {
            audioEQStatusText = nil
            audioEQErrorText = AudioEQError.presetNotFound.localizedDescription
            touch()
            return false
        }
        audioEQPreferences.globalPresetID = preset.id
        persistAudioEQPreferences()
        audioEQErrorText = nil
        audioEQStatusText = "Global EQ set to \(preset.name)."
        touch()
        return true
    }

    @discardableResult
    public func createCustomAudioEQPreset(
        name: String,
        bands: [AudioEQBandGain],
        preampDB: Double = 0,
        voiceBoostEnabled: Bool = false,
        monoDownmixEnabled: Bool = false,
        loudnessNormalizationEnabled: Bool = false,
        activateGlobally: Bool = true
    ) -> AudioEQPreset? {
        switch AudioEQEngine.createCustomPreset(
            name: name,
            bands: bands,
            preampDB: preampDB,
            voiceBoostEnabled: voiceBoostEnabled,
            monoDownmixEnabled: monoDownmixEnabled,
            loudnessNormalizationEnabled: loudnessNormalizationEnabled,
            existing: audioEQPreferences
        ) {
        case .failure(let error):
            audioEQStatusText = nil
            audioEQErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let preset):
            audioEQPreferences.customPresets.append(preset)
            if activateGlobally {
                audioEQPreferences.globalPresetID = preset.id
            }
            persistAudioEQPreferences()
            audioEQErrorText = nil
            audioEQStatusText = "Saved custom EQ preset \(preset.name)."
            touch()
            return preset
        }
    }

    @discardableResult
    public func updateCustomAudioEQPreset(
        id: UUID,
        name: String,
        bands: [AudioEQBandGain],
        preampDB: Double,
        voiceBoostEnabled: Bool,
        monoDownmixEnabled: Bool,
        loudnessNormalizationEnabled: Bool
    ) -> AudioEQPreset? {
        switch AudioEQEngine.updateCustomPreset(
            id: id,
            name: name,
            bands: bands,
            preampDB: preampDB,
            voiceBoostEnabled: voiceBoostEnabled,
            monoDownmixEnabled: monoDownmixEnabled,
            loudnessNormalizationEnabled: loudnessNormalizationEnabled,
            existing: audioEQPreferences
        ) {
        case .failure(let error):
            audioEQStatusText = nil
            audioEQErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let updated):
            if let index = audioEQPreferences.customPresets.firstIndex(where: { $0.id == id }) {
                audioEQPreferences.customPresets[index] = updated
            }
            persistAudioEQPreferences()
            audioEQErrorText = nil
            audioEQStatusText = "Updated custom EQ preset \(updated.name)."
            touch()
            return updated
        }
    }

    @discardableResult
    public func duplicateAudioEQPreset(id: UUID, newName: String) -> AudioEQPreset? {
        switch AudioEQEngine.duplicatePreset(id: id, newName: newName, existing: audioEQPreferences) {
        case .failure(let error):
            audioEQStatusText = nil
            audioEQErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let duplicated):
            audioEQPreferences.customPresets.append(duplicated)
            audioEQPreferences.globalPresetID = duplicated.id
            persistAudioEQPreferences()
            audioEQErrorText = nil
            audioEQStatusText = "Duplicated preset as \(duplicated.name)."
            touch()
            return duplicated
        }
    }

    @discardableResult
    public func deleteCustomAudioEQPreset(id: UUID) -> Bool {
        switch AudioEQEngine.deleteCustomPreset(id: id, in: audioEQPreferences) {
        case .failure(let error):
            audioEQStatusText = nil
            audioEQErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            audioEQPreferences = updated
            persistAudioEQPreferences()
            audioEQErrorText = nil
            audioEQStatusText = "Deleted custom EQ preset."
            touch()
            return true
        }
    }

    @discardableResult
    public func assignAudioEQPreset(
        _ presetID: UUID,
        toShowKey showKey: String,
        showName: String,
        now: Date = Date()
    ) -> Bool {
        switch AudioEQEngine.assignShowPreset(
            showKey: showKey,
            showName: showName,
            presetID: presetID,
            in: audioEQPreferences,
            now: now
        ) {
        case .failure(let error):
            audioEQStatusText = nil
            audioEQErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            audioEQPreferences = updated
            persistAudioEQPreferences()
            let presetName = AudioEQEngine.preset(id: presetID, in: updated)?.name ?? "Preset"
            audioEQErrorText = nil
            audioEQStatusText = "Assigned \(presetName) to \(showName)."
            touch()
            return true
        }
    }

    public func clearAudioEQPreset(forShowKey showKey: String) {
        audioEQPreferences = AudioEQEngine.clearShowPreset(showKey: showKey, in: audioEQPreferences)
        persistAudioEQPreferences()
        audioEQErrorText = nil
        audioEQStatusText = "Cleared show EQ override."
        touch()
    }

    @discardableResult
    public func copyCustomAudioEQPresetsJSON() -> String? {
        switch AudioEQEngine.exportCustomPresetsJSON(from: audioEQPreferences) {
        case .failure(let error):
            audioEQStatusText = nil
            audioEQErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let json):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(json, forType: .string)
            audioEQErrorText = nil
            audioEQStatusText = "Copied \(audioEQPreferences.customPresets.count) custom EQ preset(s) as JSON."
            touch()
            return json
        }
    }

    @discardableResult
    public func importCustomAudioEQPresetsJSON(_ json: String) -> Int {
        switch AudioEQEngine.importCustomPresetsJSON(json, into: audioEQPreferences) {
        case .failure(let error):
            audioEQStatusText = nil
            audioEQErrorText = error.localizedDescription
            touch()
            return 0
        case .success(let result):
            audioEQPreferences = result.preferences
            persistAudioEQPreferences()
            audioEQErrorText = nil
            audioEQStatusText = "Imported \(result.importedCount) custom EQ preset(s)."
            touch()
            return result.importedCount
        }
    }

    func persistAudioEQPreferences() {
        guard libraryStore?.corruptionBackupURL == nil else { return }
        libraryStore?.saveAudioEQPreferences(audioEQPreferences)
    }
}
