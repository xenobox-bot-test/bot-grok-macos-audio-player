import Foundation

public enum TranscriptChapterDetail: String, CaseIterable, Identifiable, Sendable {
    case detailed
    case balanced
    case broad

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .detailed: return "Detailed"
        case .balanced: return "Balanced"
        case .broad: return "Broad"
        }
    }

    var timing: (minimum: Double, target: Double, maximum: Double) {
        switch self {
        case .detailed: return (20, 60, 100)
        case .balanced: return (40, 150, 240)
        case .broad: return (80, 300, 480)
        }
    }
}

public enum TranscriptChapterReason: String, Equatable, Sendable {
    case beginning = "Start of episode"
    case topicChange = "Topic change"
    case transition = "New topic announced"
    case pause = "Pause in speech"
    case interval = "Long section divided"
    case manual = "Added by you"
}

public enum TranscriptChapterSaveMode: String, CaseIterable, Identifiable, Sendable {
    case keepExisting
    case replaceUserChapters

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .keepExisting: return "Keep existing chapters"
        case .replaceUserChapters: return "Replace my chapters"
        }
    }
}

public struct GeneratedTranscriptChapter: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var timeText: String
    public var isIncluded: Bool
    public var reason: TranscriptChapterReason
    public var excerpt: String
    public var excludedForConflict: Bool

    public init(
        id: UUID = UUID(),
        title: String,
        startTime: TimeInterval,
        isIncluded: Bool = true,
        reason: TranscriptChapterReason,
        excerpt: String
    ) {
        self.id = id
        self.title = title
        self.timeText = TranscriptChapterGenerator.formatTime(startTime)
        self.isIncluded = isIncluded
        self.reason = reason
        self.excerpt = excerpt
        self.excludedForConflict = false
    }

    public var startTime: TimeInterval? {
        BookmarkTourBookmarkRecreation.parseTime(timeText)
    }
}

public struct TranscriptChapterDraft: Equatable, Sendable {
    public let trackID: UUID
    public let duration: TimeInterval
    public let cues: [TranscriptCue]
    public var chapters: [GeneratedTranscriptChapter]
    public let detail: TranscriptChapterDetail

    public init(
        trackID: UUID,
        duration: TimeInterval,
        cues: [TranscriptCue],
        chapters: [GeneratedTranscriptChapter],
        detail: TranscriptChapterDetail
    ) {
        self.trackID = trackID
        self.duration = duration
        self.cues = cues
        self.chapters = chapters
        self.detail = detail
    }

    public var selectedCount: Int {
        chapters.filter { $0.isIncluded }.count
    }

    public func retainedChapters(
        existing: [Chapter],
        userChapterIDs: Set<UUID>,
        mode: TranscriptChapterSaveMode
    ) -> [Chapter] {
        existing.filter {
            $0.trackID == trackID && (mode == .keepExisting || !userChapterIDs.contains($0.id))
        }
    }

    public func conflict(for chapter: GeneratedTranscriptChapter, retained: [Chapter]) -> Chapter? {
        guard let time = chapter.startTime else { return nil }
        return retained.first { abs($0.startTime - time) < UserChapterLog.duplicateTolerance }
    }

    public mutating func updateConflicts(
        existing: [Chapter],
        userChapterIDs: Set<UUID>,
        mode: TranscriptChapterSaveMode
    ) {
        let retained = retainedChapters(existing: existing, userChapterIDs: userChapterIDs, mode: mode)
        for index in chapters.indices {
            if conflict(for: chapters[index], retained: retained) != nil {
                if chapters[index].isIncluded {
                    chapters[index].isIncluded = false
                    chapters[index].excludedForConflict = true
                }
            } else if chapters[index].excludedForConflict {
                chapters[index].isIncluded = true
                chapters[index].excludedForConflict = false
            }
        }
    }

    public mutating func setIncluded(_ included: Bool, id: UUID) {
        guard let index = chapters.firstIndex(where: { $0.id == id }) else { return }
        chapters[index].isIncluded = included
        chapters[index].excludedForConflict = false
    }

    public func problem(
        existing: [Chapter],
        userChapterIDs: Set<UUID>,
        mode: TranscriptChapterSaveMode
    ) -> String? {
        let selected = chapters.filter { $0.isIncluded }
        guard !selected.isEmpty else { return "Select at least one chapter to save" }
        let retained = retainedChapters(existing: existing, userChapterIDs: userChapterIDs, mode: mode)
        var times: [TimeInterval] = []
        for chapter in selected {
            let title = chapter.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty { return "Enter a title for every selected chapter" }
            if title.count > 120 { return "Chapter titles can contain up to 120 characters" }
            guard let time = chapter.startTime else {
                return "Enter a valid start time for \(title), such as 2:30"
            }
            if duration > 0 && time >= duration {
                return "\(title) starts at or beyond the end of the episode"
            }
            if let existing = conflict(for: chapter, retained: retained) {
                return "\(title) overlaps the existing chapter \(existing.title)"
            }
            if times.contains(where: { abs($0 - time) < UserChapterLog.duplicateTolerance }) {
                return "Two selected chapters start at nearly the same time"
            }
            times.append(time)
        }
        return nil
    }

    public func makeChapters() -> [Chapter] {
        let result = chapters.compactMap { chapter -> Chapter? in
            guard chapter.isIncluded, let time = chapter.startTime else { return nil }
            return Chapter(id: chapter.id, trackID: trackID, title: chapter.title, startTime: time)
        }
        return ChapterIndex.chapters(result, for: trackID)
    }

    public mutating func mergeWithNext(id: UUID, retained: [Chapter] = []) -> Bool {
        guard let index = chapters.firstIndex(where: { $0.id == id }),
              index + 1 < chapters.count else { return false }
        let next = chapters[index + 1]
        var current = chapters[index]
        let combinedExcerpt = TranscriptChapterGenerator.excerpt([current.excerpt, next.excerpt])
        if conflict(for: current, retained: retained) != nil,
           next.isIncluded,
           next.startTime != nil,
           conflict(for: next, retained: retained) == nil {
            current = next
        } else {
            if !current.isIncluded && next.isIncluded {
                current.title = next.title
            }
            current.isIncluded = current.isIncluded || next.isIncluded
        }
        current.excludedForConflict = false
        current.excerpt = combinedExcerpt
        chapters[index] = current
        chapters.remove(at: index + 1)
        return true
    }

    public func sectionEnd(at index: Int) -> TimeInterval {
        guard chapters.indices.contains(index), let start = chapters[index].startTime else { return duration }
        let later = chapters.compactMap { $0.startTime }.filter { $0 > start }
        if let next = later.min() { return next }
        return max(duration, cues.last?.endTime ?? start)
    }

    public func splitTime(for id: UUID) -> TimeInterval? {
        guard let index = chapters.firstIndex(where: { $0.id == id }),
              let start = chapters[index].startTime else { return nil }
        let end = sectionEnd(at: index)
        let candidates = cues.filter {
            $0.startTime - start >= UserChapterLog.duplicateTolerance &&
            end - $0.startTime >= UserChapterLog.duplicateTolerance
        }
        let middle = start + (end - start) / 2
        return candidates.min {
            abs($0.startTime - middle) < abs($1.startTime - middle)
        }?.startTime
    }

    @discardableResult
    public mutating func addChapter(at time: TimeInterval) -> Bool {
        guard time.isFinite, time >= 0 else { return false }
        if duration > 0 && time >= duration { return false }
        guard chapters.allSatisfy({ $0.startTime != nil }) else { return false }
        let formatted = TranscriptChapterGenerator.formatTime(time)
        guard let rounded = BookmarkTourBookmarkRecreation.parseTime(formatted) else { return false }
        if duration > 0 && rounded >= duration { return false }
        guard !chapters.contains(where: {
            abs(($0.startTime ?? 0) - rounded) < UserChapterLog.duplicateTolerance
        }) else { return false }

        let end = chapters.compactMap { $0.startTime }.filter { $0 > rounded }.min()
            ?? max(duration, cues.last?.endTime ?? rounded)
        let section = cues.filter { $0.startTime >= rounded && $0.startTime < end }
        let number = chapters.count + 1
        let title = TranscriptChapterGenerator.title(for: section, fallback: "Chapter \(number)")
        let chapter = GeneratedTranscriptChapter(
            title: title,
            startTime: rounded,
            reason: .manual,
            excerpt: TranscriptChapterGenerator.excerpt(section.map { $0.text })
        )
        let insertion = chapters.firstIndex { ($0.startTime ?? 0) > rounded } ?? chapters.count
        chapters.insert(chapter, at: insertion)
        return true
    }

    public func timestampText(existing: [Chapter], userChapterIDs: Set<UUID>, mode: TranscriptChapterSaveMode) -> String {
        let retained = retainedChapters(existing: existing, userChapterIDs: userChapterIDs, mode: mode)
        let combined = ChapterIndex.chapters(retained + makeChapters(), for: trackID)
        return combined.map { chapter in
            let title = chapter.title.components(separatedBy: .newlines).joined(separator: " ")
            return "\(TranscriptChapterGenerator.formatTime(chapter.startTime)) \(title)"
        }.joined(separator: "\n")
    }
}

public enum TranscriptChapterGenerator {
    private static let stopWords: Set<String> = Set("""
    the and that this with you your are was were have has had for from they them their there then than
    what when where which who why how will would could should can could about into just like really
    some more most very also because been being did does doing not but our out its it's all any one
    here now get got going gonna want think know say said says see let lets yes yeah okay well
    actually something things thing these those other another much many make made way even still
    only over after before again back today welcome hello thanks thank listening podcast episode
    moving move talk talking next topic finally conclusion wrap let's we're that's there's
    그리고 그래서 그런데 하지만 그러면 이제 이번 이번에는 오늘 우리 저는 제가 그냥 정말 조금
    이것 그것 저것 여기 거기 다시 다음 주제 마지막으로 정리하면 있습니다 합니다 입니다 하는
    하고 있는 없는 것은 것을 수가 대한 대해 위해 통해 이런 그런 저런 안녕하세요 감사합니다
    """.split(whereSeparator: { $0.isWhitespace }).map(String.init))

    private static let transitions = [
        "moving on", "let's move", "let us move", "next topic", "another topic", "turning to",
        "now let's", "let's talk about", "in conclusion", "to wrap up", "finally,",
        "chapter ", "topic:", "다음 주제", "이번에는", "이제 ", "마지막으로", "정리하면", "챕터", "주제:"
    ]

    public static func formatTime(_ time: TimeInterval) -> String {
        guard time.isFinite, time >= 0, time < 1_000_000_000 else { return "" }
        let milliseconds = Int((time * 1000).rounded())
        let total = milliseconds / 1000
        let fraction = milliseconds % 1000
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        var result: String
        if hours > 0 {
            result = String(format: "%d:%02d:%02d", hours, minutes, seconds)
        } else {
            result = String(format: "%d:%02d", minutes, seconds)
        }
        if fraction > 0 {
            result += String(format: ".%03d", fraction)
        }
        return result
    }

    static func content(_ text: String) -> String {
        let flat = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard let colon = flat.firstIndex(of: ":") else { return flat }
        let prefix = String(flat[..<colon])
        let lower = prefix.lowercased()
        if lower.hasPrefix("chapter") || lower.hasPrefix("챕터") || lower == "topic" || lower == "주제" {
            return flat
        }
        if !prefix.isEmpty, prefix.count <= 24, prefix.split(separator: " ").count <= 3 {
            return String(flat[flat.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        }
        return flat
    }

    static func tokens(_ text: String) -> [String] {
        let parts = content(text).lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)
        let suffixes = ["에서는", "으로는", "에서", "으로", "에게", "까지", "부터", "은", "는", "이", "가", "을", "를", "의", "에", "와", "과", "도"]
        return parts.compactMap { part in
            var word = part
            guard !word.isEmpty, !stopWords.contains(word) else { return nil }
            let korean = word.unicodeScalars.allSatisfy { (0xAC00...0xD7A3).contains(Int($0.value)) }
            if korean {
                if word.count >= 3 {
                    for suffix in suffixes where word.hasSuffix(suffix) && word.count - suffix.count >= 2 {
                        word = String(word.dropLast(suffix.count))
                        break
                    }
                }
            } else if word.count < 3 {
                return nil
            }
            guard !word.allSatisfy({ $0.isNumber }), !stopWords.contains(word) else { return nil }
            return word
        }
    }

    static func excerpt(_ texts: [String]) -> String {
        let joined = texts.map { content($0) }.filter { !$0.isEmpty }.joined(separator: " ")
        if joined.count <= 240 { return joined }
        return String(joined.prefix(239)) + "…"
    }

    private static func explicitTitle(_ text: String) -> String? {
        let value = content(text)
        let lower = value.lowercased()
        guard ["chapter ", "chapter:", "챕터", "topic:", "주제:"].contains(where: { lower.hasPrefix($0) }) else {
            return nil
        }
        if let colon = value.firstIndex(of: ":") {
            let rest = value[value.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if !rest.isEmpty { return String(rest.prefix(70)) }
        }
        return value.count <= 70 ? value : nil
    }

    private static func frequency(_ cues: [TranscriptCue]) -> [String: Int] {
        var result: [String: Int] = [:]
        for cue in cues {
            for token in tokens(cue.text) {
                result[token, default: 0] += 1
            }
        }
        return result
    }

    static func title(
        for cues: [TranscriptCue],
        fallback: String,
        documentFrequency: [String: Int] = [:],
        sectionCount: Int = 1
    ) -> String {
        if let first = cues.first, let explicit = explicitTitle(first.text) {
            return explicit
        }
        var counts: [String: Double] = [:]
        var order: [String: Int] = [:]
        for (index, cue) in cues.enumerated() {
            for token in tokens(cue.text) {
                counts[token, default: 0] += index == 0 ? 1.25 : 1
                if order[token] == nil { order[token] = order.count }
            }
        }
        func score(_ word: String) -> Double {
            let count = counts[word] ?? 0
            let documents = Double(documentFrequency[word] ?? 0)
            return count * log(1 + Double(sectionCount) / (1 + documents))
        }
        let ranked = counts.keys.sorted { lhs, rhs in
            let left = score(lhs)
            let right = score(rhs)
            if left != right { return left > right }
            return (order[lhs] ?? 0) < (order[rhs] ?? 0)
        }
        let chosen = ranked.prefix(3).sorted { (order[$0] ?? 0) < (order[$1] ?? 0) }
        guard !chosen.isEmpty else {
            if let first = cues.first {
                let text = content(first.text)
                if !text.isEmpty { return String(text.prefix(50)) }
            }
            return fallback
        }
        return chosen.map { word in
            String(word.prefix(1)).uppercased() + String(word.dropFirst())
        }.joined(separator: ", ")
    }

    private static func similarity(_ lhs: [String: Int], _ rhs: [String: Int]) -> Double {
        var dot = 0.0
        var left = 0.0
        var right = 0.0
        for (word, count) in lhs {
            let value = Double(count)
            left += value * value
            dot += value * Double(rhs[word] ?? 0)
        }
        for count in rhs.values {
            right += Double(count * count)
        }
        guard left > 0, right > 0 else { return 0 }
        return dot / sqrt(left * right)
    }

    public static func generate(
        cues source: [TranscriptCue],
        trackID: UUID,
        duration: TimeInterval,
        offset: TimeInterval = 0,
        detail: TranscriptChapterDetail = .balanced
    ) -> TranscriptChapterDraft {
        let safeDuration = duration.isFinite ? max(0, duration) : 0
        let safeOffset = offset.isFinite ? offset : 0
        var adjusted: [TranscriptCue] = []
        for cue in source {
            guard cue.startTime.isFinite, cue.endTime.isFinite,
                  cue.startTime >= 0, cue.endTime > cue.startTime,
                  cue.endTime < 1_000_000_000,
                  !cue.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let start = max(0, cue.startTime - safeOffset)
            let end = cue.endTime - safeOffset
            guard end > start else { continue }
            if safeDuration > 0 && start >= safeDuration { continue }
            adjusted.append(TranscriptCue(
                id: cue.id,
                startTime: start,
                endTime: safeDuration > 0 ? min(end, safeDuration) : end,
                text: cue.text
            ))
        }
        adjusted = adjusted.enumerated().sorted { lhs, rhs in
            if lhs.element.startTime != rhs.element.startTime {
                return lhs.element.startTime < rhs.element.startTime
            }
            return lhs.offset < rhs.offset
        }.map { $0.element }

        guard !adjusted.isEmpty else {
            return TranscriptChapterDraft(trackID: trackID, duration: safeDuration, cues: [], chapters: [], detail: detail)
        }

        let end = safeDuration > 0 ? safeDuration : (adjusted.map { $0.endTime }.max() ?? 0)
        let base = detail.timing
        let factor = end < base.target * 2 ? max(0.25, end / (base.target * 2)) : 1
        let minimum = max(1, base.minimum * factor)
        let target = max(2, base.target * factor)
        let maximum = max(3, base.maximum * factor)
        let cueTokens = adjusted.map { tokens($0.text) }

        var previousEnds: [TimeInterval] = []
        var latestEnd: TimeInterval = 0
        for cue in adjusted {
            previousEnds.append(latestEnd)
            latestEnd = max(latestEnd, cue.endTime)
        }

        func boundary(_ index: Int) -> (score: Double, reason: TranscriptChapterReason) {
            var before: [String: Int] = [:]
            var after: [String: Int] = [:]
            let time = adjusted[index].startTime
            var cursor = index - 1
            while cursor >= 0 && index - cursor <= 6 {
                if cursor < index - 1 && time - adjusted[cursor].startTime > 60 { break }
                for token in cueTokens[cursor] { before[token, default: 0] += 1 }
                cursor -= 1
            }
            cursor = index
            while cursor < adjusted.count && cursor - index < 6 {
                if cursor > index && adjusted[cursor].startTime - time > 60 { break }
                for token in cueTokens[cursor] { after[token, default: 0] += 1 }
                cursor += 1
            }
            let novelty = before.isEmpty || after.isEmpty ? 0 : 1 - similarity(before, after)
            let gap = max(0, time - previousEnds[index])
            let text = content(adjusted[index].text).lowercased()
            let transition = transitions.contains { text.hasPrefix($0) || text.contains(". " + $0) }
                || transitions.contains { phrase in
                    phrase.count >= 8 && text.prefix(60).contains(phrase)
                }
            var score = novelty * 0.8
            var reason: TranscriptChapterReason = novelty >= 0.65 ? .topicChange : .interval
            if gap >= 2 {
                score += min(gap, 8) / 8 * 0.6
                if gap >= 4 { reason = .pause }
            }
            let previous = adjusted[index - 1].text.trimmingCharacters(in: .whitespacesAndNewlines)
            if previous.hasSuffix(".") || previous.hasSuffix("?") || previous.hasSuffix("!") {
                score += 0.1
            }
            if transition {
                score += 1.2
                reason = .transition
            }
            return (score, reason)
        }

        var boundaries: [(index: Int, reason: TranscriptChapterReason)] = [(0, .beginning)]
        var current = 0
        var cache: [Int: (score: Double, reason: TranscriptChapterReason)] = [:]

        while current + 1 < adjusted.count {
            let start = current == 0 ? 0 : adjusted[current].startTime
            var best: Int?
            var bestValue = -Double.infinity
            var bestReason = TranscriptChapterReason.interval
            var fallback: Int?
            var index = current + 1

            while index < adjusted.count {
                let time = adjusted[index].startTime
                let elapsed = time - start
                let rounded = (time * 1000).rounded() / 1000
                if elapsed >= minimum,
                   end - time >= minimum * 0.5,
                   safeDuration == 0 || rounded < safeDuration {
                    if elapsed > maximum {
                        fallback = index
                        break
                    }
                    let value: (score: Double, reason: TranscriptChapterReason)
                    if let cached = cache[index] {
                        value = cached
                    } else {
                        value = boundary(index)
                        cache[index] = value
                    }
                    if end - start <= maximum && value.reason != .transition && value.reason != .pause {
                        index += 1
                        continue
                    }
                    let proximity = 1 - min(1, abs(elapsed - target) / target)
                    let combined = value.score + 0.25 * proximity
                    if combined > bestValue {
                        best = index
                        bestValue = combined
                        bestReason = value.reason
                    }
                }
                index += 1
            }

            if let best {
                boundaries.append((best, bestReason))
                current = best
            } else if let fallback {
                let value = boundary(fallback)
                boundaries.append((fallback, value.reason))
                current = fallback
            } else {
                break
            }
        }

        var sections: [[TranscriptCue]] = []
        for (position, boundary) in boundaries.enumerated() {
            let upper = position + 1 < boundaries.count ? boundaries[position + 1].index : adjusted.count
            sections.append(Array(adjusted[boundary.index..<upper]))
        }
        var documentFrequency: [String: Int] = [:]
        for section in sections {
            for word in frequency(section).keys {
                documentFrequency[word, default: 0] += 1
            }
        }

        var chapters: [GeneratedTranscriptChapter] = []
        var usedTitles: [String: Int] = [:]
        for (position, boundary) in boundaries.enumerated() {
            let section = sections[position]
            var name = title(
                for: section,
                fallback: "Chapter \(position + 1)",
                documentFrequency: documentFrequency,
                sectionCount: sections.count
            )
            let key = name.lowercased()
            usedTitles[key, default: 0] += 1
            if let count = usedTitles[key], count > 1 {
                name += " (\(count))"
            }
            chapters.append(GeneratedTranscriptChapter(
                title: name,
                startTime: position == 0 ? 0 : adjusted[boundary.index].startTime,
                reason: boundary.reason,
                excerpt: excerpt(section.prefix(4).map { $0.text })
            ))
        }
        return TranscriptChapterDraft(
            trackID: trackID,
            duration: safeDuration,
            cues: adjusted,
            chapters: chapters,
            detail: detail
        )
    }
}
