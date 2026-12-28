import Foundation

public enum PrivacyDetailCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case name
    case contact
    case location
    case financial
    case health
    case other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .name: return "Name"
        case .contact: return "Contact Details"
        case .location: return "Location"
        case .financial: return "Financial Details"
        case .health: return "Health Information"
        case .other: return "Other Personal Information"
        }
    }
}

public enum PrivacyReviewDecision: String, Codable, CaseIterable, Identifiable, Sendable {
    case pending
    case exclude
    case cleared

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pending: return "Needs Review"
        case .exclude: return "Exclude When Sharing"
        case .cleared: return "Cleared for Sharing"
        }
    }
}

public enum PrivacyPlaybackMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case shared
    case pendingReview
    case excludedReview
    case original

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .shared: return "Shared Listening"
        case .pendingReview: return "Review Pending Details"
        case .excludedReview: return "Review Excluded Audio"
        case .original: return "Original Private Listening"
        }
    }
}

public struct PrivacyDetail: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var category: PrivacyDetailCategory
    public var decision: PrivacyReviewDecision
    public var note: String

    public init(id: UUID = UUID(), title: String, start: TimeInterval, end: TimeInterval,
                category: PrivacyDetailCategory = .other, decision: PrivacyReviewDecision = .pending,
                note: String = "") {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.category = category
        self.decision = decision
        self.note = note
    }

    public func cleaned() throws -> PrivacyDetail {
        var value = self
        value.title = try AudioToolText.name(title, label: "privacy detail")
        value.note = AudioToolText.clean(note)
        return value
    }
}

public struct PrivacyTimelinePiece: Equatable, Identifiable, Sendable {
    public var id: Int
    public var originalStart: TimeInterval
    public var originalEnd: TimeInterval
    public var sharedStart: TimeInterval
    public var sharedEnd: TimeInterval
}

public struct AudioPrivacyDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var details: [PrivacyDetail]
}

public struct AudioPrivacyProject: AudioProject {
    public static let kindName = "audio privacy review"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var details: [PrivacyDetail] = []
    public var padding: TimeInterval = 1
    public var mode = PrivacyPlaybackMode.shared
    public var timeline = ListenerTimelinePlayback()

    public var position: TimeInterval { timeline.position }

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public var orderedDetails: [PrivacyDetail] {
        details.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map(\.element)
    }

    public var pendingCount: Int {
        details.filter { $0.decision == .pending }.count
    }

    public func paddedRange(_ detail: PrivacyDetail) -> ListenerTimeRange {
        ListenerTimeRange(max(audio.start, detail.start - padding), min(audio.end, detail.end + padding))
    }

    public var excludedSegments: [AudioToolSegment] {
        let ranges = details.filter { $0.decision != .cleared }.map { paddedRange($0) }
        var result = ListenerTimelinePlayback.merged(audio: audio, ranges: ranges)
        guard !result.isEmpty else { return [] }
        if result[0].start - audio.start < 0.1 {
            result[0].start = audio.start
        }
        if audio.end - result[result.count - 1].end < 0.1 {
            result[result.count - 1].end = audio.end
        }
        var index = 0
        while index + 1 < result.count {
            if result[index + 1].start - result[index].end < 0.1 {
                result[index].end = result[index + 1].end
                result.remove(at: index + 1)
            } else {
                index += 1
            }
        }
        return result
    }

    public var sharedSegments: [AudioToolSegment] {
        ListenerTimelinePlayback.complement(
            audio: audio,
            excluding: excludedSegments.map { ListenerTimeRange($0.start, $0.end) }
        )
    }

    public var sharedTimeline: [PrivacyTimelinePiece] {
        var cursor: TimeInterval = 0
        return sharedSegments.enumerated().map { index, segment in
            let piece = PrivacyTimelinePiece(
                id: index, originalStart: segment.start, originalEnd: segment.end,
                sharedStart: cursor, sharedEnd: cursor + segment.duration
            )
            cursor += segment.duration
            return piece
        }
    }

    public var sharedDuration: TimeInterval {
        sharedSegments.reduce(0) { $0 + $1.duration }
    }

    public var excludedDuration: TimeInterval {
        max(0, audio.duration - sharedDuration)
    }

    public func sharedTime(forOriginal time: TimeInterval) throws -> TimeInterval {
        guard time.isFinite, time >= audio.start, time <= audio.end else {
            throw AudioToolError.invalid("Choose a position inside the original episode")
        }
        if time == audio.end { return sharedDuration }
        for piece in sharedTimeline {
            if time < piece.originalStart { return piece.sharedStart }
            if time < piece.originalEnd {
                return piece.sharedStart + time - piece.originalStart
            }
        }
        return sharedDuration
    }

    public func originalTime(forShared time: TimeInterval) throws -> TimeInterval {
        let pieces = sharedTimeline
        guard time.isFinite, time >= 0, time < sharedDuration,
              let piece = pieces.first(where: { time >= $0.sharedStart && time < $0.sharedEnd }) else {
            throw AudioToolError.invalid("Choose a position inside the shared listening timeline")
        }
        return min(piece.originalStart + time - piece.sharedStart, piece.originalEnd)
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard padding.isFinite, padding >= 0, padding <= 30 else {
            throw AudioToolError.invalid("Padding must be between 0 and 30 seconds")
        }
        guard details.count <= 300, Set(details.map(\.id)).count == details.count else {
            throw AudioToolError.invalid("Save up to 300 privacy details with unique identifiers")
        }
        for detail in details {
            try ListenerEntryValidation.text(detail.title, label: "privacy detail")
            try ListenerEntryValidation.range(start: detail.start, end: detail.end, audio: audio)
            try ListenerEntryValidation.note(detail.note)
        }
    }

    private mutating func change(_ body: (inout AudioPrivacyProject) throws -> Void) throws {
        var next = self
        try body(&next)
        try next.validate()
        next.timeline.reconcile(next.playbackSegments, audio: next.audio)
        try next.validate()
        self = next
    }

    private func index(of detailID: UUID) throws -> Int {
        guard let index = details.firstIndex(where: { $0.id == detailID }) else {
            throw AudioToolError.invalid("This privacy detail no longer exists")
        }
        return index
    }

    public mutating func save(_ detail: PrivacyDetail) throws {
        var value = try detail.cleaned()
        try change { next in
            if let index = next.details.firstIndex(where: { $0.id == value.id }) {
                let previous = next.details[index]
                if previous.start != value.start || previous.end != value.end ||
                    previous.category != value.category || previous.title != value.title {
                    value.decision = .pending
                }
                next.details[index] = value
            } else {
                next.details.append(value)
            }
        }
    }

    public mutating func remove(_ detailID: UUID) throws {
        _ = try index(of: detailID)
        try change { $0.details.removeAll { $0.id == detailID } }
    }

    public mutating func decide(_ detailID: UUID, decision: PrivacyReviewDecision) throws {
        let index = try index(of: detailID)
        try change { $0.details[index].decision = decision }
    }

    public mutating func decidePending(category: PrivacyDetailCategory?, decision: PrivacyReviewDecision) throws {
        guard decision != .pending else {
            throw AudioToolError.invalid("Choose whether to exclude or clear the pending details")
        }
        let affected = Set(details.filter {
            $0.decision == .pending && (category == nil || $0.category == category)
        }.map(\.id))
        guard !affected.isEmpty else {
            throw AudioToolError.invalid("There are no matching details waiting for review")
        }
        try change { next in
            for i in next.details.indices where affected.contains(next.details[i].id) {
                next.details[i].decision = decision
            }
        }
    }

    public mutating func setPadding(_ value: TimeInterval) throws {
        try change { $0.padding = value }
    }

    public var mergeableCount: Int {
        var count = 0
        for category in PrivacyDetailCategory.allCases {
            for decision in PrivacyReviewDecision.allCases {
                let group = orderedDetails.filter { $0.category == category && $0.decision == decision }
                var end: TimeInterval?
                for detail in group {
                    if let current = end, detail.start <= current {
                        count += 1
                        end = max(current, detail.end)
                    } else {
                        end = detail.end
                    }
                }
            }
        }
        return count
    }

    public mutating func mergeOverlapping() throws {
        guard mergeableCount > 0 else {
            throw AudioToolError.invalid("There are no overlapping details with the same category and review decision")
        }
        var result: [PrivacyDetail] = []
        for detail in orderedDetails {
            if let index = result.lastIndex(where: {
                $0.category == detail.category && $0.decision == detail.decision
            }), detail.start <= result[index].end {
                result[index].end = max(result[index].end, detail.end)
                let notes = [result[index].note, detail.title == result[index].title ? "" : detail.title, detail.note]
                    .filter { !$0.isEmpty }
                var unique: [String] = []
                for note in notes where !unique.contains(note) { unique.append(note) }
                result[index].note = String(unique.joined(separator: "\n").prefix(2000))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                result.append(detail)
            }
        }
        try change { $0.details = result }
    }

    @discardableResult
    public mutating func scanTranscript(_ text: String, customTerms: String) throws -> Int {
        let input = AudioToolText.clean(text)
        guard !input.isEmpty else {
            throw AudioToolError.invalid("Enter timestamped transcript lines to scan")
        }
        guard input.utf8.count <= 1_000_000 else {
            throw AudioToolError.invalid("Scan a transcript smaller than 1 MB")
        }
        let lines = input.components(separatedBy: .newlines).enumerated().filter {
            !AudioToolText.clean($0.element).isEmpty
        }
        guard lines.count <= 2000 else {
            throw AudioToolError.invalid("Scan up to 2,000 transcript lines at a time")
        }
        var terms: [String] = []
        for raw in customTerms.components(separatedBy: ",") {
            let term = AudioToolText.clean(raw)
            if term.isEmpty { continue }
            guard term.count >= 2, term.count <= 100 else {
                throw AudioToolError.invalid("Each custom term must contain 2 to 100 characters")
            }
            if !terms.contains(where: { $0.caseInsensitiveCompare(term) == .orderedSame }) {
                terms.append(term)
            }
        }
        guard terms.count <= 30 else {
            throw AudioToolError.invalid("Enter up to 30 custom terms")
        }
        let email = try NSRegularExpression(pattern: #"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#, options: [.caseInsensitive])
        let phone = try NSRegularExpression(pattern: #"(?<![0-9])(?:\+?[0-9][ ()-]*){9,15}(?![0-9])"#)
        var added: [PrivacyDetail] = []
        let existing = details

        func append(_ title: String, category: PrivacyDetailCategory, start: TimeInterval, end: TimeInterval) {
            let value = String(title.prefix(200)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { return }
            let duplicate = (existing + added).contains {
                $0.start == start && $0.end == end && $0.category == category &&
                $0.title.caseInsensitiveCompare(value) == .orderedSame
            }
            if !duplicate {
                added.append(PrivacyDetail(title: value, start: start, end: end, category: category))
            }
        }

        for (offset, line) in lines {
            let parts = line.components(separatedBy: "|")
            guard parts.count >= 2 else {
                throw AudioToolError.invalid("Line \(offset + 1): use start-end | transcript text")
            }
            let times = parts[0].components(separatedBy: "-")
            guard times.count == 2 else {
                throw AudioToolError.invalid("Line \(offset + 1): enter a start and end time separated by a hyphen")
            }
            let start: TimeInterval
            let end: TimeInterval
            do {
                start = try AudioToolText.parse(times[0])
                end = try AudioToolText.parse(times[1])
                try ListenerEntryValidation.range(start: start, end: end, audio: audio)
            } catch {
                throw AudioToolError.invalid("Line \(offset + 1): \(error.localizedDescription)")
            }
            let content = AudioToolText.clean(parts.dropFirst().joined(separator: "|"))
            guard !content.isEmpty else {
                throw AudioToolError.invalid("Line \(offset + 1): enter transcript text")
            }
            let source = content as NSString
            let range = NSRange(location: 0, length: source.length)
            for match in email.matches(in: content, range: range) {
                append(source.substring(with: match.range), category: .contact, start: start, end: end)
            }
            for match in phone.matches(in: content, range: range) {
                let candidate = AudioToolText.clean(source.substring(with: match.range))
                let digits = candidate.filter { $0 >= "0" && $0 <= "9" }.count
                if (9...15).contains(digits) {
                    append(candidate, category: .contact, start: start, end: end)
                }
            }
            for term in terms where content.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) != nil {
                append(term, category: .name, start: start, end: end)
            }
        }
        if !added.isEmpty {
            try change { $0.details.append(contentsOf: added) }
        }
        return added.count
    }

    public var playbackSegments: [AudioToolSegment] {
        switch mode {
        case .shared:
            return sharedSegments
        case .pendingReview:
            return ListenerTimelinePlayback.merged(
                audio: audio, ranges: details.filter { $0.decision == .pending }.map { paddedRange($0) }
            )
        case .excludedReview:
            return excludedSegments
        case .original:
            return [audio]
        }
    }

    public mutating func setMode(_ value: PrivacyPlaybackMode) throws {
        guard value != mode else { return }
        try change {
            $0.mode = value
            $0.restart()
        }
    }

    public mutating func review(_ detailID: UUID) throws {
        let detail = details[try index(of: detailID)]
        try change { next in
            next.mode = .original
            try next.timeline.seek(to: max(next.audio.start, detail.start - next.padding),
                                   segments: [next.audio], audio: next.audio)
        }
    }

    public mutating func seekShared(_ time: TimeInterval) throws {
        let original = try originalTime(forShared: time)
        try change { next in
            next.mode = .shared
            try next.timeline.seek(to: original, segments: next.sharedSegments, audio: next.audio)
        }
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        let previousTrackID = audio.trackID
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.details.removeAll { $0.end > track.duration }
            }
            if next.audio.trackID != previousTrackID {
                for i in next.details.indices where next.details[i].decision == .cleared {
                    next.details[i].decision = .pending
                }
            }
            next.mode = .shared
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "No audio matches this privacy playback mode")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ time: TimeInterval) {
        timeline.record(time, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished the privacy review playback")
    }

    public mutating func seekPlayback(to time: TimeInterval) throws {
        try timeline.seek(to: time, segments: playbackSegments, audio: audio)
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        timeline.boundaryChanged(from: segment, segments: playbackSegments, audio: audio)
    }

    public func resolvedSeekPosition(for requested: TimeInterval) throws -> TimeInterval {
        try playbackCursor().position
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(AudioPrivacyDocument(
            format: "audio-player-privacy-review", version: 1, details: details
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(AudioPrivacyDocument.self, from: data)
        guard document.format == "audio-player-privacy-review", document.version == 1 else {
            throw AudioToolError.invalid("This privacy review format or version is not supported")
        }
        guard !document.details.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any privacy details")
        }
        guard Set(document.details.map(\.id)).count == document.details.count else {
            throw AudioToolError.invalid("The imported privacy review contains duplicate identifiers")
        }
        let imported = try document.details.map { detail -> PrivacyDetail in
            var value = try detail.cleaned()
            value.id = UUID()
            if value.decision == .cleared { value.decision = .pending }
            return value
        }
        try change { next in
            next.details = (replacing ? [] : next.details) + imported
            next.mode = .shared
            next.restart()
        }
    }

    public func csvData() -> Data {
        var lines = ["detail,category,decision,start_seconds,end_seconds,note"]
        for detail in orderedDetails {
            lines.append([
                ListenerCSV.field(detail.title),
                ListenerCSV.field(detail.category.title),
                ListenerCSV.field(detail.decision.title),
                String(detail.start), String(detail.end),
                ListenerCSV.field(detail.note)
            ].joined(separator: ","))
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    public func sharedReportData() throws -> Data {
        try validate()
        guard pendingCount == 0 else {
            throw AudioToolError.invalid("Review all pending privacy details before exporting a shared report")
        }
        var lines = [
            "# Shared Listening Timeline", "",
            "Original duration: \(AudioToolText.format(audio.duration))",
            "Shared duration: \(AudioToolText.format(sharedDuration))", "",
            "| Shared start | Shared end | Original start | Original end |",
            "| --- | --- | --- | --- |"
        ]
        for piece in sharedTimeline {
            lines.append("| \(AudioToolText.format(piece.sharedStart)) | \(AudioToolText.format(piece.sharedEnd)) | \(AudioToolText.format(piece.originalStart)) | \(AudioToolText.format(piece.originalEnd)) |")
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
}
