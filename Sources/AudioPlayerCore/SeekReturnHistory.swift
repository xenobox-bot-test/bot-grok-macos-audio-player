import Foundation

public struct SeekReturnPoint: Equatable, Sendable {
    public let trackID: UUID
    public let time: TimeInterval

    public init(trackID: UUID, time: TimeInterval) {
        self.trackID = trackID
        self.time = time.isFinite ? max(0, time) : 0
    }
}

public struct SeekReturnHistory: Equatable, Sendable {
    public static let capacity = 20
    public static let minimumJump: TimeInterval = 1

    public private(set) var points: [SeekReturnPoint] = []

    public init() {}

    public var isEmpty: Bool { points.isEmpty }

    public mutating func recordJump(trackID: UUID, from origin: TimeInterval, to destination: TimeInterval) {
        guard origin.isFinite, destination.isFinite else { return }
        guard abs(destination - origin) >= Self.minimumJump else { return }
        if let last = points.last, last.trackID != trackID {
            points.removeAll()
        }
        points.append(SeekReturnPoint(trackID: trackID, time: origin))
        if points.count > Self.capacity {
            points.removeFirst(points.count - Self.capacity)
        }
    }

    public func latestPoint(for trackID: UUID?) -> SeekReturnPoint? {
        guard let trackID, let last = points.last, last.trackID == trackID else { return nil }
        return last
    }

    public mutating func takeLatestPoint(for trackID: UUID?) -> SeekReturnPoint? {
        guard let point = latestPoint(for: trackID) else { return nil }
        points.removeLast()
        return point
    }

    public mutating func removeAll() {
        points.removeAll()
    }
}
