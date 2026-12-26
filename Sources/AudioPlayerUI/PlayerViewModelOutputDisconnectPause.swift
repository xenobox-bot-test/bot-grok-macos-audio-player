import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public var pausesWhenOutputDisconnects: Bool {
        outputDisconnectPausePreferences.pausesWhenOutputDisconnects
    }

    public var resumesWhenOutputReconnects: Bool {
        outputDisconnectPausePreferences.resumesWhenOutputReconnects
    }

    public var isWaitingForOutputReconnect: Bool {
        outputDisconnectPauseArm != nil
    }

    public func setPausesWhenOutputDisconnects(_ enabled: Bool) {
        outputDisconnectPausePreferences.pausesWhenOutputDisconnects = enabled
        if !enabled {
            outputDisconnectPauseArm = nil
            outputDisconnectPauseStatus = nil
        }
        saveOutputDisconnectPausePreferences()
    }

    public func setResumesWhenOutputReconnects(_ enabled: Bool) {
        outputDisconnectPausePreferences.resumesWhenOutputReconnects = enabled
        if let arm = outputDisconnectPauseArm {
            outputDisconnectPauseStatus = enabled
                ? OutputDisconnectPausePolicy.waitingStatus(deviceName: arm.device.name)
                : OutputDisconnectPausePolicy.pausedStatus(deviceName: arm.device.name, fellBackTo: activeOutputDevice?.name)
        }
        saveOutputDisconnectPausePreferences()
    }

    public func clearOutputDisconnectPauseStatus() {
        outputDisconnectPauseStatus = nil
    }

    func applyOutputDisconnectPauseTransition(previousActiveDevice: AudioOutputDevice?) {
        let action = OutputDisconnectPausePolicy.action(
            previousActiveDevice: previousActiveDevice,
            devices: audioOutputDevices,
            isPlaying: controller.isPlaying,
            isPaused: controller.state == .paused,
            currentTrackID: controller.currentTrack?.id,
            currentPosition: controller.currentTime,
            playbackStopCount: controller.playbackStopCount,
            arm: outputDisconnectPauseArm,
            preferences: outputDisconnectPausePreferences
        )
        switch action {
        case .none:
            break
        case .pause(let device):
            guard controller.pause() else { return }
            outputDisconnectPauseArm = OutputDisconnectPauseArm(
                device: device,
                trackID: controller.currentTrack?.id,
                position: controller.currentTime,
                playbackStopCount: controller.playbackStopCount
            )
            outputDisconnectPauseStatus = resumesWhenOutputReconnects
                ? OutputDisconnectPausePolicy.waitingStatus(deviceName: device.name)
                : OutputDisconnectPausePolicy.pausedStatus(deviceName: device.name, fellBackTo: activeOutputDevice?.name)
            touch()
        case .resume(let device):
            outputDisconnectPauseArm = nil
            if controller.play() {
                outputDisconnectPauseStatus = OutputDisconnectPausePolicy.resumedStatus(deviceName: device.name)
            }
            touch()
        case .dropArm:
            outputDisconnectPauseArm = nil
        }
    }

    private func saveOutputDisconnectPausePreferences() {
        outputDisconnectPausePreferencesStore?.saveOutputDisconnectPausePreferences(outputDisconnectPausePreferences)
    }
}
