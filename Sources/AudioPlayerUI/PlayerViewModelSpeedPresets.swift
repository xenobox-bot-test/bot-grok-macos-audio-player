import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var speedPresets: [SpeedPreset] {
        speedPresetLibrary.presets
    }

    public var speedPresetButtonTitle: String {
        speedPresetLibrary.presets.isEmpty ? "Speed Presets" : "Speed Presets (\(speedPresetLibrary.presets.count))"
    }

    public var speedPresetSummaryText: String {
        speedPresetLibrary.summary
    }

    public var canAddSpeedPreset: Bool {
        speedPresetLibrary.presets.count < SpeedPresetLibrary.maximumPresetCount
    }

    public var currentRateIsSavedSpeedPreset: Bool {
        speedPresetLibrary.preset(matching: rate.value) != nil
    }

    public var speedMenuRates: [Float] {
        speedPresetLibrary.speedMenuRates(including: rate.value)
    }

    public func speedMenuLabel(for value: Float) -> String {
        let label = SpeedPresetLibrary.rateLabel(value)
        guard speedPresetLibrary.showsPresetsInSpeedMenu, let preset = speedPresetLibrary.preset(matching: value), !preset.name.isEmpty else {
            return label
        }
        return "\(label)  \(preset.name)"
    }

    public func isSpeedPresetApplied(_ preset: SpeedPreset) -> Bool {
        SpeedPresetLibrary.sameRate(preset.rate, rate.value)
    }

    public func speedPresetRowTitle(_ preset: SpeedPreset) -> String {
        preset.name.isEmpty ? preset.rateLabel : "\(preset.name)  \(preset.rateLabel)"
    }

    public func canMoveSpeedPreset(_ id: UUID, by offset: Int) -> Bool {
        guard let index = speedPresetLibrary.presets.firstIndex(where: { $0.id == id }) else { return false }
        return offset != 0 && speedPresetLibrary.presets.indices.contains(index + offset)
    }

    public var canSortSpeedPresetsByRate: Bool {
        speedPresetLibrary.presets != speedPresetLibrary.sortedByRate
    }

    public var speedPresetShortcutStepsText: String {
        let steps = speedPresetLibrary.shortcutSteps(fallback: PlayerViewModel.shortcutSpeedSteps)
        let labels = steps.map { SpeedPresetLibrary.rateLabel($0) }.joined(separator: ", ")
        return speedPresetLibrary.usesPresetsForSpeedShortcuts && !speedPresetLibrary.presets.isEmpty
            ? "Speed shortcuts step through \(labels)"
            : "Speed shortcuts use the built-in steps \(labels)"
    }

    public func presentSpeedPresets() {
        isSpeedPresetsPresented = true
    }

    public func closeSpeedPresets() {
        isSpeedPresetsPresented = false
    }

    private func speedPresetMessage(for result: SpeedPresetChangeResult) -> String {
        switch result {
        case .saved(let preset):
            return "Saved \(preset.displayName) at \(preset.rateLabel)"
        case .updated(let preset):
            return "Updated \(preset.displayName)"
        case .removed(let preset):
            return "Removed \(preset.displayName)"
        case .unchanged:
            return "Nothing changed"
        case .invalidRate:
            return "Enter a speed from \(SpeedPresetLibrary.rateLabel(PlaybackRate.minimum)) to \(SpeedPresetLibrary.rateLabel(PlaybackRate.maximum))"
        case .duplicateRate(let existing):
            return "\(existing.rateLabel) is already saved as \(existing.displayName)"
        case .duplicateName:
            return "Another saved speed already uses that name"
        case .limitReached:
            return "You can save up to \(SpeedPresetLibrary.maximumPresetCount) speeds"
        case .notFound:
            return "That saved speed no longer exists"
        }
    }

    @discardableResult
    private func applySpeedPresetChange(_ change: (SpeedPresetLibrary, SpeedPresetChangeResult)) -> Bool {
        switch change.1 {
        case .saved, .updated, .removed:
            speedPresetLibrary = change.0
            speedPresetErrorText = nil
            speedPresetStatusText = speedPresetMessage(for: change.1)
            persistSpeedPresetLibrary()
            touch()
            return true
        case .unchanged:
            return false
        default:
            speedPresetErrorText = speedPresetMessage(for: change.1)
            speedPresetStatusText = nil
            return false
        }
    }

    @discardableResult
    public func addSpeedPreset(rateText: String, name: String) -> Bool {
        applySpeedPresetChange(SpeedPresetEditor.adding(rate: SpeedPresetLibrary.parseRate(rateText), name: name, to: speedPresetLibrary))
    }

    @discardableResult
    public func saveCurrentRateAsSpeedPreset(name: String = "") -> Bool {
        applySpeedPresetChange(SpeedPresetEditor.adding(rate: rate.value, name: name, to: speedPresetLibrary))
    }

    @discardableResult
    public func updateSpeedPreset(_ id: UUID, rateText: String, name: String) -> Bool {
        applySpeedPresetChange(SpeedPresetEditor.updating(id: id, rate: SpeedPresetLibrary.parseRate(rateText), name: name, in: speedPresetLibrary))
    }

    @discardableResult
    public func removeSpeedPreset(_ id: UUID) -> Bool {
        applySpeedPresetChange(SpeedPresetEditor.removing(id: id, from: speedPresetLibrary))
    }

    @discardableResult
    public func moveSpeedPreset(_ id: UUID, by offset: Int) -> Bool {
        applySpeedPresetChange(SpeedPresetEditor.moving(id: id, by: offset, in: speedPresetLibrary))
    }

    @discardableResult
    public func sortSpeedPresetsByRate() -> Bool {
        applySpeedPresetChange(SpeedPresetEditor.sortingByRate(speedPresetLibrary))
    }

    @discardableResult
    public func applySpeedPreset(_ id: UUID) -> Bool {
        guard let preset = speedPresetLibrary.preset(id: id) else {
            speedPresetErrorText = speedPresetMessage(for: .notFound)
            speedPresetStatusText = nil
            return false
        }
        guard !isSpeedPresetApplied(preset) else {
            speedPresetStatusText = "Already playing at \(preset.rateLabel)"
            speedPresetErrorText = nil
            return false
        }
        setRate(preset.rate)
        speedPresetErrorText = nil
        speedPresetStatusText = "Speed set to \(preset.rateLabel)"
        speedPresetAppliedCount += 1
        return true
    }

    @discardableResult
    public func setSpeedPresetsShownInSpeedMenu(_ shows: Bool) -> Bool {
        guard speedPresetLibrary.showsPresetsInSpeedMenu != shows else { return false }
        speedPresetLibrary.showsPresetsInSpeedMenu = shows
        speedPresetErrorText = nil
        speedPresetStatusText = shows ? "Saved speeds appear in the speed menu" : "Saved speeds are hidden from the speed menu"
        persistSpeedPresetLibrary()
        touch()
        return true
    }

    @discardableResult
    public func setSpeedPresetsUsedForShortcuts(_ uses: Bool) -> Bool {
        guard speedPresetLibrary.usesPresetsForSpeedShortcuts != uses else { return false }
        speedPresetLibrary.usesPresetsForSpeedShortcuts = uses
        speedPresetErrorText = nil
        speedPresetStatusText = uses ? "Speed shortcuts step through saved speeds" : "Speed shortcuts use the built-in steps"
        persistSpeedPresetLibrary()
        touch()
        return true
    }

    @discardableResult
    public func removeAllSpeedPresets() -> Bool {
        guard !speedPresetLibrary.presets.isEmpty else { return false }
        let count = speedPresetLibrary.presets.count
        speedPresetLibrary.presets = []
        speedPresetErrorText = nil
        speedPresetStatusText = count == 1 ? "Removed 1 saved speed" : "Removed \(count) saved speeds"
        persistSpeedPresetLibrary()
        touch()
        return true
    }

    @discardableResult
    public func resetSpeedPresets() -> Bool {
        guard speedPresetLibrary.isCustomized || speedPresetStatusText != nil || speedPresetErrorText != nil else { return false }
        speedPresetLibrary = .standard
        speedPresetErrorText = nil
        speedPresetStatusText = "Speed Presets reset to defaults"
        persistSpeedPresetLibrary()
        touch()
        return true
    }

    public func dismissSpeedPresetRecoveryWarning() {
        speedPresetRecoveryWarningText = nil
    }

    private func persistSpeedPresetLibrary() {
        speedPresetStore?.saveSpeedPresetLibrary(speedPresetLibrary)
    }
}
