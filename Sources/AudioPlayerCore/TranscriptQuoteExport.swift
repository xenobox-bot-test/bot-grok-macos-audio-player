import Foundation

public enum TranscriptQuoteStyle: String, CaseIterable, Equatable, Sendable {
    case plain
    case markdown
}

public enum TranscriptQuoteExport {
    public static func clock(_ time: TimeInterval) -> String {
        let safe = time.isFinite ? max(0, time) : 0
        let total = Int(safe.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    public static func flattenedText(_ text: String) -> String {
        text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    public static func line(for cue: TranscriptCue, style: TranscriptQuoteStyle) -> String {
        let stamp = "[\(clock(cue.startTime))]"
        let text = flattenedText(cue.text)
        switch style {
        case .plain:
            return text.isEmpty ? stamp : "\(stamp) \(text)"
        case .markdown:
            return text.isEmpty ? "> \(stamp)" : "> \(stamp) \(text)"
        }
    }

    public static func export(cues: [TranscriptCue], trackTitle: String?, style: TranscriptQuoteStyle) -> String {
        let lines = cues.map { line(for: $0, style: style) }
        guard !lines.isEmpty else { return "" }
        let title = trackTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !title.isEmpty else { return lines.joined(separator: "\n") }
        switch style {
        case .plain:
            return ([title, ""] + lines).joined(separator: "\n")
        case .markdown:
            return (["**\(title)**", ""] + lines).joined(separator: "\n")
        }
    }

    public static func quote(cue: TranscriptCue, trackTitle: String?, style: TranscriptQuoteStyle) -> String {
        let body = line(for: cue, style: style)
        let title = trackTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !title.isEmpty else { return body }
        switch style {
        case .plain:
            return "\(body) — \(title)"
        case .markdown:
            return "\(body)\n> — \(title)"
        }
    }

    public static func copiedLinesStatus(count: Int, matchingOnly: Bool, style: TranscriptQuoteStyle) -> String {
        let noun = count == 1 ? "line" : "lines"
        let scope = matchingOnly ? "matching " : ""
        let format = style == .markdown ? " as Markdown" : ""
        return "Copied \(count) \(scope)\(noun)\(format)"
    }
}
