import Foundation

public enum RecordingComparisonError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

public enum RecordingSide: String, Codable, CaseIterable, Identifiable, Sendable {
    case a
    case b

    public var id: String { rawValue }
    public var title: String { self == .a ? "A" : "B" }
    public var opposite: RecordingSide { self == .a ? .b : .a }
}

public struct RecordingAlignmentAnchor: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var timeA: TimeInterval
    public var timeB: TimeInterval
    public var label: String

    public init(id: UUID = UUID(), timeA: TimeInterval, timeB: TimeInterval, label: String = "") {
        self.id = id
        self.timeA = timeA
        self.timeB = timeB
        self.label = label
    }
}

public enum RecordingDifferenceKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case content
    case sound
    case timing
    case other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .content: return "Content"
        case .sound: return "Sound"
        case .timing: return "Timing"
        case .other: return "Other"
        }
    }
}

public struct RecordingDifference: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var timeA: TimeInterval
    public var kind: RecordingDifferenceKind
    public var note: String
    public var resolved: Bool

    public init(id: UUID = UUID(), timeA: TimeInterval, kind: RecordingDifferenceKind, note: String, resolved: Bool = false) {
        self.id = id
        self.timeA = timeA
        self.kind = kind
        self.note = note
        self.resolved = resolved
    }
}

public struct RecordingComparison: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var trackA: UUID
    public var trackB: UUID
    public var titleA: String
    public var titleB: String
    public var anchors: [RecordingAlignmentAnchor]
    public var differences: [RecordingDifference]
    public var preferred: RecordingSide?
    public var side: RecordingSide
    public var position: TimeInterval

    public init(id: UUID = UUID(), name: String, a: AudioTrack, b: AudioTrack) {
        self.id = id
        self.name = name
        self.trackA = a.id
        self.trackB = b.id
        self.titleA = a.title
        self.titleB = b.title
        self.anchors = []
        self.differences = []
        self.preferred = nil
        self.side = .a
        self.position = 0
    }

    public func trackID(for side: RecordingSide) -> UUID {
        side == .a ? trackA : trackB
    }

    public func title(for side: RecordingSide) -> String {
        side == .a ? titleA : titleB
    }

    public func mapped(_ time: TimeInterval, from source: RecordingSide) throws -> TimeInterval {
        guard time.isFinite, time >= 0 else {
            throw RecordingComparisonError.invalid("Choose a valid playback position")
        }
        guard let first = anchors.first, let last = anchors.last else { return time }

        func x(_ anchor: RecordingAlignmentAnchor) -> Double {
            source == .a ? anchor.timeA : anchor.timeB
        }
        func y(_ anchor: RecordingAlignmentAnchor) -> Double {
            source == .a ? anchor.timeB : anchor.timeA
        }

        let result: Double
        if time <= x(first) {
            result = y(first) + (time - x(first))
        } else if time >= x(last) {
            result = y(last) + (time - x(last))
        } else {
            var value = time
            for index in 0..<(anchors.count - 1) {
                let left = anchors[index]
                let right = anchors[index + 1]
                if time >= x(left) && time <= x(right) {
                    let fraction = (time - x(left)) / (x(right) - x(left))
                    value = y(left) + fraction * (y(right) - y(left))
                    break
                }
            }
            result = value
        }
        guard result.isFinite, result >= -0.000_001 else {
            throw RecordingComparisonError.invalid("This position occurs before the other recording begins")
        }
        return max(0, result)
    }

    public func validate() throws {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, name.count <= 200 else {
            throw RecordingComparisonError.invalid("Enter a comparison name of 1 to 200 characters")
        }
        guard trackA != trackB else {
            throw RecordingComparisonError.invalid("Choose two different recordings")
        }
        guard anchors.count <= 500, differences.count <= 1000 else {
            throw RecordingComparisonError.invalid("This comparison has too many alignment points or notes")
        }
        guard Set(anchors.map(\.id)).count == anchors.count,
              Set(differences.map(\.id)).count == differences.count else {
            throw RecordingComparisonError.invalid("This comparison contains duplicate identifiers")
        }
        var previous: RecordingAlignmentAnchor?
        for anchor in anchors {
            guard Self.validTime(anchor.timeA), Self.validTime(anchor.timeB), anchor.label.count <= 200 else {
                throw RecordingComparisonError.invalid("An alignment point has an invalid time or label")
            }
            if let previous {
                guard anchor.timeA > previous.timeA, anchor.timeB > previous.timeB else {
                    throw RecordingComparisonError.invalid("Alignment points must move forward in both recordings")
                }
            }
            previous = anchor
        }
        for difference in differences {
            guard Self.validTime(difference.timeA),
                  !difference.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  difference.note.count <= 2000 else {
                throw RecordingComparisonError.invalid("Enter a difference note of 1 to 2000 characters at a valid time")
            }
        }
        guard Self.validTime(position) else {
            throw RecordingComparisonError.invalid("The saved comparison position is invalid")
        }
    }

    public func validateTimes(a: AudioTrack, b: AudioTrack) throws {
        try validate()
        guard a.duration > 0, b.duration > 0 else {
            throw RecordingComparisonError.invalid("Both recordings need a known duration")
        }
        for anchor in anchors {
            guard anchor.timeA < a.duration, anchor.timeB < b.duration else {
                throw RecordingComparisonError.invalid("Each alignment point must be before the end of both recordings")
            }
        }
        for difference in differences where difference.timeA >= a.duration {
            throw RecordingComparisonError.invalid("A difference note is outside recording A")
        }
    }

    public static func validTime(_ time: TimeInterval) -> Bool {
        time.isFinite && time >= 0 && time <= 10_000_000
    }

    public static func suggestedAnchors(a: [Chapter], b: [Chapter], trackA: AudioTrack, trackB: AudioTrack) -> [RecordingAlignmentAnchor] {
        func key(_ value: String) -> String {
            value.trimmingCharacters(in: .whitespacesAndNewlines)
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        }
        let left = ChapterIndex.chapters(a, for: trackA.id)
        let right = ChapterIndex.chapters(b, for: trackB.id)
        let leftCounts = Dictionary(grouping: left, by: { key($0.title) })
        let rightGroups = Dictionary(grouping: right, by: { key($0.title) })
        var result: [RecordingAlignmentAnchor] = []
        for chapter in left {
            let name = key(chapter.title)
            guard leftCounts[name]?.count == 1,
                  let matches = rightGroups[name], matches.count == 1,
                  let match = matches.first,
                  chapter.startTime < trackA.duration,
                  match.startTime < trackB.duration else { continue }
            if let last = result.last {
                guard chapter.startTime > last.timeA, match.startTime > last.timeB else { continue }
            }
            result.append(RecordingAlignmentAnchor(
                timeA: chapter.startTime,
                timeB: match.startTime,
                label: String(chapter.title.prefix(200))
            ))
            if result.count == 500 { break }
        }
        return result
    }

    public func report() -> String {
        var lines = [
            "# \(name)",
            "",
            "A: \(titleA)",
            "",
            "B: \(titleB)",
            "",
            "Preferred recording: \(preferred?.title ?? "Not chosen")",
            "",
            "## Alignment",
            ""
        ]
        if anchors.isEmpty {
            lines.append("The recordings use the same timeline.")
        } else {
            for anchor in anchors {
                let label = anchor.label.isEmpty ? "" : " \(anchor.label)"
                lines.append("- A \(Self.format(anchor.timeA)), B \(Self.format(anchor.timeB))\(label)")
            }
        }
        lines.append(contentsOf: ["", "## Differences", ""])
        if differences.isEmpty {
            lines.append("No differences recorded.")
        }
        for difference in differences.sorted(by: { $0.timeA < $1.timeA }) {
            let bTime: String
            if let mapped = try? mapped(difference.timeA, from: .a) {
                bTime = Self.format(mapped)
            } else {
                bTime = "Unavailable"
            }
            let status = difference.resolved ? "Resolved" : "Open"
            lines.append("- A \(Self.format(difference.timeA)), B \(bTime) [\(difference.kind.title), \(status)]")
            for line in difference.note.components(separatedBy: .newlines) {
                lines.append("  \(line)")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public static func format(_ time: TimeInterval) -> String {
        let safe = time.isFinite ? min(max(0, time), 10_000_000) : 0
        let tenths = Int((safe * 10).rounded())
        let hours = tenths / 36_000
        let minutes = (tenths / 600) % 60
        let seconds = (tenths / 10) % 60
        let fraction = tenths % 10
        if hours > 0 {
            return String(format: "%d:%02d:%02d.%d", hours, minutes, seconds, fraction)
        }
        return String(format: "%d:%02d.%d", minutes, seconds, fraction)
    }

    public static func parseTime(_ text: String) throws -> TimeInterval {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = value.components(separatedBy: ":")
        guard (1...3).contains(parts.count), parts.allSatisfy({ !$0.isEmpty }) else {
            throw RecordingComparisonError.invalid("Enter a time as seconds, minutes:seconds, or hours:minutes:seconds")
        }
        var total = 0.0
        for (index, part) in parts.enumerated() {
            let isLast = index == parts.count - 1
            let allowed = part.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || (isLast && $0 == 46) }
            guard allowed, let number = Double(part), number.isFinite, number >= 0 else {
                throw RecordingComparisonError.invalid("Enter a valid non-negative time")
            }
            if index > 0 && number >= 60 {
                throw RecordingComparisonError.invalid("Minutes and seconds after a colon must be less than 60")
            }
            total = total * 60 + number
        }
        guard validTime(total) else {
            throw RecordingComparisonError.invalid("The time is too large")
        }
        return total
    }
}

public struct RecordingComparisonState: StudyPersistedState {
    public var comparisons: [RecordingComparison] = []
    public var selectedID: UUID? = nil

    public init() {}

    public var selected: RecordingComparison? {
        comparisons.first { $0.id == selectedID }
    }

    public func validate() throws {
        guard comparisons.count <= 200 else {
            throw RecordingComparisonError.invalid("You can save up to 200 recording comparisons")
        }
        guard Set(comparisons.map(\.id)).count == comparisons.count else {
            throw RecordingComparisonError.invalid("Saved comparisons contain duplicate identifiers")
        }
        for comparison in comparisons { try comparison.validate() }
        if let selectedID, !comparisons.contains(where: { $0.id == selectedID }) {
            throw RecordingComparisonError.invalid("The selected comparison no longer exists")
        }
    }
}
