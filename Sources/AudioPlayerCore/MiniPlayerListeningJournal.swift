import Foundation

public enum MiniPlayerListeningJournalScope: String, CaseIterable, Equatable, Sendable, Identifiable {
    case currentEpisode
    case allEpisodes

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .currentEpisode: return "Current Episode"
        case .allEpisodes: return "All Episodes"
        }
    }
}

public struct MiniPlayerListeningJournalRow: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let text: String
    public let dayText: String
    public let episodeText: String?
    public let position: TimeInterval?
    public let positionText: String?
    public let isCurrentEpisode: Bool
    public let canJump: Bool
    public let jumpTitle: String

    public init(
        id: UUID,
        text: String,
        dayText: String,
        episodeText: String?,
        position: TimeInterval?,
        positionText: String?,
        isCurrentEpisode: Bool,
        canJump: Bool,
        jumpTitle: String
    ) {
        self.id = id
        self.text = text
        self.dayText = dayText
        self.episodeText = episodeText
        self.position = position
        self.positionText = positionText
        self.isCurrentEpisode = isCurrentEpisode
        self.canJump = canJump
        self.jumpTitle = jumpTitle
    }
}

public enum MiniPlayerListeningJournalText {
    public static let title = "Listening Journal"
    public static let draftPlaceholder = "Write about this moment"
    public static let searchPlaceholder = "Search journal entries"
    public static let saveTitle = "Save"
    public static let cancelTitle = "Cancel"
    public static let editTitle = "Edit"
    public static let deleteTitle = "Delete"
    public static let noTrack = "Play an episode to write a journal entry about this moment"
    public static let noCurrentEpisodeEntries = "No journal entries for this episode yet"
    public static let noEntries = "No journal entries yet"
    public static let noSearchMatches = "No journal entries match the search"
    public static let needsTrackToAdd = "Play an episode before writing a journal entry from the Mini Player"
    public static let missingEntry = "That journal entry no longer exists"
    public static let missingEpisode = "The episode for that journal entry is no longer in the library"
    public static let noMoment = "That journal entry has no saved moment to jump to"
    public static let jumpFailed = "Could not jump to that journal entry"
    public static let editUnchanged = "No changes to that journal entry"

    public static func addTitle(timeText: String) -> String {
        "Add at \(timeText)"
    }

    public static func badgeText(currentEpisodeCount: Int) -> String {
        currentEpisodeCount == 0 ? "Journal" : "Journal (\(currentEpisodeCount))"
    }

    public static func buttonHelp(currentEpisodeCount: Int, hasTrack: Bool) -> String {
        guard hasTrack else { return title }
        guard currentEpisodeCount > 0 else { return "\(title), none for this episode" }
        return currentEpisodeCount == 1 ? "\(title), 1 for this episode" : "\(title), \(currentEpisodeCount) for this episode"
    }

    public static func countText(_ count: Int) -> String {
        count == 1 ? "1 entry" : "\(count) entries"
    }

    public static func addedStatus(episode: String, timeText: String) -> String {
        "Saved a journal entry for \(episode) at \(timeText)"
    }

    public static func jumpedStatus(episode: String, timeText: String, switchedEpisode: Bool) -> String {
        switchedEpisode ? "Opened \(episode) at \(timeText)" : "Jumped to \(timeText) in \(episode)"
    }

    public static func openedStatus(episode: String) -> String {
        "Opened \(episode)"
    }

    public static let updatedStatus = "Updated the journal entry"
    public static let deletedStatus = "Deleted the journal entry"

    public static func jumpTitle(positionText: String?, isCurrentEpisode: Bool) -> String {
        if let positionText {
            return isCurrentEpisode ? "Jump to \(positionText)" : "Open at \(positionText)"
        }
        return isCurrentEpisode ? "No Moment" : "Open Episode"
    }
    public static let copyVisibleTitle = "Copy Visible Notes"
    public static let undoDeleteTitle = "Undo Delete"
    public static let nothingVisibleToCopy = "No visible journal entries to copy"
    public static let copyFailed = "Could not copy the visible journal entries"
    public static let nothingToUndo = "There is no deleted journal entry to restore"
    public static let restoredStatus = "Restored the deleted journal entry"

    public static func copiedStatus(count: Int) -> String {
        count == 1 ? "Copied 1 visible journal entry as Markdown" : "Copied \(count) visible journal entries as Markdown"
    }

    public static func deletedStatusWithUndo(text: String) -> String {
        "Deleted the journal entry \u{201C}\(shortened(text))\u{201D}"
    }

    public static let exportTitle = "Export\u{2026}"
    public static let nothingVisibleToExport = "No visible journal entries to export"

    public static func exportedStatus(count: Int, format: MiniPlayerListeningJournalExportFormat, fileName: String) -> String {
        let noun = count == 1 ? "1 visible journal entry" : "\(count) visible journal entries"
        return "Exported \(noun) as \(format.displayName) to \(fileName)"
    }

    public static func exportFailedStatus(fileName: String) -> String {
        "Could not export the visible journal entries to \(fileName)"
    }

    public static func shortened(_ text: String, limit: Int = 40) -> String {
        let single = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        guard single.count > limit else { return single }
        return String(single.prefix(limit - 1)) + "\u{2026}"
    }
}

public enum MiniPlayerListeningJournalList {
    public static func filtered(
        _ entries: [ListeningJournalEntry],
        scope: MiniPlayerListeningJournalScope,
        currentTrackID: UUID?,
        search: String,
        title: (UUID) -> String?
    ) -> [ListeningJournalEntry] {
        var scoped = ListeningJournalLog.normalized(entries)
        if scope == .currentEpisode {
            guard let currentTrackID else { return [] }
            scoped = scoped.filter { $0.trackID == currentTrackID }
        }
        let query = ListeningJournalLog.cleanedText(search)
        guard !query.isEmpty else { return scoped }
        return scoped.filter { entry in
            if entry.text.localizedCaseInsensitiveContains(query) { return true }
            if entry.dayKey.contains(query) { return true }
            if let trackID = entry.trackID, let name = title(trackID), name.localizedCaseInsensitiveContains(query) { return true }
            if let position = entry.position, MiniPlayerTimeText.clock(position).contains(query) { return true }
            return false
        }
    }

    public static func currentEpisodeCount(_ entries: [ListeningJournalEntry], currentTrackID: UUID?) -> Int {
        guard let currentTrackID else { return 0 }
        return ListeningJournalLog.normalized(entries).filter { $0.trackID == currentTrackID }.count
    }

    public static func row(
        for entry: ListeningJournalEntry,
        currentTrackID: UUID?,
        todayKey: String,
        title: (UUID) -> String?
    ) -> MiniPlayerListeningJournalRow {
        let episodeTitle = entry.trackID.flatMap(title)
        let isCurrent = entry.trackID != nil && entry.trackID == currentTrackID
        let positionText = entry.position.map { MiniPlayerTimeText.clock($0) }
        let canJump = episodeTitle != nil && (entry.position != nil || !isCurrent)
        return MiniPlayerListeningJournalRow(
            id: entry.id,
            text: entry.text,
            dayText: entry.dayKey == todayKey ? "Today" : entry.dayKey,
            episodeText: entry.trackID == nil ? nil : (episodeTitle ?? "Missing episode"),
            position: entry.position,
            positionText: positionText,
            isCurrentEpisode: isCurrent,
            canJump: canJump,
            jumpTitle: jumpTitle(positionText: positionText, isCurrentEpisode: isCurrent)
        )
    }

    private static func jumpTitle(positionText: String?, isCurrentEpisode: Bool) -> String {
        MiniPlayerListeningJournalText.jumpTitle(positionText: positionText, isCurrentEpisode: isCurrentEpisode)
    }

    public static func emptyText(
        totalCount: Int,
        scope: MiniPlayerListeningJournalScope,
        hasTrack: Bool,
        search: String
    ) -> String {
        if scope == .currentEpisode, !hasTrack { return MiniPlayerListeningJournalText.noTrack }
        if !ListeningJournalLog.cleanedText(search).isEmpty { return MiniPlayerListeningJournalText.noSearchMatches }
        if totalCount == 0 { return MiniPlayerListeningJournalText.noEntries }
        if scope == .currentEpisode { return MiniPlayerListeningJournalText.noCurrentEpisodeEntries }
        return MiniPlayerListeningJournalText.noEntries
    }
}

public struct MiniPlayerListeningJournalDeletion: Equatable, Sendable {
    public let entry: ListeningJournalEntry
    public let journalAfterDelete: [ListeningJournalEntry]

    public init(entry: ListeningJournalEntry, journalAfterDelete: [ListeningJournalEntry]) {
        self.entry = entry
        self.journalAfterDelete = journalAfterDelete
    }

    public func canRestore(into journal: [ListeningJournalEntry]) -> Bool {
        journal == journalAfterDelete && !journal.contains { $0.id == entry.id }
    }
}

public enum MiniPlayerListeningJournalMarkdown {
    public static let heading = "# Listening Journal"
    public static let noEpisodeHeading = "No Episode"
    public static let missingEpisodeHeading = "Missing Episode"

    public static func episodeHeading(for entry: ListeningJournalEntry, title: (UUID) -> String?) -> String {
        guard let trackID = entry.trackID else { return noEpisodeHeading }
        return title(trackID) ?? missingEpisodeHeading
    }

    public static func line(for entry: ListeningJournalEntry) -> String {
        var label = entry.dayKey
        if let position = entry.position {
            label += " at \(MiniPlayerTimeText.clock(position))"
        }
        let body = entry.text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .joined(separator: " ")
        return "- \(label): \(body)"
    }

    public static func text(_ entries: [ListeningJournalEntry], title: (UUID) -> String?) -> String {
        let sorted = ListeningJournalLog.normalized(entries)
        guard !sorted.isEmpty else { return "" }
        var headings: [String] = []
        var grouped: [String: [ListeningJournalEntry]] = [:]
        for entry in sorted {
            let heading = episodeHeading(for: entry, title: title)
            if grouped[heading] == nil {
                headings.append(heading)
                grouped[heading] = []
            }
            grouped[heading]?.append(entry)
        }
        var blocks = [heading]
        for heading in headings {
            let lines = (grouped[heading] ?? []).map { line(for: $0) }
            blocks.append((["## \(heading)"] + lines).joined(separator: "\n"))
        }
        return blocks.joined(separator: "\n\n")
    }
}

public enum MiniPlayerListeningJournalExportFormat: String, CaseIterable, Equatable, Sendable, Identifiable {
    case markdown
    case plainText

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .markdown: return "Markdown\u{2026}"
        case .plainText: return "Plain Text\u{2026}"
        }
    }

    public var displayName: String {
        switch self {
        case .markdown: return "Markdown"
        case .plainText: return "plain text"
        }
    }

    public var fileExtension: String {
        switch self {
        case .markdown: return "md"
        case .plainText: return "txt"
        }
    }
}

public enum MiniPlayerListeningJournalExport {
    public static let fileNamePrefix = "listening-journal"
    public static let allEpisodesSlug = "all-episodes"
    public static let currentEpisodeSlug = "current-episode"
    public static let maximumSlugLength = 40

    public static func slug(_ name: String) -> String {
        var result = ""
        var pendingSeparator = false
        for character in name.lowercased() {
            if character.isLetter || character.isNumber {
                if pendingSeparator, !result.isEmpty {
                    result.append("-")
                }
                pendingSeparator = false
                result.append(character)
            } else {
                pendingSeparator = true
            }
        }
        guard result.count > maximumSlugLength else { return result }
        var trimmed = String(result.prefix(maximumSlugLength))
        while trimmed.hasSuffix("-") {
            trimmed.removeLast()
        }
        return trimmed
    }

    public static func suggestedFileName(
        scope: MiniPlayerListeningJournalScope,
        episodeTitle: String?,
        dayKey: String,
        format: MiniPlayerListeningJournalExportFormat
    ) -> String {
        let scopeSlug: String
        switch scope {
        case .allEpisodes:
            scopeSlug = allEpisodesSlug
        case .currentEpisode:
            let episodeSlug = episodeTitle.map(slug) ?? ""
            scopeSlug = episodeSlug.isEmpty ? currentEpisodeSlug : episodeSlug
        }
        let day = slug(dayKey)
        let parts = [fileNamePrefix, scopeSlug, day].filter { !$0.isEmpty }
        return parts.joined(separator: "-") + "." + format.fileExtension
    }

    public static func plainText(_ entries: [ListeningJournalEntry], title: (UUID) -> String?) -> String {
        let sorted = ListeningJournalLog.normalized(entries)
        guard !sorted.isEmpty else { return "" }
        var headings: [String] = []
        var grouped: [String: [ListeningJournalEntry]] = [:]
        for entry in sorted {
            let heading = MiniPlayerListeningJournalMarkdown.episodeHeading(for: entry, title: title)
            if grouped[heading] == nil {
                headings.append(heading)
                grouped[heading] = []
            }
            grouped[heading]?.append(entry)
        }
        var blocks = [MiniPlayerListeningJournalText.title]
        for heading in headings {
            let lines = (grouped[heading] ?? []).map { entry -> String in
                let markdownLine = MiniPlayerListeningJournalMarkdown.line(for: entry)
                return String(markdownLine.dropFirst(2))
            }
            blocks.append(([heading] + lines).joined(separator: "\n"))
        }
        return blocks.joined(separator: "\n\n")
    }

    public static func text(
        _ entries: [ListeningJournalEntry],
        format: MiniPlayerListeningJournalExportFormat,
        title: (UUID) -> String?
    ) -> String {
        switch format {
        case .markdown: return MiniPlayerListeningJournalMarkdown.text(entries, title: title)
        case .plainText: return plainText(entries, title: title)
        }
    }

    public static func fileContents(_ text: String) -> String {
        text.hasSuffix("\n") ? text : text + "\n"
    }

    public static func write(_ text: String, to url: URL) throws {
        try fileContents(text).write(to: url, atomically: true, encoding: .utf8)
    }
}
