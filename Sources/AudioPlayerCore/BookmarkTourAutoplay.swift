import Foundation

public enum BookmarkTourAutoplayCompletion: String, Codable, CaseIterable, Identifiable, Sendable {
    case keepStatus
    case updateReviewStatus

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .keepStatus: return "Keep existing review status"
        case .updateReviewStatus: return "Mark played stops reviewed and skipped stops skipped"
        }
    }
}

public struct BookmarkTourAutoplaySettings: Codable, Equatable, Sendable {
    public static let allowedSeconds = 5...600
    public static let allowedBreakSeconds = 0...300

    public var defaultSeconds: Int = 30
    public var completion: BookmarkTourAutoplayCompletion = .keepStatus
    public var onlyUnreviewed: Bool = false
    public var breakSeconds: Int? = nil

    public init() {}

    public var breakDuration: Int {
        get { breakSeconds ?? 0 }
        set { breakSeconds = newValue == 0 ? nil : newValue }
    }

    public func validate() throws {
        guard Self.allowedSeconds.contains(defaultSeconds) else {
            throw BookmarkTourError.invalid("Choose an autoplay time between 5 and 600 seconds")
        }
        guard Self.allowedBreakSeconds.contains(breakDuration) else {
            throw BookmarkTourError.invalid("Choose a break between 0 and 300 seconds")
        }
    }
}

public extension BookmarkTour {
    var autoplaySettings: BookmarkTourAutoplaySettings {
        autoplay ?? BookmarkTourAutoplaySettings()
    }

    func autoplaySeconds(for id: UUID) -> Int {
        items.first(where: { $0.bookmarkID == id })?.autoplaySeconds ?? autoplaySettings.defaultSeconds
    }

    mutating func saveAutoplay(
        _ settings: BookmarkTourAutoplaySettings,
        durations: [UUID: Int]
    ) throws {
        try settings.validate()
        guard Set(durations.keys).isSubset(of: Set(items.map { $0.bookmarkID })) else {
            throw BookmarkTourError.invalid("An autoplay time refers to a stop that is no longer in this tour")
        }
        guard durations.values.allSatisfy({ BookmarkTourAutoplaySettings.allowedSeconds.contains($0) }) else {
            throw BookmarkTourError.invalid("Choose an autoplay time between 5 and 600 seconds for each stop")
        }
        autoplay = settings
        for index in items.indices {
            items[index].autoplaySeconds = durations[items[index].bookmarkID]
        }
    }
}
