import Foundation

public struct BookmarkTourRemainingStops: Equatable, Sendable {
    public var stops: [BookmarkTourRecapStop]
    public var missingStops: [BookmarkTourRecapStop]
    public var unavailableReason: String?

    public var stopIDs: [UUID] { stops.map { $0.id } }
    public var canResume: Bool { !stops.isEmpty && unavailableReason == nil }

    public var missingDescription: String? {
        guard !missingStops.isEmpty else { return nil }
        if missingStops.count == 1 {
            return "1 remaining stop was removed from this tour and will not be played."
        }
        return "\(missingStops.count) remaining stops were removed from this tour and will not be played."
    }
}

public extension BookmarkTourSessionRecap {
    func remainingStops(in tour: BookmarkTour?) -> BookmarkTourRemainingStops {
        guard outcome != .completed else {
            return BookmarkTourRemainingStops(
                stops: [],
                missingStops: [],
                unavailableReason: "This session is complete. There are no remaining stops to resume."
            )
        }
        let unfinished = stops.filter { stop in
            guard stop.planned else { return false }
            switch stop.playback {
            case .notPlayed, .listening, .interrupted:
                return true
            case .played, .skipped:
                return false
            }
        }
        guard let tour, tour.id == tourID else {
            return BookmarkTourRemainingStops(
                stops: [],
                missingStops: unfinished,
                unavailableReason: "This bookmark tour no longer exists. The session cannot be resumed."
            )
        }
        let current = Dictionary(tour.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var available: [BookmarkTourRecapStop] = []
        var missing: [BookmarkTourRecapStop] = []
        for stop in unfinished {
            if let item = current[stop.id] {
                var value = stop
                value.status = item.status
                value.note = item.reflection
                value.listenAgain = item.listenAgain == true
                value.autoplaySeconds = item.autoplaySeconds
                available.append(value)
            } else {
                missing.append(stop)
            }
        }
        var reason: String?
        if available.isEmpty {
            reason = missing.isEmpty
                ? "There are no remaining stops to resume from this session."
                : "All remaining stops were removed from this tour. There is nothing to resume."
        }
        return BookmarkTourRemainingStops(stops: available, missingStops: missing, unavailableReason: reason)
    }
}
