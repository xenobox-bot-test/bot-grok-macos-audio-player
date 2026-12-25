import Foundation

public enum RepeatMode: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case off
    case all
    case one

    public var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }

    public var symbolName: String {
        switch self {
        case .off, .all: return "repeat"
        case .one: return "repeat.1"
        }
    }

    public var title: String {
        switch self {
        case .off: return "Repeat Off"
        case .all: return "Repeat All"
        case .one: return "Repeat One"
        }
    }

    public var wrapsQueue: Bool { self == .all }
}

public struct ShuffleOrder: Equatable, Sendable {
    public private(set) var order: [UUID] = []
    public private(set) var position: Int = 0

    public init() {}

    public var isEmpty: Bool { order.isEmpty }

    public var current: UUID? {
        order.indices.contains(position) ? order[position] : nil
    }

    public mutating func rebuild(trackIDs: [UUID], startingAt currentID: UUID?, using generator: inout some RandomNumberGenerator) {
        var rest = trackIDs.filter { $0 != currentID }
        rest.shuffle(using: &generator)
        if let currentID, trackIDs.contains(currentID) {
            order = [currentID] + rest
        } else {
            order = rest
        }
        position = 0
    }

    public mutating func rebuild(trackIDs: [UUID], startingAt currentID: UUID?) {
        var generator = SystemRandomNumberGenerator()
        rebuild(trackIDs: trackIDs, startingAt: currentID, using: &generator)
    }

    public mutating func synchronize(trackIDs: [UUID], currentID: UUID?) {
        let present = Set(trackIDs)
        let kept = order.filter { present.contains($0) }
        let known = Set(kept)
        let added = trackIDs.filter { !known.contains($0) }
        order = kept + added
        if let currentID, let index = order.firstIndex(of: currentID) {
            position = index
        } else {
            position = min(position, max(0, order.count - 1))
        }
    }

    public mutating func moveTo(_ id: UUID) {
        guard let index = order.firstIndex(of: id) else { return }
        position = index
    }

    public func nextID(wraps: Bool) -> UUID? {
        guard !order.isEmpty else { return nil }
        if position + 1 < order.count { return order[position + 1] }
        guard wraps, order.count > 0 else { return nil }
        return order[0]
    }

    public func previousID(wraps: Bool) -> UUID? {
        guard !order.isEmpty else { return nil }
        if position > 0 { return order[position - 1] }
        guard wraps else { return nil }
        return order[order.count - 1]
    }

    public mutating func advance(wraps: Bool) -> UUID? {
        guard let id = nextID(wraps: wraps) else { return nil }
        moveTo(id)
        return id
    }

    public mutating func rewind(wraps: Bool) -> UUID? {
        guard let id = previousID(wraps: wraps) else { return nil }
        moveTo(id)
        return id
    }

    public mutating func placeAfterCurrent(_ id: UUID, currentID: UUID?) {
        guard id != currentID else { return }
        order.removeAll { $0 == id }
        if let currentID, let index = order.firstIndex(of: currentID) {
            order.insert(id, at: index + 1)
            position = index
        } else {
            order.insert(id, at: 0)
            position = 0
        }
    }

    @discardableResult
    public mutating func placeAtEnd(_ id: UUID, currentID: UUID?) -> Bool {
        guard id != currentID, order.contains(id) else { return false }
        let alreadyLast = order.last == id
        if !alreadyLast {
            order.removeAll { $0 == id }
            order.append(id)
        }
        if let currentID, let index = order.firstIndex(of: currentID) {
            position = index
        }
        return !alreadyLast
    }

    public func upcomingIDs(currentID: UUID?) -> [UUID] {
        guard let currentID, let index = order.firstIndex(of: currentID) else { return order }
        return Array(order[(index + 1)...])
    }

    public mutating func restore(order restoredOrder: [UUID], position restoredPosition: Int) {
        order = restoredOrder
        position = order.isEmpty ? 0 : min(max(0, restoredPosition), order.count - 1)
    }

    public mutating func clear() {
        order = []
        position = 0
    }

    @discardableResult
    public mutating func reorderUpcoming(_ orderedUpcomingIDs: [UUID], currentID: UUID?) -> Bool {
        let upcoming = upcomingIDs(currentID: currentID)
        guard orderedUpcomingIDs.count == upcoming.count, Set(orderedUpcomingIDs) == Set(upcoming) else { return false }
        guard orderedUpcomingIDs != upcoming else { return false }
        let start = order.count - upcoming.count
        order.replaceSubrange(start..., with: orderedUpcomingIDs)
        return true
    }
}
