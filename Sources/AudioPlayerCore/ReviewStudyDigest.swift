import Foundation

public enum ReviewDigestFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case markdown = "Markdown"
    case plainText = "Plain Text"
    case html = "HTML"

    public var id: String { rawValue }

    public var fileExtension: String {
        switch self {
        case .markdown: return "md"
        case .plainText: return "txt"
        case .html: return "html"
        }
    }
}

public enum ReviewDigestGrouping: String, Codable, CaseIterable, Identifiable, Sendable {
    case episode = "By Episode"
    case playlist = "By Playlist"
    case tag = "By Tag"
    case flat = "Single List"

    public var id: String { rawValue }
}

public struct ReviewDigestProfile: Codable, Equatable, Identifiable, Sendable {
    public static let maximumProfiles = 30
    public static let maximumNameLength = 80

    public let id: UUID
    public var name: String
    public var format: ReviewDigestFormat
    public var grouping: ReviewDigestGrouping
    public var includeNotes: Bool
    public var includeMemoryCues: Bool
    public var includeTags: Bool
    public var includeTimestamps: Bool
    public var includeImpact: Bool
    public var includeSummaryHeader: Bool
    public var includeTableOfContents: Bool
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        format: ReviewDigestFormat = .markdown,
        grouping: ReviewDigestGrouping = .episode,
        includeNotes: Bool = true,
        includeMemoryCues: Bool = true,
        includeTags: Bool = true,
        includeTimestamps: Bool = true,
        includeImpact: Bool = true,
        includeSummaryHeader: Bool = true,
        includeTableOfContents: Bool = true,
        createdAt: Date = Date(),
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.format = format
        self.grouping = grouping
        self.includeNotes = includeNotes
        self.includeMemoryCues = includeMemoryCues
        self.includeTags = includeTags
        self.includeTimestamps = includeTimestamps
        self.includeImpact = includeImpact
        self.includeSummaryHeader = includeSummaryHeader
        self.includeTableOfContents = includeTableOfContents
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }

    public func validate() throws {
        let cleanedName = PodcastGlossaryText.clean(name)
        guard !cleanedName.isEmpty, cleanedName.count <= Self.maximumNameLength else {
            throw ReviewReplayError.invalid("Enter a digest profile name of 1 to 80 characters")
        }
        guard createdAt.timeIntervalSince1970.isFinite, updatedAt.timeIntervalSince1970.isFinite else {
            throw ReviewReplayError.invalid("The digest profile timestamps are invalid")
        }
    }
}

public struct ReviewDigestSection: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let clipCount: Int
    public let totalDuration: TimeInterval
}

public struct ReviewDigestDocument: Equatable, Sendable {
    public let title: String
    public let format: ReviewDigestFormat
    public let grouping: ReviewDigestGrouping
    public let generatedAt: Date
    public let sections: [ReviewDigestSection]
    public let clipCount: Int
    public let totalDuration: TimeInterval
    public let content: String
    public let suggestedFilename: String
}

private enum ReviewDigestFormatter {
    static func timestamp(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let minutes = total / 60
        let secs = total % 60
        if minutes == 0 {
            return "\(secs)s"
        }
        if secs == 0 {
            return "\(minutes)m"
        }
        return "\(minutes)m \(secs)s"
    }

    static func escapeHTML(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": result.append("&amp;")
            case "<": result.append("&lt;")
            case ">": result.append("&gt;")
            case "\"": result.append("&quot;")
            case "'": result.append("&#39;")
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    static func slug(_ text: String) -> String {
        let lower = text.lowercased(with: Locale(identifier: "en_US_POSIX"))
        var output = ""
        var previousDash = false
        for scalar in lower.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                output.unicodeScalars.append(scalar)
                previousDash = false
            } else if !previousDash && !output.isEmpty {
                output.append("-")
                previousDash = true
            }
        }
        while output.hasSuffix("-") { output.removeLast() }
        return output.isEmpty ? "study-digest" : String(output.prefix(60))
    }
}

public extension ReviewReplayState {
    var savedDigestProfiles: [ReviewDigestProfile] {
        digestProfiles ?? []
    }

    func validateDigestProfiles() throws {
        guard let profiles = digestProfiles else { return }
        guard profiles.count <= ReviewDigestProfile.maximumProfiles else {
            throw ReviewReplayError.invalid("You can save up to 30 digest profiles")
        }
        guard Set(profiles.map(\.id)).count == profiles.count else {
            throw ReviewReplayError.invalid("The saved digest profiles contain duplicate identifiers")
        }
        var seenNames = Set<String>()
        for profile in profiles {
            try profile.validate()
            let key = PodcastGlossaryText.clean(profile.name).lowercased(with: Locale(identifier: "en_US_POSIX"))
            guard seenNames.insert(key).inserted else {
                throw ReviewReplayError.invalid("A digest profile named \"\(PodcastGlossaryText.clean(profile.name))\" already exists")
            }
        }
    }

    mutating func saveDigestProfile(_ profile: ReviewDigestProfile) throws {
        var cleaned = profile
        cleaned.name = PodcastGlossaryText.clean(profile.name)
        try cleaned.validate()
        var next = self
        var list = next.savedDigestProfiles
        if let index = list.firstIndex(where: { $0.id == cleaned.id }) {
            list[index] = cleaned
        } else {
            list.append(cleaned)
        }
        next.digestProfiles = list.isEmpty ? nil : list
        try next.validate()
        self = next
    }

    mutating func deleteDigestProfile(_ id: UUID) throws {
        var list = savedDigestProfiles
        guard let index = list.firstIndex(where: { $0.id == id }) else {
            throw ReviewReplayError.invalid("The selected digest profile no longer exists")
        }
        list.remove(at: index)
        var next = self
        next.digestProfiles = list.isEmpty ? nil : list
        try next.validate()
        self = next
    }

    @discardableResult
    mutating func installBuiltInDigestProfiles(at date: Date) throws -> Int {
        let presets: [ReviewDigestProfile] = [
            ReviewDigestProfile(
                name: "Episode Markdown Notes",
                format: .markdown,
                grouping: .episode,
                includeNotes: true,
                includeMemoryCues: true,
                includeTags: true,
                includeTimestamps: true,
                includeImpact: true,
                includeSummaryHeader: true,
                includeTableOfContents: true,
                createdAt: date
            ),
            ReviewDigestProfile(
                name: "Tag Study Sheet (HTML)",
                format: .html,
                grouping: .tag,
                includeNotes: true,
                includeMemoryCues: true,
                includeTags: true,
                includeTimestamps: true,
                includeImpact: true,
                includeSummaryHeader: true,
                includeTableOfContents: true,
                createdAt: date
            ),
            ReviewDigestProfile(
                name: "Plain Text Handout",
                format: .plainText,
                grouping: .playlist,
                includeNotes: true,
                includeMemoryCues: false,
                includeTags: true,
                includeTimestamps: true,
                includeImpact: false,
                includeSummaryHeader: true,
                includeTableOfContents: false,
                createdAt: date
            )
        ]
        var next = self
        var existingNames = Set(
            next.savedDigestProfiles.map {
                PodcastGlossaryText.clean($0.name).lowercased(with: Locale(identifier: "en_US_POSIX"))
            }
        )
        var added = 0
        var list = next.savedDigestProfiles
        for preset in presets {
            let key = preset.name.lowercased(with: Locale(identifier: "en_US_POSIX"))
            guard !existingNames.contains(key) else { continue }
            guard list.count < ReviewDigestProfile.maximumProfiles else { break }
            list.append(preset)
            existingNames.insert(key)
            added += 1
        }
        next.digestProfiles = list.isEmpty ? nil : list
        try next.validate()
        self = next
        return added
    }

    func generateStudyDigest(
        title: String,
        entries: [ReviewNotesLibraryEntry],
        profile: ReviewDigestProfile,
        at date: Date
    ) throws -> ReviewDigestDocument {
        let cleanedTitle = PodcastGlossaryText.clean(title)
        guard !cleanedTitle.isEmpty, cleanedTitle.count <= 120 else {
            throw ReviewReplayError.invalid("Enter a digest title of 1 to 120 characters")
        }
        guard !entries.isEmpty else {
            throw ReviewReplayError.invalid("There are no review clips available to include in the digest")
        }
        try profile.validate()

        let grouped: [(String, [ReviewNotesLibraryEntry])]
        switch profile.grouping {
        case .flat:
            grouped = [("All Clips", entries)]
        case .episode, .playlist:
            var order: [UUID] = []
            var map: [UUID: [ReviewNotesLibraryEntry]] = [:]
            for entry in entries {
                let key = profile.grouping == .episode ? entry.clip.source.trackID : entry.location.playlistID
                if map[key] == nil { order.append(key) }
                map[key, default: []].append(entry)
            }
            let titles = order.map { key -> String in
                guard let first = map[key]?.first else { return "" }
                return profile.grouping == .episode ? first.clip.source.episodeTitle : first.playlistTitle
            }
            var usedTitles = Set<String>()
            let originalTitles = Set(titles)
            var result: [(String, [ReviewNotesLibraryEntry])] = []
            for (index, key) in order.enumerated() {
                let base = titles[index]
                var sectionTitle = base
                var number = 2
                while usedTitles.contains(sectionTitle) || (sectionTitle != base && originalTitles.contains(sectionTitle)) {
                    sectionTitle = base + " (" + String(number) + ")"
                    number += 1
                }
                usedTitles.insert(sectionTitle)
                result.append((sectionTitle, map[key] ?? []))
            }
            grouped = result
        case .tag:
            var map: [String: [ReviewNotesLibraryEntry]] = [:]
            for entry in entries {
                let tags = entry.clip.clipTags
                if tags.isEmpty {
                    map["Untagged", default: []].append(entry)
                } else {
                    for tag in tags {
                        map["#\(tag)", default: []].append(entry)
                    }
                }
            }
            let sortedKeys = map.keys.sorted { left, right in
                if left == "Untagged" { return false }
                if right == "Untagged" { return true }
                return left.localizedStandardCompare(right) == .orderedAscending
            }
            grouped = sortedKeys.map { ($0, map[$0] ?? []) }
        }

        let sections = grouped.enumerated().map { index, pair in
            ReviewDigestSection(
                id: "section-\(index + 1)",
                title: pair.0,
                clipCount: pair.1.count,
                totalDuration: pair.1.reduce(0) { $0 + $1.clip.duration }
            )
        }
        let totalDuration = entries.reduce(0) { $0 + $1.clip.duration }

        let content: String
        switch profile.format {
        case .markdown:
            content = renderMarkdownDigest(
                title: cleanedTitle,
                grouped: grouped,
                sections: sections,
                totalClips: entries.count,
                totalDuration: totalDuration,
                profile: profile
            )
        case .plainText:
            content = renderPlainTextDigest(
                title: cleanedTitle,
                grouped: grouped,
                sections: sections,
                totalClips: entries.count,
                totalDuration: totalDuration,
                profile: profile
            )
        case .html:
            content = renderHTMLDigest(
                title: cleanedTitle,
                grouped: grouped,
                sections: sections,
                totalClips: entries.count,
                totalDuration: totalDuration,
                profile: profile
            )
        }

        let filename = "\(ReviewDigestFormatter.slug(cleanedTitle)).\(profile.format.fileExtension)"
        return ReviewDigestDocument(
            title: cleanedTitle,
            format: profile.format,
            grouping: profile.grouping,
            generatedAt: date,
            sections: sections,
            clipCount: entries.count,
            totalDuration: totalDuration,
            content: content,
            suggestedFilename: filename
        )
    }

    private func renderMarkdownDigest(
        title: String,
        grouped: [(String, [ReviewNotesLibraryEntry])],
        sections: [ReviewDigestSection],
        totalClips: Int,
        totalDuration: TimeInterval,
        profile: ReviewDigestProfile
    ) -> String {
        var lines: [String] = ["# \(title)"]
        if profile.includeSummaryHeader {
            lines.append("")
            lines.append("- Clips: \(totalClips)")
            lines.append("- Sections: \(sections.count)")
            lines.append("- Total listening time: \(ReviewDigestFormatter.duration(totalDuration))")
        }
        if profile.includeTableOfContents && sections.count > 1 {
            lines.append("")
            lines.append("## Contents")
            lines.append("")
            for section in sections {
                lines.append("- \(section.title) (\(section.clipCount))")
            }
        }
        for (sectionTitle, items) in grouped {
            lines.append("")
            lines.append("## \(sectionTitle)")
            for entry in items {
                let clip = entry.clip
                lines.append("")
                lines.append("### \(clip.title)")
                var meta: [String] = []
                if profile.grouping != .episode {
                    meta.append("Episode: \(clip.source.episodeTitle)")
                }
                if profile.grouping != .playlist {
                    meta.append("Playlist: \(entry.playlistTitle)")
                }
                if profile.includeTimestamps {
                    meta.append("Time: \(ReviewDigestFormatter.timestamp(clip.start))-\(ReviewDigestFormatter.timestamp(clip.end))")
                }
                if profile.includeImpact, let impact = clip.impact {
                    meta.append("Impact: \(impact)/5")
                }
                if !meta.isEmpty {
                    lines.append("_" + meta.joined(separator: " | ") + "_")
                }
                if profile.includeTags && !clip.clipTags.isEmpty {
                    lines.append("Tags: " + clip.clipTags.map { "#\($0)" }.joined(separator: " "))
                }
                let trimmedNotes = clip.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                if profile.includeNotes && !trimmedNotes.isEmpty {
                    lines.append("")
                    lines.append(trimmedNotes)
                }
                let trimmedCue = entry.cue.trimmingCharacters(in: .whitespacesAndNewlines)
                if profile.includeMemoryCues && !trimmedCue.isEmpty {
                    lines.append("")
                    lines.append("> Memory Cue: \(trimmedCue)")
                }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private func renderPlainTextDigest(
        title: String,
        grouped: [(String, [ReviewNotesLibraryEntry])],
        sections: [ReviewDigestSection],
        totalClips: Int,
        totalDuration: TimeInterval,
        profile: ReviewDigestProfile
    ) -> String {
        var lines: [String] = [title, String(repeating: "=", count: min(60, max(12, title.count)))]
        if profile.includeSummaryHeader {
            lines.append("Clips: \(totalClips) | Sections: \(sections.count) | Duration: \(ReviewDigestFormatter.duration(totalDuration))")
        }
        if profile.includeTableOfContents && sections.count > 1 {
            lines.append("")
            lines.append("CONTENTS")
            for section in sections {
                lines.append("  * \(section.title) (\(section.clipCount))")
            }
        }
        for (sectionTitle, items) in grouped {
            lines.append("")
            lines.append(sectionTitle.uppercased())
            lines.append(String(repeating: "-", count: min(50, max(8, sectionTitle.count))))
            for entry in items {
                let clip = entry.clip
                var header = clip.title
                if profile.includeTimestamps {
                    header += " [\(ReviewDigestFormatter.timestamp(clip.start))-\(ReviewDigestFormatter.timestamp(clip.end))]"
                }
                if profile.includeImpact, let impact = clip.impact {
                    header += " (Impact \(impact)/5)"
                }
                lines.append(header)
                if profile.includeTags && !clip.clipTags.isEmpty {
                    lines.append("  Tags: " + clip.clipTags.map { "#\($0)" }.joined(separator: ", "))
                }
                let trimmedNotes = clip.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                if profile.includeNotes && !trimmedNotes.isEmpty {
                    lines.append("  Notes: \(trimmedNotes)")
                }
                let trimmedCue = entry.cue.trimmingCharacters(in: .whitespacesAndNewlines)
                if profile.includeMemoryCues && !trimmedCue.isEmpty {
                    lines.append("  Memory Cue: \(trimmedCue)")
                }
                lines.append("")
            }
        }
        return lines.joined(separator: "\n")
    }

    private func renderHTMLDigest(
        title: String,
        grouped: [(String, [ReviewNotesLibraryEntry])],
        sections: [ReviewDigestSection],
        totalClips: Int,
        totalDuration: TimeInterval,
        profile: ReviewDigestProfile
    ) -> String {
        let escapedTitle = ReviewDigestFormatter.escapeHTML(title)
        var lines: [String] = [
            "<!doctype html>",
            "<html lang=\"en\">",
            "<head>",
            "<meta charset=\"utf-8\">",
            "<title>\(escapedTitle)</title>",
            "<style>body{font-family:-apple-system,BlinkMacSystemFont,sans-serif;max-width:780px;margin:2rem auto;padding:0 1rem;line-height:1.55;color:#1d1d1f}h1{margin-bottom:.25rem}h2{border-bottom:1px solid #e5e5ea;padding-bottom:.25rem;margin-top:2rem}.meta{color:#6e6e73;font-size:.9rem}.tags{color:#0066cc;font-size:.9rem}blockquote{border-left:3px solid #007aff;margin:.75rem 0;padding:.25rem .75rem;background:#f5f5f7}</style>",
            "</head>",
            "<body>",
            "<h1>\(escapedTitle)</h1>"
        ]
        if profile.includeSummaryHeader {
            lines.append("<p class=\"meta\">\(totalClips) clips | \(sections.count) sections | \(ReviewDigestFormatter.duration(totalDuration))</p>")
        }
        if profile.includeTableOfContents && sections.count > 1 {
            lines.append("<nav><h2>Contents</h2><ul>")
            for section in sections {
                lines.append("<li><a href=\"#\(section.id)\">\(ReviewDigestFormatter.escapeHTML(section.title))</a> (\(section.clipCount))</li>")
            }
            lines.append("</ul></nav>")
        }
        for (index, pair) in grouped.enumerated() {
            let sectionID = "section-\(index + 1)"
            lines.append("<section id=\"\(sectionID)\">")
            lines.append("<h2>\(ReviewDigestFormatter.escapeHTML(pair.0))</h2>")
            for entry in pair.1 {
                let clip = entry.clip
                lines.append("<article>")
                lines.append("<h3>\(ReviewDigestFormatter.escapeHTML(clip.title))</h3>")
                var meta: [String] = []
                if profile.grouping != .episode {
                    meta.append("Episode: \(ReviewDigestFormatter.escapeHTML(clip.source.episodeTitle))")
                }
                if profile.grouping != .playlist {
                    meta.append("Playlist: \(ReviewDigestFormatter.escapeHTML(entry.playlistTitle))")
                }
                if profile.includeTimestamps {
                    meta.append("\(ReviewDigestFormatter.timestamp(clip.start))-\(ReviewDigestFormatter.timestamp(clip.end))")
                }
                if profile.includeImpact, let impact = clip.impact {
                    meta.append("Impact \(impact)/5")
                }
                if !meta.isEmpty {
                    lines.append("<p class=\"meta\">\(meta.joined(separator: " | "))</p>")
                }
                if profile.includeTags && !clip.clipTags.isEmpty {
                    let tagLine = clip.clipTags.map { "#\(ReviewDigestFormatter.escapeHTML($0))" }.joined(separator: " ")
                    lines.append("<p class=\"tags\">\(tagLine)</p>")
                }
                let trimmedNotes = clip.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                if profile.includeNotes && !trimmedNotes.isEmpty {
                    lines.append("<p>\(ReviewDigestFormatter.escapeHTML(trimmedNotes))</p>")
                }
                let trimmedCue = entry.cue.trimmingCharacters(in: .whitespacesAndNewlines)
                if profile.includeMemoryCues && !trimmedCue.isEmpty {
                    lines.append("<blockquote>Memory Cue: \(ReviewDigestFormatter.escapeHTML(trimmedCue))</blockquote>")
                }
                lines.append("</article>")
            }
            lines.append("</section>")
        }
        lines.append("</body>")
        lines.append("</html>")
        return lines.joined(separator: "\n") + "\n"
    }
}
