import Foundation

public struct Playlist: Equatable, Sendable {
    public private(set) var tracks: [AudioTrack]
    public private(set) var currentTrackID: UUID?

    public init(tracks: [AudioTrack] = [], currentTrackID: UUID? = nil) {
        var seen = Set<UUID>()
        self.tracks = tracks.filter { seen.insert($0.id).inserted }
        if let currentTrackID, self.tracks.contains(where: { $0.id == currentTrackID }) {
            self.currentTrackID = currentTrackID
        } else {
            self.currentTrackID = nil
        }
    }

    public var isEmpty: Bool { tracks.isEmpty }

    public var count: Int { tracks.count }

    public var totalDuration: TimeInterval {
        tracks.reduce(0) { $0 + $1.duration }
    }

    public var currentIndex: Int? {
        guard let currentTrackID else { return nil }
        return tracks.firstIndex { $0.id == currentTrackID }
    }

    public var currentTrack: AudioTrack? {
        guard let index = currentIndex else { return nil }
        return tracks[index]
    }

    public func contains(_ id: UUID) -> Bool {
        tracks.contains { $0.id == id }
    }

    @discardableResult
    public mutating func append(_ track: AudioTrack) -> Bool {
        guard !contains(track.id) else { return false }
        tracks.append(track)
        return true
    }

    @discardableResult
    public mutating func insert(_ track: AudioTrack, at index: Int) -> Bool {
        guard !contains(track.id), index >= 0, index <= tracks.count else { return false }
        tracks.insert(track, at: index)
        return true
    }

    @discardableResult
    public mutating func remove(id: UUID) -> AudioTrack? {
        guard let index = tracks.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = tracks.remove(at: index)
        if currentTrackID == id {
            if tracks.isEmpty {
                currentTrackID = nil
            } else {
                currentTrackID = tracks[min(index, tracks.count - 1)].id
            }
        }
        return removed
    }

    @discardableResult
    public mutating func move(from source: Int, to destination: Int) -> Bool {
        guard tracks.indices.contains(source), destination >= 0, destination < tracks.count else { return false }
        guard source != destination else { return true }
        let track = tracks.remove(at: source)
        tracks.insert(track, at: destination)
        return true
    }

    @discardableResult
    public mutating func select(id: UUID) -> Bool {
        guard contains(id) else { return false }
        currentTrackID = id
        return true
    }

    @discardableResult
    public mutating func selectNext(wraps: Bool = false) -> AudioTrack? {
        guard !tracks.isEmpty else { return nil }
        guard let index = currentIndex else {
            currentTrackID = tracks[0].id
            return tracks[0]
        }
        if index + 1 < tracks.count {
            currentTrackID = tracks[index + 1].id
            return tracks[index + 1]
        }
        guard wraps else { return nil }
        currentTrackID = tracks[0].id
        return tracks[0]
    }

    @discardableResult
    public mutating func selectPrevious(wraps: Bool = false) -> AudioTrack? {
        guard !tracks.isEmpty else { return nil }
        guard let index = currentIndex else {
            currentTrackID = tracks[tracks.count - 1].id
            return tracks[tracks.count - 1]
        }
        if index > 0 {
            currentTrackID = tracks[index - 1].id
            return tracks[index - 1]
        }
        guard wraps else { return nil }
        currentTrackID = tracks[tracks.count - 1].id
        return tracks[tracks.count - 1]
    }

    public mutating func removeAll() {
        tracks.removeAll()
        currentTrackID = nil
    }

    @discardableResult
    public mutating func placeAfterCurrent(_ track: AudioTrack) -> Bool {
        guard currentTrackID != track.id else { return false }
        let existingIndex = tracks.firstIndex { $0.id == track.id }
        if let existingIndex {
            tracks.remove(at: existingIndex)
        }
        let insertionIndex = currentIndex.map { $0 + 1 } ?? 0
        if existingIndex == insertionIndex {
            tracks.insert(track, at: insertionIndex)
            return false
        }
        tracks.insert(track, at: insertionIndex)
        return true
    }

    @discardableResult
    public mutating func placeAtEnd(_ track: AudioTrack) -> Bool {
        guard currentTrackID != track.id else { return false }
        if let index = tracks.firstIndex(where: { $0.id == track.id }) {
            guard index != tracks.count - 1 else { return false }
            tracks.remove(at: index)
            tracks.append(track)
            return true
        }
        tracks.append(track)
        return true
    }

    public func upcomingTrackIDs() -> [UUID] {
        guard let index = currentIndex else { return tracks.map(\.id) }
        return tracks[(index + 1)...].map(\.id)
    }

    @discardableResult
    public mutating func reorderUpcoming(_ orderedUpcomingIDs: [UUID]) -> Bool {
        let upcoming = upcomingTrackIDs()
        guard orderedUpcomingIDs.count == upcoming.count, Set(orderedUpcomingIDs) == Set(upcoming) else { return false }
        guard orderedUpcomingIDs != upcoming else { return false }
        let byID = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let start = tracks.count - upcoming.count
        for (offset, id) in orderedUpcomingIDs.enumerated() {
            guard let track = byID[id] else { return false }
            tracks[start + offset] = track
        }
        return true
    }
}
