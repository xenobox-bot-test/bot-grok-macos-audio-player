import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public func shortcutBinding(for action: PlaybackShortcutAction) -> PlaybackShortcutBinding? {
        PlaybackShortcutMap.binding(for: action, in: shortcutAssignments)
    }

    public func shortcutDisplayText(for action: PlaybackShortcutAction) -> String {
        shortcutBinding(for: action)?.displayText ?? "None"
    }

    public func isShortcutCustomized(_ action: PlaybackShortcutAction) -> Bool {
        shortcutAssignments[action] != nil
    }

    public var customizedShortcutCount: Int { shortcutAssignments.count }

    public var hasCustomizedShortcuts: Bool { !shortcutAssignments.isEmpty }

    public func shortcutActions(in group: PlaybackShortcutGroup) -> [PlaybackShortcutAction] {
        group.actions.filter {
            PlaybackShortcutMap.matches($0, query: shortcutSearchText, bindingText: shortcutDisplayText(for: $0))
        }
    }

    public var visibleShortcutGroups: [PlaybackShortcutGroup] {
        PlaybackShortcutGroup.allCases.filter { !shortcutActions(in: $0).isEmpty }
    }

    public var hasNoShortcutSearchMatches: Bool {
        !shortcutSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && visibleShortcutGroups.isEmpty
    }

    public func clearShortcutSearch() {
        shortcutSearchText = ""
    }

    @discardableResult
    public func assignShortcut(_ binding: PlaybackShortcutBinding, to action: PlaybackShortcutAction) -> PlaybackShortcutChangeResult {
        let outcome = PlaybackShortcutMap.assigning(binding, to: action, in: shortcutAssignments)
        if outcome.result == .changed {
            shortcutAssignments = outcome.assignments
            persistPlaybackPreferences()
            touch()
        }
        return outcome.result
    }

    @discardableResult
    public func clearShortcut(for action: PlaybackShortcutAction) -> PlaybackShortcutChangeResult {
        let outcome = PlaybackShortcutMap.clearing(action, in: shortcutAssignments)
        if outcome.result == .changed {
            shortcutAssignments = outcome.assignments
            persistPlaybackPreferences()
            touch()
        }
        return outcome.result
    }

    @discardableResult
    public func resetShortcut(for action: PlaybackShortcutAction) -> PlaybackShortcutChangeResult {
        let outcome = PlaybackShortcutMap.resetting(action, in: shortcutAssignments)
        if outcome.result == .changed {
            shortcutAssignments = outcome.assignments
            persistPlaybackPreferences()
            touch()
        }
        return outcome.result
    }

    @discardableResult
    public func resetAllShortcuts() -> Bool {
        guard !shortcutAssignments.isEmpty else { return false }
        shortcutAssignments = [:]
        persistPlaybackPreferences()
        touch()
        return true
    }

    public func shortcutChangeMessage(_ result: PlaybackShortcutChangeResult, for action: PlaybackShortcutAction) -> String? {
        switch result {
        case .changed, .unchanged:
            return nil
        case .needsModifier:
            return "Add Command, Option or Control so typing in search fields still works"
        case .reservedBySystem:
            return "macOS already uses this shortcut"
        case .conflictsWith(let other):
            return "Already used by \(other.title)"
        }
    }

    public static let shortcutSpeedSteps: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

    @discardableResult
    public func changeSpeedByShortcut(faster: Bool) -> Bool {
        let current = rate.value
        let target = speedPresetLibrary.nextShortcutRate(from: current, faster: faster, fallback: Self.shortcutSpeedSteps)
        guard let target else { return false }
        setRate(target)
        return abs(rate.value - target) < 0.001
    }

    @discardableResult
    public func performShortcut(_ action: PlaybackShortcutAction) -> Bool {
        switch action {
        case .togglePlayPause:
            return togglePlayPause()
        case .stop:
            return stop()
        case .skipBackward:
            return skipBackward()
        case .skipForward:
            return skipForward()
        case .previousTrack:
            previous()
            return true
        case .nextTrack:
            next()
            return true
        case .previousChapter:
            return jumpToPreviousChapter()
        case .nextChapter:
            return jumpToNextChapter()
        case .previousBookmark:
            return jumpToPreviousBookmark()
        case .nextBookmark:
            return jumpToNextBookmark()
        case .volumeUp:
            return increaseVolume()
        case .volumeDown:
            return decreaseVolume()
        case .toggleMute:
            toggleMute()
            return true
        case .speedUp:
            return changeSpeedByShortcut(faster: true)
        case .speedDown:
            return changeSpeedByShortcut(faster: false)
        case .toggleShuffle:
            toggleShuffle()
            return true
        case .cycleRepeat:
            cycleRepeatMode()
            return true
        case .toggleFavorite:
            return toggleCurrentTrackFavorite()
        case .addBookmark:
            return addBookmarkAtCurrentTime() != nil
        case .showShortcutList:
            isShortcutListPresented = true
            return true
        }
    }
}
