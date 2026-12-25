import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var stereoBalance: Float { controller.stereoBalance }

    public var isStereoBalanceCentered: Bool { StereoBalance.isCentered(controller.stereoBalance) }

    public var stereoBalanceLabel: String { StereoBalance.label(controller.stereoBalance) }

    public var stereoBalancePresets: [StereoBalancePreset] { StereoBalancePreset.allCases }

    public var stereoBalanceMenuTitle: String {
        isStereoBalanceCentered ? "Balance Center" : "Balance \(stereoBalanceLabel)"
    }

    public var stereoBalanceMenuHelp: String {
        guard !isStereoBalanceCentered else { return "Stereo balance is centered" }
        return "Stereo balance is \(stereoBalanceLabel)"
    }

    public var stereoBalanceStatusText: String? {
        isStereoBalanceCentered ? nil : stereoBalanceLabel
    }

    public var stereoBalanceSymbolName: String {
        if isStereoBalanceCentered { return "circle" }
        return controller.stereoBalance < 0 ? "circle.lefthalf.filled" : "circle.righthalf.filled"
    }

    public var canMoveStereoBalanceLeft: Bool { controller.stereoBalance > StereoBalance.minimum }

    public var canMoveStereoBalanceRight: Bool { controller.stereoBalance < StereoBalance.maximum }

    public func setStereoBalance(_ value: Float) {
        controller.setStereoBalance(value)
        persistPlaybackPreferences()
        touch()
    }

    public func setStereoBalanceFromSlider(_ value: Double) {
        guard value.isFinite else { return }
        setStereoBalance(Float(value))
    }

    @discardableResult
    public func moveStereoBalanceLeft() -> Bool {
        adjustStereoBalance(by: -StereoBalance.step)
    }

    @discardableResult
    public func moveStereoBalanceRight() -> Bool {
        adjustStereoBalance(by: StereoBalance.step)
    }

    @discardableResult
    private func adjustStereoBalance(by delta: Float) -> Bool {
        guard controller.adjustStereoBalance(by: delta) else { return false }
        persistPlaybackPreferences()
        touch()
        return true
    }

    public func centerStereoBalance() {
        guard !isStereoBalanceCentered else { return }
        controller.centerStereoBalance()
        persistPlaybackPreferences()
        touch()
    }

    @discardableResult
    public func applyStereoBalancePreset(_ preset: StereoBalancePreset) -> Bool {
        let changed = !preset.matches(controller.stereoBalance)
        setStereoBalance(preset.value)
        return changed
    }

    public func isStereoBalancePresetSelected(_ preset: StereoBalancePreset) -> Bool {
        preset.matches(controller.stereoBalance)
    }
}
