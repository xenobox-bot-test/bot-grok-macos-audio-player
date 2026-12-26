import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public var availableOutputDevices: [AudioOutputDevice] {
        AudioOutputRouter.outputDevices(from: audioOutputDevices)
    }

    public var audioOutputResolution: AudioOutputResolution {
        AudioOutputRouter.resolve(
            selection: audioOutputSelection,
            devices: audioOutputDevices,
            defaultUID: audioOutputDefaultUID
        )
    }

    public var activeOutputDevice: AudioOutputDevice? {
        audioOutputResolution.activeDevice
    }

    public var isAudioOutputFallingBack: Bool {
        audioOutputResolution.isFallingBack
    }

    public var followsSystemDefaultOutput: Bool {
        audioOutputSelection == .systemDefault
    }

    public var audioOutputStatusText: String {
        guard audioOutputDeviceLister != nil else { return "Output device selection is unavailable" }
        if availableOutputDevices.isEmpty {
            return "No audio output device was found"
        }
        return AudioOutputRouter.statusText(for: audioOutputResolution)
    }

    public var audioOutputMenuHelp: String {
        audioOutputStatusText
    }

    public var audioOutputSymbolName: String {
        if isAudioOutputFallingBack {
            return "speaker.slash"
        }
        if let device = activeOutputDevice, !followsSystemDefaultOutput {
            return device.transport.symbolName
        }
        return "speaker.wave.2"
    }

    public var audioOutputButtonTitle: String {
        if isAudioOutputFallingBack, let name = audioOutputSelection.deviceName, !name.isEmpty {
            return "Output: \(name) missing"
        }
        if followsSystemDefaultOutput {
            return "Output: System Default"
        }
        if let device = activeOutputDevice {
            return "Output: \(device.name)"
        }
        return "Output"
    }

    public var systemDefaultOutputTitle: String {
        if let device = audioOutputResolution.systemDefaultDevice {
            return "System Default (\(device.name))"
        }
        return "System Default"
    }

    public func isOutputDeviceSelected(_ device: AudioOutputDevice) -> Bool {
        audioOutputSelection.deviceUID == device.uid
    }

    public func refreshAudioOutputDevices() {
        guard let audioOutputDeviceLister else { return }
        let previousActive = hasObservedActiveOutputDevice ? lastKnownActiveOutputDevice : activeOutputDevice
        audioOutputDevices = audioOutputDeviceLister.outputDevices()
        audioOutputDefaultUID = audioOutputDeviceLister.systemDefaultOutputUID()
        applyResolvedAudioOutput()
        applyOutputDisconnectPauseTransition(previousActiveDevice: previousActive)
        lastKnownActiveOutputDevice = activeOutputDevice
        hasObservedActiveOutputDevice = true
    }

    public func useSystemDefaultAudioOutput() {
        setAudioOutputSelection(.systemDefault)
    }

    @discardableResult
    public func selectAudioOutputDevice(uid: String) -> Bool {
        guard let device = availableOutputDevices.first(where: { $0.uid == uid }) else {
            audioOutputSelectionStatus = "That output device is no longer available"
            return false
        }
        setAudioOutputSelection(.device(uid: device.uid, name: device.name))
        return true
    }

    public func clearAudioOutputSelectionStatus() {
        audioOutputSelectionStatus = nil
    }

    func startObservingAudioOutputDevices() {
        refreshAudioOutputDevices()
        audioOutputDeviceObserver?.startObservingOutputDeviceChanges { [weak self] in
            self?.refreshAudioOutputDevices()
        }
    }

    private func setAudioOutputSelection(_ selection: AudioOutputSelection) {
        audioOutputSelection = selection
        audioOutputSelectionStatus = nil
        audioOutputPreferencesStore?.saveAudioOutputPreferences(AudioOutputPreferences(selection: selection))
        refreshAudioOutputDevices()
        if audioOutputDeviceLister == nil {
            applyResolvedAudioOutput()
        }
    }

    private func applyResolvedAudioOutput() {
        adoptReconnectedUSBDeviceIfNeeded()
        let resolution = audioOutputResolution
        controller.setOutputDeviceUID(resolution.engineDeviceUID)
    }

    private func adoptReconnectedUSBDeviceIfNeeded() {
        guard case .device(let uid, _) = audioOutputSelection else { return }
        let resolution = audioOutputResolution
        guard !resolution.isFallingBack, let device = resolution.activeDevice, device.uid != uid else { return }
        let adopted = AudioOutputSelection.device(uid: device.uid, name: device.name)
        audioOutputSelection = adopted
        audioOutputPreferencesStore?.saveAudioOutputPreferences(AudioOutputPreferences(selection: adopted))
    }
}
