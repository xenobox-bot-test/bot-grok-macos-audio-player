import AppKit
import Foundation
import UserNotifications
import AudioPlayerCore

@MainActor
public protocol FinishNotificationDelivering: AnyObject {
    var authorization: FinishNotificationAuthorization { get }
    func requestAuthorization()
    func deliver(_ content: FinishNotificationContent)
}

@MainActor
public final class SystemFinishNotificationDelivery: NSObject, FinishNotificationDelivering, UNUserNotificationCenterDelegate {
    public private(set) var authorization: FinishNotificationAuthorization = .unknown
    private let isAvailable: Bool

    public override init() {
        isAvailable = Bundle.main.bundleIdentifier != nil
        super.init()
        guard isAvailable else { return }
        UNUserNotificationCenter.current().delegate = self
        refreshAuthorization()
    }

    public func refreshAuthorization() {
        guard isAvailable else { return }
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            let status = settings.authorizationStatus
            Task { @MainActor in
                guard let self else { return }
                switch status {
                case .authorized, .provisional:
                    self.authorization = .granted
                case .denied:
                    self.authorization = .denied
                default:
                    self.authorization = .unknown
                }
            }
        }
    }

    public func requestAuthorization() {
        guard isAvailable else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
            Task { @MainActor in
                self?.authorization = granted ? .granted : .denied
            }
        }
    }

    public func deliver(_ content: FinishNotificationContent) {
        guard isAvailable else { return }
        let notification = UNMutableNotificationContent()
        notification.title = content.title
        notification.body = content.body
        if content.playsSound {
            notification.sound = .default
        }
        let request = UNNotificationRequest(identifier: content.identifier, content: notification, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}

extension PlayerViewModel {
    public var finishNotificationSettings: FinishNotificationSettings {
        finishNotificationState.settings
    }

    public var finishNotificationHistory: [FinishNotificationRecord] {
        finishNotificationState.history
    }

    public var isFinishNotificationEnabled: Bool {
        finishNotificationState.settings.isEnabled
    }

    public var finishNotificationAuthorization: FinishNotificationAuthorization {
        finishNotificationDelivery?.authorization ?? .unknown
    }

    public var finishNotificationAuthorizationText: String {
        "Notification permission: \(finishNotificationAuthorization.title)"
    }

    public var finishNotificationButtonTitle: String {
        guard finishNotificationState.settings.isEnabled else { return "Finish Alerts" }
        let delivered = finishNotificationState.history.filter(\.wasDelivered).count
        return delivered > 0 ? "Finish Alerts \(delivered)" : "Finish Alerts On"
    }

    public var finishNotificationToggleTitle: String {
        finishNotificationState.settings.isEnabled ? "Turn Off Finish Notifications" : "Turn On Finish Notifications"
    }

    public func presentFinishNotifications() {
        isFinishNotificationsPresented = true
    }

    public func closeFinishNotifications() {
        isFinishNotificationsPresented = false
    }

    @discardableResult
    public func setFinishNotificationsEnabled(_ enabled: Bool) -> Bool {
        guard finishNotificationState.settings.isEnabled != enabled else { return false }
        finishNotificationState.settings.isEnabled = enabled
        finishNotificationErrorText = nil
        if enabled {
            if finishNotificationAuthorization == .denied {
                finishNotificationErrorText = "Notifications are not allowed for this app. Allow them in System Settings."
            } else if finishNotificationAuthorization == .unknown {
                finishNotificationDelivery?.requestAuthorization()
            }
            finishNotificationStatusText = "Finish notifications turned on"
        } else {
            finishNotificationStatusText = "Finish notifications turned off"
        }
        persistFinishNotificationState()
        touch()
        return true
    }

    @discardableResult
    public func toggleFinishNotifications() -> Bool {
        setFinishNotificationsEnabled(!finishNotificationState.settings.isEnabled)
    }

    @discardableResult
    public func setFinishNotificationScope(_ scope: FinishNotificationScope) -> Bool {
        guard finishNotificationState.settings.scope != scope else { return false }
        finishNotificationState.settings.scope = scope
        finishNotificationStatusText = "Finish notifications cover \(scope.title.lowercased())"
        persistFinishNotificationState()
        touch()
        return true
    }

    @discardableResult
    public func setFinishNotificationOnlyInBackground(_ enabled: Bool) -> Bool {
        guard finishNotificationState.settings.onlyWhenAppIsInBackground != enabled else { return false }
        finishNotificationState.settings.onlyWhenAppIsInBackground = enabled
        finishNotificationStatusText = enabled
            ? "Finish notifications appear only while the app is in the background"
            : "Finish notifications appear even while the app is in front"
        persistFinishNotificationState()
        touch()
        return true
    }

    @discardableResult
    public func setFinishNotificationPlaysSound(_ enabled: Bool) -> Bool {
        guard finishNotificationState.settings.playsSound != enabled else { return false }
        finishNotificationState.settings.playsSound = enabled
        finishNotificationStatusText = enabled ? "Finish notifications play a sound" : "Finish notifications are silent"
        persistFinishNotificationState()
        touch()
        return true
    }

    @discardableResult
    public func setFinishNotificationShowsUpNext(_ enabled: Bool) -> Bool {
        guard finishNotificationState.settings.showsUpNext != enabled else { return false }
        finishNotificationState.settings.showsUpNext = enabled
        finishNotificationStatusText = enabled ? "Finish notifications include the next track" : "Finish notifications leave out the next track"
        persistFinishNotificationState()
        touch()
        return true
    }

    @discardableResult
    public func sendFinishNotificationTest() -> Bool {
        guard let delivery = finishNotificationDelivery, !(delivery is UnavailableFinishNotificationDelivery) else {
            finishNotificationErrorText = "Notifications are not available in this environment"
            return false
        }
        if delivery.authorization == .denied {
            finishNotificationErrorText = "Notifications are not allowed for this app. Allow them in System Settings."
            return false
        }
        if delivery.authorization == .unknown {
            delivery.requestAuthorization()
        }
        let content = FinishNotificationContent(
            identifier: "finish-notification-test",
            title: "Episode finished",
            body: "This is a test finish notification",
            playsSound: finishNotificationState.settings.playsSound
        )
        delivery.deliver(content)
        finishNotificationErrorText = nil
        finishNotificationStatusText = "Sent a test finish notification"
        touch()
        return true
    }

    @discardableResult
    public func clearFinishNotificationHistory() -> Bool {
        guard !finishNotificationState.history.isEmpty else {
            finishNotificationErrorText = "There is no finish notification history to clear"
            return false
        }
        finishNotificationState.history = []
        finishNotificationErrorText = nil
        finishNotificationStatusText = "Finish notification history cleared"
        persistFinishNotificationState()
        touch()
        return true
    }

    @discardableResult
    public func resetFinishNotificationSettings() -> Bool {
        guard finishNotificationState.settings != .standard || (finishNotificationStatusText != nil && finishNotificationStatusText != "Finish Notifications settings reset to defaults") else { return false }
        finishNotificationState.settings = .standard
        finishNotificationErrorText = nil
        finishNotificationStatusText = "Finish Notifications settings reset to defaults"
        persistFinishNotificationState()
        touch()
        return true
    }

    public func dismissFinishNotificationRecoveryWarning() {
        finishNotificationRecoveryWarningText = nil
    }

    public func finishNotificationHistoryTimeText(for record: FinishNotificationRecord) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: record.deliveredAt)
    }

    func deliverFinishNotificationIfNeeded(for trackID: UUID) {
        let settings = finishNotificationState.settings
        guard settings.isEnabled else { return }
        guard let track = (library + controller.queue).first(where: { $0.id == trackID }) else { return }
        let authorization = finishNotificationAuthorization
        let isActive = finishNotificationAppIsActive()
        guard FinishNotificationPlanner.shouldNotify(
            settings: settings,
            kind: track.kind,
            isAppActive: isActive,
            authorization: authorization
        ) else {
            if authorization == .denied {
                finishNotificationErrorText = "Notifications are not allowed for this app. Allow them in System Settings."
            }
            return
        }
        let nextID: UUID?
        if let current = controller.currentTrack?.id, current != trackID {
            nextID = current
        } else {
            nextID = controller.upcomingTrackIDs().first
        }
        let nextTitle = nextID.flatMap { id in
            (library + controller.queue).first(where: { $0.id == id }).map { displayTitle(for: $0) }
        }
        let content = FinishNotificationPlanner.content(
            for: track,
            displayTitle: displayTitle(for: track),
            upNextTitle: nextTitle,
            settings: settings
        )
        let delivered = finishNotificationDelivery.map { !($0 is UnavailableFinishNotificationDelivery) } ?? false
        finishNotificationDelivery?.deliver(content)
        let record = FinishNotificationRecord(
            trackID: track.id,
            title: content.title,
            body: content.body,
            deliveredAt: currentDate(),
            wasDelivered: delivered
        )
        finishNotificationState = finishNotificationState.adding(record)
        if !delivered {
            finishNotificationErrorText = "Notifications are not available in this environment"
        }
        persistFinishNotificationState()
    }

    private func persistFinishNotificationState() {
        finishNotificationStore?.saveFinishNotificationState(finishNotificationState)
    }
}

@MainActor
public final class UnavailableFinishNotificationDelivery: FinishNotificationDelivering {
    public let authorization: FinishNotificationAuthorization = .unknown

    public init() {}

    public func requestAuthorization() {}

    public func deliver(_ content: FinishNotificationContent) {}
}
