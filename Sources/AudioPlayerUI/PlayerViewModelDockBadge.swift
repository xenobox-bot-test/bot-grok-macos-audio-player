import AppKit
import Foundation
import AudioPlayerCore

@MainActor
public protocol DockBadgeDisplaying: AnyObject {
    func setDockBadgeLabel(_ label: String?)
}

@MainActor
public final class SystemDockBadgeDisplay: DockBadgeDisplaying {
    public init() {}

    public func setDockBadgeLabel(_ label: String?) {
        NSApplication.shared.dockTile.badgeLabel = label
    }
}

extension PlayerViewModel {
    public var dockBadgeCount: DockBadgeCount {
        DockBadgeCounter.count(
            tracks: library,
            statuses: listeningStatuses,
            hiddenTrackIDs: hiddenTrackIDs,
            settings: dockBadgeSettings
        )
    }

    public var dockBadgeLabel: String? {
        DockBadgeCounter.badgeLabel(for: dockBadgeCount.total, settings: dockBadgeSettings)
    }

    public var dockBadgeDescriptionText: String {
        DockBadgeCounter.description(for: dockBadgeCount, settings: dockBadgeSettings)
    }

    public var dockBadgeButtonTitle: String {
        guard let label = dockBadgeLabel else { return "Dock Badge" }
        return "Dock Badge \(label)"
    }

    public var dockBadgePreviewText: String {
        dockBadgeLabel ?? "No badge"
    }

    public var isDockBadgeEnabled: Bool {
        dockBadgeSettings.isEnabled
    }

    public func presentDockBadge() {
        isDockBadgePresented = true
    }

    public func closeDockBadge() {
        isDockBadgePresented = false
    }

    @discardableResult
    public func setDockBadgeEnabled(_ enabled: Bool) -> Bool {
        guard dockBadgeSettings.isEnabled != enabled else { return false }
        dockBadgeSettings.isEnabled = enabled
        dockBadgeStatusText = enabled ? "Dock badge turned on" : "Dock badge turned off"
        applyDockBadgeSettings()
        return true
    }

    @discardableResult
    public func setDockBadgeCountMode(_ mode: DockBadgeCountMode) -> Bool {
        guard dockBadgeSettings.countMode != mode else { return false }
        dockBadgeSettings.countMode = mode
        dockBadgeStatusText = "Dock badge counts \(mode.title.lowercased())"
        applyDockBadgeSettings()
        return true
    }

    @discardableResult
    public func setDockBadgeScope(_ scope: DockBadgeScope) -> Bool {
        guard dockBadgeSettings.scope != scope else { return false }
        dockBadgeSettings.scope = scope
        dockBadgeStatusText = "Dock badge scope set to \(scope.title.lowercased())"
        applyDockBadgeSettings()
        return true
    }

    @discardableResult
    public func setDockBadgeExcludesHiddenTracks(_ excludes: Bool) -> Bool {
        guard dockBadgeSettings.excludesHiddenTracks != excludes else { return false }
        dockBadgeSettings.excludesHiddenTracks = excludes
        dockBadgeStatusText = excludes ? "Hidden tracks are left out of the dock badge" : "Hidden tracks are counted in the dock badge"
        applyDockBadgeSettings()
        return true
    }

    @discardableResult
    public func resetDockBadgeSettings() -> Bool {
        guard dockBadgeSettings != .standard || (dockBadgeStatusText != nil && dockBadgeStatusText != "Dock Badge settings reset to defaults") else { return false }
        dockBadgeSettings = .standard
        dockBadgeStatusText = "Dock Badge settings reset to defaults"
        dockBadgeStore?.saveDockBadgeSettings(dockBadgeSettings)
        syncDockBadge()
        touch()
        return true
    }

    public func dismissDockBadgeRecoveryWarning() {
        dockBadgeRecoveryWarningText = nil
    }

    func syncDockBadge() {
        guard let display = dockBadgeDisplay else { return }
        let label = dockBadgeLabel
        guard label != lastAppliedDockBadgeLabel || !hasAppliedDockBadge else { return }
        display.setDockBadgeLabel(label)
        lastAppliedDockBadgeLabel = label
        hasAppliedDockBadge = true
    }

    private func applyDockBadgeSettings() {
        dockBadgeStore?.saveDockBadgeSettings(dockBadgeSettings)
        syncDockBadge()
        touch()
    }
}
