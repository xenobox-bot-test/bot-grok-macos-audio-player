import Foundation

public struct SegmentLoop: Equatable, Sendable {
    public static let minimumLength: TimeInterval = 0.5

    public private(set) var trackID: UUID?
    public private(set) var start: TimeInterval?
    public private(set) var end: TimeInterval?

    public init() {}

    public var hasMarks: Bool { start != nil || end != nil }

    public var isActive: Bool {
        guard let start, let end else { return false }
        return end - start >= Self.minimumLength
    }

    public mutating func markStart(at time: TimeInterval, trackID: UUID) {
        guard time.isFinite else { return }
        if self.trackID != trackID {
            clear()
        }
        self.trackID = trackID
        start = max(0, time)
        if let end, end - max(0, time) < Self.minimumLength {
            self.end = nil
        }
    }

    @discardableResult
    public mutating func markEnd(at time: TimeInterval, trackID: UUID) -> Bool {
        guard time.isFinite, self.trackID == trackID, let start else { return false }
        guard time - start >= Self.minimumLength else { return false }
        end = time
        return true
    }

    public mutating func clear() {
        trackID = nil
        start = nil
        end = nil
    }

    public mutating func clearIfTrackChanged(to newTrackID: UUID?) {
        guard let trackID, trackID != newTrackID else { return }
        clear()
    }

    public func loopBackTarget(at time: TimeInterval, trackID: UUID?) -> TimeInterval? {
        guard isActive, self.trackID == trackID, let start, let end, time >= end else { return nil }
        return start
    }
}
