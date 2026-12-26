import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public var miniPlayerAudioOutputAvailable: Bool {
        audioOutputDeviceLister != nil
    }

    public var canRefreshMiniPlayerOutputDevices: Bool {
        audioOutputDeviceLister != nil
    }

    public var miniPlayerOutputDevices: [AudioOutputDevice] {
        availableOutputDevices
    }

    public var miniPlayerOutputUnavailableText: String? {
        guard audioOutputDeviceLister != nil else { return MiniPlayerAudioOutputBalanceText.outputUnavailable }
        guard !availableOutputDevices.isEmpty else { return MiniPlayerAudioOutputBalanceText.noDevices }
        return nil
    }

    public var miniPlayerOutputName: String {
        MiniPlayerAudioOutputBalance.outputName(
            followsSystemDefault: followsSystemDefaultOutput,
            isFallingBack: isAudioOutputFallingBack,
            selectionName: audioOutputSelection.deviceName,
            activeName: activeOutputDevice?.name
        )
    }

    public var miniPlayerAudioOutputBalanceSummaryText: String {
        MiniPlayerAudioOutputBalance.summaryText(volume: volume, isMuted: isMuted, balance: stereoBalance)
    }

    public var miniPlayerAudioOutputBalanceIsHighlighted: Bool {
        MiniPlayerAudioOutputBalance.isHighlighted(
            followsSystemDefault: followsSystemDefaultOutput,
            isFallingBack: isAudioOutputFallingBack,
            balance: stereoBalance,
            volume: volume,
            isMuted: isMuted
        )
    }

    public var miniPlayerAudioOutputBalanceBadgeText: String {
        MiniPlayerAudioOutputBalance.badgeText(
            followsSystemDefault: followsSystemDefaultOutput,
            isFallingBack: isAudioOutputFallingBack,
            selectionName: audioOutputSelection.deviceName,
            activeName: activeOutputDevice?.name,
            balance: stereoBalance,
            volume: volume,
            isMuted: isMuted
        )
    }

    public var miniPlayerAudioOutputBalanceButtonHelp: String {
        "\(MiniPlayerAudioOutputBalanceText.title), \(miniPlayerOutputName), \(miniPlayerAudioOutputBalanceSummaryText)"
    }

    public var miniPlayerAudioOutputBalanceSymbolName: String {
        if isMuted || volume <= 0 { return "speaker.slash" }
        if isAudioOutputFallingBack { return "speaker.slash" }
        return stereoBalanceSymbolName == "circle" ? "speaker.wave.2" : stereoBalanceSymbolName
    }

    public var miniPlayerVolumePresets: [MiniPlayerVolumePreset] {
        MiniPlayerVolumePreset.allCases
    }

    public var miniPlayerBalancePresets: [StereoBalancePreset] {
        MiniPlayerAudioOutputBalance.balancePresets
    }

    public var miniPlayerMuteButtonTitle: String {
        isMuted ? MiniPlayerAudioOutputBalanceText.unmuteTitle : MiniPlayerAudioOutputBalanceText.muteTitle
    }

    var miniPlayerAudioOutputBalanceSignature: String {
        MiniPlayerAudioOutputBalance.signature(
            trackID: currentTrack?.id,
            selectionUID: audioOutputSelection.deviceUID,
            activeUID: activeOutputDevice?.uid,
            isFallingBack: isAudioOutputFallingBack,
            balance: stereoBalance,
            volume: volume,
            isMuted: isMuted
        )
    }

    public var miniPlayerAudioOutputBalanceStatusText: String? {
        guard let status = storedMiniPlayerAudioOutputBalanceStatus else { return nil }
        guard status.signature == miniPlayerAudioOutputBalanceSignature else { return nil }
        return status.text
    }

    func recordMiniPlayerAudioOutputBalanceStatus(_ text: String) {
        storedMiniPlayerAudioOutputBalanceStatus = (miniPlayerAudioOutputBalanceSignature, text)
    }

    public func dismissMiniPlayerAudioOutputBalanceStatus() {
        guard storedMiniPlayerAudioOutputBalanceStatus != nil else { return }
        storedMiniPlayerAudioOutputBalanceStatus = nil
        touch()
    }

    public func isMiniPlayerOutputDeviceSelected(_ device: AudioOutputDevice) -> Bool {
        isOutputDeviceSelected(device)
    }

    @discardableResult
    public func selectMiniPlayerOutputDevice(uid: String) -> Bool {
        defer { touch() }
        guard audioOutputDeviceLister != nil else {
            recordMiniPlayerAudioOutputBalanceStatus(MiniPlayerAudioOutputBalanceText.outputUnavailable)
            return false
        }
        guard audioOutputSelection.deviceUID != uid else { return false }
        guard let device = availableOutputDevices.first(where: { $0.uid == uid }) else {
            _ = selectAudioOutputDevice(uid: uid)
            recordMiniPlayerAudioOutputBalanceStatus(MiniPlayerAudioOutputBalanceText.deviceMissing)
            return false
        }
        guard selectAudioOutputDevice(uid: uid) else { return false }
        recordMiniPlayerAudioOutputBalanceStatus(MiniPlayerAudioOutputBalanceText.deviceChosen(device.name))
        return true
    }

    @discardableResult
    public func useSystemDefaultMiniPlayerOutput() -> Bool {
        defer { touch() }
        guard !followsSystemDefaultOutput else { return false }
        useSystemDefaultAudioOutput()
        recordMiniPlayerAudioOutputBalanceStatus(MiniPlayerAudioOutputBalanceText.systemDefaultChosen)
        return true
    }

    @discardableResult
    public func refreshMiniPlayerOutputDevices() -> Bool {
        defer { touch() }
        guard canRefreshMiniPlayerOutputDevices else {
            recordMiniPlayerAudioOutputBalanceStatus(MiniPlayerAudioOutputBalanceText.outputUnavailable)
            return false
        }
        refreshAudioOutputDevices()
        recordMiniPlayerAudioOutputBalanceStatus(MiniPlayerAudioOutputBalanceText.refreshed)
        return true
    }

    public func isMiniPlayerVolumePresetSelected(_ preset: MiniPlayerVolumePreset) -> Bool {
        preset.matches(volume: volume, isMuted: isMuted)
    }

    @discardableResult
    public func applyMiniPlayerVolumePreset(_ preset: MiniPlayerVolumePreset) -> Bool {
        defer { touch() }
        guard !isMiniPlayerVolumePresetSelected(preset) else { return false }
        if isMuted {
            controller.setMuted(false)
        }
        setVolume(preset.volume)
        recordMiniPlayerAudioOutputBalanceStatus(MiniPlayerAudioOutputBalanceText.volumePresetChosen(preset))
        return true
    }

    @discardableResult
    public func toggleMiniPlayerMute() -> Bool {
        toggleMute()
        recordMiniPlayerAudioOutputBalanceStatus(
            isMuted ? MiniPlayerAudioOutputBalanceText.muted : MiniPlayerAudioOutputBalanceText.unmuted
        )
        return isMuted
    }

    public func setMiniPlayerStereoBalanceFromSlider(_ value: Double) {
        guard value.isFinite else { return }
        let before = stereoBalance
        setStereoBalanceFromSlider(value)
        guard abs(stereoBalance - before) >= StereoBalance.centeringTolerance else { return }
        recordMiniPlayerAudioOutputBalanceStatus(MiniPlayerAudioOutputBalanceText.balanceChanged(stereoBalance))
    }

    public func isMiniPlayerBalancePresetSelected(_ preset: StereoBalancePreset) -> Bool {
        isStereoBalancePresetSelected(preset)
    }

    @discardableResult
    public func applyMiniPlayerBalancePreset(_ preset: StereoBalancePreset) -> Bool {
        defer { touch() }
        guard !preset.matches(stereoBalance) else { return false }
        _ = applyStereoBalancePreset(preset)
        recordMiniPlayerAudioOutputBalanceStatus(MiniPlayerAudioOutputBalanceText.balanceChanged(stereoBalance))
        return true
    }

    @discardableResult
    public func nudgeMiniPlayerBalanceLeft() -> Bool {
        defer { touch() }
        guard moveStereoBalanceLeft() else { return false }
        recordMiniPlayerAudioOutputBalanceStatus(MiniPlayerAudioOutputBalanceText.balanceChanged(stereoBalance))
        return true
    }

    @discardableResult
    public func nudgeMiniPlayerBalanceRight() -> Bool {
        defer { touch() }
        guard moveStereoBalanceRight() else { return false }
        recordMiniPlayerAudioOutputBalanceStatus(MiniPlayerAudioOutputBalanceText.balanceChanged(stereoBalance))
        return true
    }
}
