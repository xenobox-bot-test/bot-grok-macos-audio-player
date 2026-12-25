import Foundation

public struct Chapter: Identifiable, Equatable, Hashable, Sendable, Codable {
    public let id: UUID
    public let trackID: UUID
    public let title: String
    public let startTime: TimeInterval

    public init(id: UUID = UUID(), trackID: UUID, title: String, startTime: TimeInterval) {
        self.id = id
        self.trackID = trackID
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = trimmed.isEmpty ? "Untitled Chapter" : trimmed
        self.startTime = startTime.isFinite ? max(0, startTime) : 0
    }
}

public enum ChapterIndex {
    public static func chapters(_ chapters: [Chapter], for trackID: UUID) -> [Chapter] {
        chapters
            .filter { $0.trackID == trackID }
            .sorted { lhs, rhs in
                if lhs.startTime != rhs.startTime { return lhs.startTime < rhs.startTime }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    public static func activeChapter(in chapters: [Chapter], trackID: UUID, at time: TimeInterval) -> Chapter? {
        let ordered = Self.chapters(chapters, for: trackID)
        guard time.isFinite else { return time > 0 ? ordered.last : nil }
        return ordered.last { $0.startTime <= time }
    }

    public static func nextChapter(in chapters: [Chapter], trackID: UUID, after time: TimeInterval) -> Chapter? {
        Self.chapters(chapters, for: trackID).first { $0.startTime > time }
    }

    public static func previousChapter(in chapters: [Chapter], trackID: UUID, before time: TimeInterval, restartThreshold: TimeInterval = 3) -> Chapter? {
        let ordered = Self.chapters(chapters, for: trackID)
        guard let active = activeChapter(in: ordered, trackID: trackID, at: time) else { return nil }
        if time - active.startTime > restartThreshold {
            return active
        }
        guard let index = ordered.firstIndex(of: active), index > 0 else { return active }
        return ordered[index - 1]
    }
}

extension Chapter {
    private enum CodingKeys: String, CodingKey {
        case id
        case trackID
        case title
        case startTime
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(),
            trackID: try container.decode(UUID.self, forKey: .trackID),
            title: try container.decodeIfPresent(String.self, forKey: .title) ?? "",
            startTime: try container.decodeIfPresent(TimeInterval.self, forKey: .startTime) ?? 0
        )
    }
}
