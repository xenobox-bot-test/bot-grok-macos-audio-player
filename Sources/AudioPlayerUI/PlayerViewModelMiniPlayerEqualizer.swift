import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public var miniPlayerEqualizerStatusText: String? {
        guard let status = storedMiniPlayerEqualizerStatus else { return nil }
        guard status.preferences == audioEQPreferences else { return nil }
        guard status.trackID == currentTrack?.id else { return nil }
        return status.text
    }

    func recordMiniPlayerEqualizerStatus(_ text: String) {
        storedMiniPlayerEqualizerStatus = (audioEQPreferences, currentTrack?.id, text)
    }

    public var isMiniPlayerEqualizerEnabled: Bool {
        audioEQPreferences.isEnabled
    }

    public var miniPlayerEqualizerPreset: AudioEQPreset {
        effectiveAudioEQForCurrentTrack.preset
    }

    public var isMiniPlayerVoiceBoostOn: Bool {
        audioEQPreferences.isEnabled && miniPlayerEqualizerPreset.voiceBoostEnabled
    }

    public var miniPlayerEQChoices: [MiniPlayerEQChoice] {
        MiniPlayerEqualizerMath.choices(preferences: audioEQPreferences, effectivePresetID: miniPlayerEqualizerPreset.id)
    }

    public var miniPlayerEqualizerBadgeText: String {
        MiniPlayerEqualizerText.badgeText(enabled: audioEQPreferences.isEnabled, preset: miniPlayerEqualizerPreset)
    }

    public var miniPlayerEqualizerIsHighlighted: Bool {
        MiniPlayerEqualizerMath.isHighlighted(enabled: audioEQPreferences.isEnabled, preset: miniPlayerEqualizerPreset)
    }

    public var miniPlayerEqualizerButtonHelp: String {
        MiniPlayerEqualizerText.buttonHelp(
            enabled: audioEQPreferences.isEnabled,
            preset: miniPlayerEqualizerPreset,
            voiceBoost: isMiniPlayerVoiceBoostOn
        )
    }

    public var miniPlayerEqualizerCurrentPresetText: String {
        MiniPlayerEqualizerText.currentPresetText(enabled: audioEQPreferences.isEnabled, preset: miniPlayerEqualizerPreset)
    }

    public var miniPlayerEqualizerSourceNote: String {
        let resolution = effectiveAudioEQForCurrentTrack
        return MiniPlayerEqualizerText.sourceNote(enabled: audioEQPreferences.isEnabled, source: resolution.source)
    }

    var miniPlayerEqualizerScope: MiniPlayerEQScope {
        MiniPlayerEqualizerMath.scope(showKey: currentShowKey, showName: currentShowName, preferences: audioEQPreferences)
    }

    public var currentShowHasRememberedMiniPlayerEQ: Bool {
        MiniPlayerEqualizerMath.showHasRememberedEQ(showKey: currentShowKey, preferences: audioEQPreferences)
    }

    public var canRememberMiniPlayerEQForShow: Bool {
        currentShowKey != nil && currentShowName != nil
    }

    public var miniPlayerRememberEQTitle: String {
        MiniPlayerEqualizerText.rememberShowTitle(showName: currentShowName, presetName: miniPlayerEqualizerPreset.name)
    }

    public var miniPlayerForgetEQTitle: String {
        MiniPlayerEqualizerText.forgetShowTitle(showName: currentShowName)
    }

    @discardableResult
    func applyMiniPlayerEQPreset(_ preset: AudioEQPreset) -> MiniPlayerEQScope {
        let scope = miniPlayerEqualizerScope
        switch scope {
        case .global:
            audioEQPreferences.globalPresetID = preset.id
        case .show(let key, let name):
            if case .success(let updated) = AudioEQEngine.assignShowPreset(
                showKey: key,
                showName: name,
                presetID: preset.id,
                in: audioEQPreferences
            ) {
                audioEQPreferences = updated
            }
        }
        audioEQPreferences.isEnabled = true
        persistAudioEQPreferences()
        return scope
    }

    @discardableResult
    public func setMiniPlayerEqualizerEnabled(_ enabled: Bool) -> Bool {
        guard enabled != audioEQPreferences.isEnabled else { return false }
        audioEQPreferences.isEnabled = enabled
        persistAudioEQPreferences()
        recordMiniPlayerEqualizerStatus(enabled ? MiniPlayerEqualizerText.enabledStatus : MiniPlayerEqualizerText.disabledStatus)
        touch()
        return true
    }

    @discardableResult
    public func chooseMiniPlayerEQPreset(_ id: UUID) -> Bool {
        guard let preset = AudioEQEngine.preset(id: id, in: audioEQPreferences) else { return false }
        if audioEQPreferences.isEnabled && preset.id == miniPlayerEqualizerPreset.id {
            recordMiniPlayerEqualizerStatus(MiniPlayerEqualizerText.presetAlreadyStatus(presetName: preset.name))
            touch()
            return false
        }
        let scope = applyMiniPlayerEQPreset(preset)
        recordMiniPlayerEqualizerStatus(MiniPlayerEqualizerText.presetChangedStatus(presetName: preset.name, scope: scope))
        touch()
        return true
    }

    @discardableResult
    public func setMiniPlayerVoiceBoost(_ enabled: Bool) -> Bool {
        let current = miniPlayerEqualizerPreset
        if current.voiceBoostEnabled == enabled {
            return false
        }
        let target: AudioEQPreset
        if !current.isBuiltIn,
           case .success(let updated) = AudioEQEngine.updateCustomPreset(
               id: current.id,
               name: current.name,
               bands: current.bands,
               preampDB: current.preampDB,
               voiceBoostEnabled: enabled,
               monoDownmixEnabled: current.monoDownmixEnabled,
               loudnessNormalizationEnabled: current.loudnessNormalizationEnabled,
               existing: audioEQPreferences
           ) {
            if let index = audioEQPreferences.customPresets.firstIndex(where: { $0.id == current.id }) {
                audioEQPreferences.customPresets[index] = updated
            }
            target = updated
        } else if let counterpart = MiniPlayerEqualizerMath.voiceBoostCounterpart(of: current, voiceBoost: enabled, in: audioEQPreferences) {
            target = counterpart
        } else {
            let name = MiniPlayerEqualizerMath.availableVoiceBoostVariantName(
                baseName: current.name,
                voiceBoost: enabled,
                in: audioEQPreferences
            )
            guard case .success(let created) = AudioEQEngine.createCustomPreset(
                name: name,
                bands: current.bands,
                preampDB: current.preampDB,
                voiceBoostEnabled: enabled,
                monoDownmixEnabled: current.monoDownmixEnabled,
                loudnessNormalizationEnabled: current.loudnessNormalizationEnabled,
                existing: audioEQPreferences
            ) else { return false }
            audioEQPreferences.customPresets.append(created)
            target = created
        }
        _ = applyMiniPlayerEQPreset(target)
        recordMiniPlayerEqualizerStatus(MiniPlayerEqualizerText.voiceBoostStatus(enabled: enabled, presetName: target.name))
        touch()
        return true
    }

    @discardableResult
    public func rememberMiniPlayerEQForShow() -> Bool {
        guard let key = currentShowKey, let name = currentShowName else {
            recordMiniPlayerEqualizerStatus(MiniPlayerEqualizerText.rememberNeedsShow)
            touch()
            return false
        }
        let preset = miniPlayerEqualizerPreset
        guard case .success(let updated) = AudioEQEngine.assignShowPreset(
            showKey: key,
            showName: name,
            presetID: preset.id,
            in: audioEQPreferences
        ) else { return false }
        audioEQPreferences = updated
        persistAudioEQPreferences()
        recordMiniPlayerEqualizerStatus(MiniPlayerEqualizerText.rememberedShowStatus(showName: name, presetName: preset.name))
        touch()
        return true
    }

    @discardableResult
    public func forgetMiniPlayerEQForShow() -> Bool {
        guard let key = currentShowKey, let name = currentShowName, currentShowHasRememberedMiniPlayerEQ else { return false }
        audioEQPreferences = AudioEQEngine.clearShowPreset(showKey: key, in: audioEQPreferences)
        persistAudioEQPreferences()
        let presetName = miniPlayerEqualizerPreset.name
        recordMiniPlayerEqualizerStatus(MiniPlayerEqualizerText.forgotShowStatus(showName: name, presetName: presetName))
        touch()
        return true
    }

    public func dismissMiniPlayerEqualizerStatus() {
        guard storedMiniPlayerEqualizerStatus != nil else { return }
        storedMiniPlayerEqualizerStatus = nil
        touch()
    }
}
