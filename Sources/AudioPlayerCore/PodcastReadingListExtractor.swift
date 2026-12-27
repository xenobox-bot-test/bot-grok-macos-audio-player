import Foundation

public struct ReadingSuggestion: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var item: ReadingItem

    public init(id: UUID = UUID(), item: ReadingItem) {
        self.id = id
        self.item = item
    }
}

public enum PodcastReadingExtractor {
    private static let name = #"[\p{Lu}][\p{L}\p{M}'’.-]*(?:[ \t]+(?:[\p{Lu}][\p{L}\p{M}'’.-]*|de|van|von)){0,4}"#
    private static let quoted = #"(?:"([^"\n]{1,300})"|“([^”\n]{1,300})”|『([^』\n]{1,300})』|《([^》\n]{1,300})》|「([^」\n]{1,300})」)"#

    private struct Found {
        let range: NSRange
        let title: String
        let author: String
        let kind: ReadingKind
    }

    private static func matches(_ pattern: String, in text: String, options: NSRegularExpression.Options = []) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        return regex.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }

    private static func group(_ index: Int, _ match: NSTextCheckingResult, _ text: String) -> String {
        guard index < match.numberOfRanges else { return "" }
        let range = match.range(at: index)
        guard range.location != NSNotFound else { return "" }
        return ReadingText.clean((text as NSString).substring(with: range))
    }

    private static func kind(for word: String) -> ReadingKind {
        let value = word.lowercased()
        if value.contains("paper") || value.contains("study") || value.contains("논문") || value.contains("論文") {
            return .paper
        }
        if value.contains("article") || value.contains("essay") || value.contains("기사") || value.contains("글") || value.contains("記事") {
            return .article
        }
        return .book
    }

    private static func trimAuthor(_ value: String) -> String {
        var result = ReadingText.clean(value)
        while let last = result.last, ".,;:!?".contains(last) {
            result.removeLast()
        }
        let stopWords: Set<String> = ["I", "We", "And", "But", "It", "The", "This", "That", "Which"]
        var words = result.split(separator: " ").map(String.init)
        if let index = words.firstIndex(where: { stopWords.contains($0) }), index > 0 {
            words = Array(words[..<index])
        }
        result = words.joined(separator: " ")
        return result
    }

    private static func authorAfter(_ range: NSRange, in text: String) -> String {
        let ns = text as NSString
        let end = NSMaxRange(range)
        guard end <= ns.length else { return "" }
        let suffix = ns.substring(from: end)
        let pattern = #"^\s*[, ]?\s*(?:(?i:by|written by|authored by))\s+("# + name + ")"
        guard let match = matches(pattern, in: suffix).first else { return "" }
        return trimAuthor(group(1, match, suffix))
    }

    private static func negative(_ text: String) -> Bool {
        let lower = text.lowercased().replacingOccurrences(of: "’", with: "'")
        return ["don't recommend", "do not recommend", "wouldn't recommend", "would not recommend",
                "can't recommend", "cannot recommend", "don't read", "do not read", "추천하지 않", "추천 안"]
            .contains { lower.contains($0) }
    }

    private static func category(for text: String) -> ReadingCategory {
        let lower = text.lowercased()
        let rules: [(ReadingCategory, [String])] = [
            (.science, ["science", "scientific", "physics", "biology", "neuroscience", "astronomy", "과학"]),
            (.technology, ["technology", "software", "programming", "computer", "artificial intelligence", "기술"]),
            (.history, ["history", "historical", "historian", "역사"]),
            (.business, ["business", "startup", "economics", "management", "investing", "경제"]),
            (.fiction, ["novel", "fiction", "소설"]),
            (.personalGrowth, ["habit", "habits", "productivity", "self-help", "mindfulness", "습관"]),
            (.society, ["society", "politics", "sociology", "culture", "사회"])
        ]
        for (category, words) in rules {
            for word in words {
                let escaped = NSRegularExpression.escapedPattern(for: word)
                let pattern = word.unicodeScalars.allSatisfy({ $0.isASCII })
                    ? "(?<![\\p{L}\\p{N}])" + escaped + "(?![\\p{L}\\p{N}])"
                    : escaped
                if !matches(pattern, in: lower).isEmpty { return category }
            }
        }
        return .other
    }

    public static func speaker(in text: String) -> (name: String, body: String) {
        let pattern = #"^\s*([\p{L}][\p{L}\p{M} .'-]{0,39}):\s+(.+)$"#
        if let match = matches(pattern, in: text).first {
            let speaker = group(1, match, text)
            let reserved: Set<String> = ["book", "paper", "article", "note", "recommendation", "reading"]
            if !reserved.contains(speaker.lowercased()) {
                return (speaker, group(2, match, text))
            }
        }
        return ("", text)
    }

    private static func found(in text: String, state: ReadingListState) -> [Found] {
        var result: [Found] = []

        func add(_ range: NSRange, title: String, author: String, kind: ReadingKind) {
            let cleaned = ReadingText.clean(title).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?"))
            guard !ReadingText.key(cleaned).isEmpty, cleaned.count <= 300 else { return }
            if result.contains(where: { NSIntersectionRange($0.range, range).length > 0 }) { return }
            result.append(Found(range: range, title: cleaned, author: trimAuthor(author), kind: kind))
        }

        let kindWords = #"(?i:books?|novel|memoir|biography|paper|study|article|essay)"#
        let named = kindWords
        let prefix = #"\b("# + named + #")\s+(?:(?i:called|titled|named|entitled)\s+)?"#

        for match in matches(prefix + quoted, in: text) {
            var title = ""
            for index in 2..<match.numberOfRanges {
                let value = group(index, match, text)
                if !value.isEmpty {
                    title = value
                    break
                }
            }
            add(match.range, title: title, author: authorAfter(match.range, in: text), kind: kind(for: group(1, match, text)))
        }

        let authorWritten = "(" + name + #")(?:['’]s)?\s+(?:(?i:wrote|written|published|authored)|(?i:book|novel|paper|article))\s+(?:(?i:called|titled)\s+)?"# + quoted
        for match in matches(authorWritten, in: text) {
            var title = ""
            for index in 2..<match.numberOfRanges {
                let value = group(index, match, text)
                if !value.isEmpty {
                    title = value
                    break
                }
            }
            let whole = group(0, match, text)
            let beforeTitle = whole.components(separatedBy: title).first ?? whole
            add(match.range, title: title, author: group(1, match, text), kind: kind(for: beforeTitle))
        }

        let unquoted = #"\b("# + named + #")\s+(?:(?i:called|titled|named|entitled)\s+)?([^.!?;:\n"“”]{1,160}?)\s+(?i:by|written by)\s+("# + name + ")"
        for match in matches(unquoted, in: text) {
            add(match.range, title: group(2, match, text), author: group(3, match, text), kind: kind(for: group(1, match, text)))
        }

        let recommended = #"\b(?i:recommend(?:ed|s)?(?: reading)?|you should read|worth reading|read)\s+("# + quoted + ")"
        for match in matches(recommended, in: text) {
            var title = ""
            for index in 2..<match.numberOfRanges {
                let value = group(index, match, text)
                if !value.isEmpty {
                    title = value
                    break
                }
            }
            add(match.range, title: title, author: authorAfter(match.range, in: text), kind: .book)
        }

        let readBy = #"\b(?i:recommend(?:ed|s)?(?: reading)?|you should read|read)\s+([\p{Lu}0-9][^.!?;:\n"“”]{0,159}?)\s+(?i:by)\s+("# + name + ")"
        for match in matches(readBy, in: text) {
            add(match.range, title: group(1, match, text), author: group(2, match, text), kind: .book)
        }

        for match in matches(#"『([^』\n]{1,300})』|《([^》\n]{1,300})》"#, in: text) {
            let title = group(1, match, text).isEmpty ? group(2, match, text) : group(1, match, text)
            let ns = text as NSString
            let before = ns.substring(to: match.range.location)
            let after = ns.substring(from: NSMaxRange(match.range))
            var author = ""
            if let authorMatch = matches(#"([\p{L}]+(?:[ ][\p{L}]+){0,2})의\s*$"#, in: before).first {
                author = group(1, authorMatch, before)
                let words = author.split(separator: " ").map(String.init)
                if words.count > 2 { author = words.suffix(2).joined(separator: " ") }
                if let first = author.split(separator: " ").first,
                   ["저는", "내가", "저는요", "오늘", "오늘은", "추천하는", "그리고"].contains(String(first)) {
                    author = author.split(separator: " ").dropFirst().joined(separator: " ")
                }
            }
            let nearby = String(after.prefix(12))
            add(match.range, title: title, author: author, kind: kind(for: nearby))
        }

        let generic = #"\b("# + named + #")\s+(?i:called|titled|named|entitled)\s+([^.!?;:\n"“”,]{1,160})"#
        for match in matches(generic, in: text) {
            add(match.range, title: group(2, match, text), author: "", kind: kind(for: group(1, match, text)))
        }

        for item in state.items {
            for title in item.names where ReadingText.key(title).count >= 3 {
                let escaped = NSRegularExpression.escapedPattern(for: title)
                let pattern = "(?<![\\p{L}\\p{N}_])" + escaped + "(?![\\p{L}\\p{N}_])"
                for match in matches(pattern, in: text, options: [.caseInsensitive]) {
                    let author = authorAfter(match.range, in: text)
                    add(match.range, title: item.title, author: author.isEmpty ? item.author : author, kind: item.kind)
                }
            }
        }
        return result.sorted { $0.range.location < $1.range.location }
    }

    public static func suggestions(cues: [TranscriptCue], track: AudioTrack, state: ReadingListState) -> [ReadingSuggestion] {
        var result: [ReadingSuggestion] = []
        let ordered = cues.sorted { $0.startTime < $1.startTime }
        var previousSpeaker = ""
        for cue in ordered {
            guard let source = try? PodcastGlossarySource(track: track, timestamp: cue.startTime) else { continue }
            let text = ReadingText.clean(cue.text)
            guard !text.isEmpty else { continue }
            let parsed = speaker(in: text)
            if !parsed.name.isEmpty { previousSpeaker = parsed.name }
            let sentences = parsed.body.replacingOccurrences(
                of: #"(?<=[.!?])\s+"#,
                with: "\n",
                options: .regularExpression
            ).components(separatedBy: "\n")
            for sentence in sentences {
                guard !negative(sentence) else { continue }
                for entry in found(in: sentence, state: state) {
                    var recommender = previousSpeaker
                    if let match = matches("(" + name + #")\s+(?i:recommended|recommends)\b"#, in: sentence).first {
                        let candidate = trimAuthor(group(1, match, sentence))
                        if candidate != "I" && candidate != "We" && !candidate.isEmpty {
                            recommender = candidate
                        }
                    }
                    let mention = ReadingMention(source: source, recommender: recommender, quote: String(sentence.prefix(5_000)))
                    var item = ReadingItem(
                        title: entry.title,
                        author: entry.author,
                        kind: entry.kind,
                        category: category(for: sentence),
                        mentions: [mention]
                    )
                    if let index = state.matchingIndex(for: item) {
                        let existing = state.items[index]
                        if existing.mentions.contains(where: { $0.sameMoment(as: mention) }) { continue }
                        if item.category == .other { item.category = existing.category }
                    }
                    if result.contains(where: {
                        $0.item.matches(item) && ($0.item.mentions.first?.sameMoment(as: mention) ?? false)
                    }) { continue }
                    result.append(ReadingSuggestion(item: item))
                }
            }
        }
        return result
    }
}
