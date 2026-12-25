import Foundation

public enum UserChapterLog {
    public static let duplicateTolerance: TimeInterval = 0.5

    public static func normalized(_ chapters: [Chapter]) -> [Chapter] {
        var seenIDs = Set<UUID>()
        var result: [Chapter] = []
        for chapter in chapters where seenIDs.insert(chapter.id).inserted {
            let duplicate = result.contains {
                $0.trackID == chapter.trackID && abs($0.startTime - chapter.startTime) < duplicateTolerance
            }
            if !duplicate {
                result.append(chapter)
            }
        }
        return sorted(result)
    }

    public static func sorted(_ chapters: [Chapter]) -> [Chapter] {
        chapters.sorted { lhs, rhs in
            if lhs.trackID != rhs.trackID { return lhs.trackID.uuidString < rhs.trackID.uuidString }
            if lhs.startTime != rhs.startTime { return lhs.startTime < rhs.startTime }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    public static func merged(base: [Chapter], user: [Chapter], trackID: UUID) -> [Chapter] {
        let baseForTrack = ChapterIndex.chapters(base, for: trackID)
        let userForTrack = user.filter { $0.trackID == trackID }
        var result = baseForTrack
        for chapter in userForTrack where !result.contains(where: { abs($0.startTime - chapter.startTime) < duplicateTolerance }) {
            result.append(chapter)
        }
        return ChapterIndex.chapters(result, for: trackID)
    }

    public static func droppingChapters(notIn trackIDs: Set<UUID>, from chapters: [Chapter]) -> [Chapter] {
        chapters.filter { trackIDs.contains($0.trackID) }
    }
}
