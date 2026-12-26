import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var upNextSortOrders: [UpNextSortOrder] {
        UpNextSortOrder.allCases
    }

    public var canSortUpNext: Bool {
        upNextCount >= 2
    }

    public var sortUpNextMenuHelp: String {
        UpNextSort.menuHelp(upcomingCount: upNextCount)
    }

    public func upNextSortTitle(for order: UpNextSortOrder) -> String {
        order.title
    }

    public func sortedUpNextTrackIDs(for order: UpNextSortOrder) -> [UUID] {
        let upcoming = upNextTracks
        let durations = Dictionary(upcoming.map { ($0.id, $0.duration) }, uniquingKeysWith: { first, _ in first })
        return UpNextSort.sortedIDs(
            upcoming.map(\.id),
            by: order,
            duration: { durations[$0] ?? 0 },
            isPlayed: { listeningStatus(for: $0) == .played }
        )
    }

    public func canSortUpNext(by order: UpNextSortOrder) -> Bool {
        guard canSortUpNext else { return false }
        return sortedUpNextTrackIDs(for: order) != upNextTracks.map(\.id)
    }

    @discardableResult
    public func sortUpNext(by order: UpNextSortOrder) -> Bool {
        guard canSortUpNext else {
            upNextSortStatusText = UpNextSort.menuHelp(upcomingCount: upNextCount)
            touch()
            return false
        }
        let sorted = sortedUpNextTrackIDs(for: order)
        guard sorted != upNextTracks.map(\.id) else {
            upNextSortStatusText = "Up Next is already in that order"
            touch()
            return false
        }
        let before = controller.queueArrangement()
        guard controller.reorderUpcomingTracks(sorted) else { return false }
        upNextOrderBeforeLastSort = before
        upNextOrderAfterLastSort = controller.queueArrangement()
        upNextSortStatusText = UpNextSort.sortedText(order: order, count: sorted.count)
        touch()
        return true
    }

    public var canUndoUpNextSort: Bool {
        guard let before = upNextOrderBeforeLastSort, let after = upNextOrderAfterLastSort else { return false }
        return controller.queueArrangement() == after && before != after
    }

    @discardableResult
    public func undoUpNextSort() -> Bool {
        guard canUndoUpNextSort, let before = upNextOrderBeforeLastSort else { return false }
        guard controller.restoreQueueArrangement(before) else { return false }
        upNextOrderBeforeLastSort = nil
        upNextOrderAfterLastSort = nil
        upNextSortStatusText = UpNextSort.restoredText
        touch()
        return true
    }
}
