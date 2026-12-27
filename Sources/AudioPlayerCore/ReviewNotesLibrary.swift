import Foundation

public struct ReviewNotesLibraryEntry: Identifiable, Equatable, Sendable {
    public var id: ReviewAnnotationLocation { location }
    public let location: ReviewAnnotationLocation
    public let playlistTitle: String
    public let clip: ReviewReplayClip
    public let cue: String
    public let cueUpdatedAt: Date?
    public let schedule: ReviewRecallSchedule?

    public var key: ReviewRecallKey { ReviewRecallKey(clip) }

    public var recallItem: ReviewRecallItem {
        ReviewRecallItem(
            playlistID: location.playlistID,
            playlistTitle: playlistTitle,
            clip: clip,
            schedule: schedule,
            speed: clip.speed ?? 1
        )
    }

    var hasNotes: Bool {
        !clip.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public enum ReviewNotesContentFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All Clips"
    case annotated = "With Notes or Cues"
    case withNotes = "With Clip Notes"
    case withCue = "With Memory Cue"
    case missingNotes = "Without Clip Notes"
    case missingCue = "Without Memory Cue"

    public var id: String { rawValue }
}

public enum ReviewNotesStatusFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "Any Review Status"
    case due = "Due Now"
    case difficult = "Difficult Clips"
    case suspended = "Suspended"

    public var id: String { rawValue }
}

public enum ReviewNotesSort: String, CaseIterable, Identifiable, Sendable {
    case library = "Playlist Order"
    case title = "Clip Title"
    case episode = "Episode and Time"
    case recentCue = "Recently Edited Cues"

    public var id: String { rawValue }
}

public struct ReviewNotesQuery: Equatable, Sendable {
    public var text = ""
    public var playlistID: UUID?
    public var trackID: UUID?
    public var content: ReviewNotesContentFilter = .all
    public var status: ReviewNotesStatusFilter = .all
    public var sort: ReviewNotesSort = .library
    public var tags: [String] = []
    public var tagMatch: ReviewTagMatch = .all
    public var untaggedOnly = false
    public var removedTags: [String] = []

    public init() {}

    public var isFiltered: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            playlistID != nil || trackID != nil || content != .all || status != .all ||
            !tags.isEmpty || untaggedOnly || !removedTags.isEmpty
    }

    public var terms: [String] {
        var result: [String] = []
        var current = ""
        var quoted = false
        func finish() {
            let value = ReviewNotesText.fold(current.trimmingCharacters(in: .whitespacesAndNewlines))
            if !value.isEmpty { result.append(value) }
            current = ""
        }
        for character in text {
            if character == "\"" {
                finish()
                quoted.toggle()
            } else if character.isWhitespace && !quoted {
                finish()
            } else {
                current.append(character)
            }
        }
        finish()
        return result
    }
}

public enum ReviewNotesText {
    public static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    static func inline(_ text: String) -> String {
        text.components(separatedBy: .newlines).joined(separator: " ")
    }

    static func normalize(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }
}

public struct ReviewNotesEpisode: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let show: String
}

public enum ReviewNotesFormat: String, CaseIterable, Identifiable, Sendable {
    case json = "JSON"
    case markdown = "Markdown"

    public var id: String { rawValue }
    public var fileExtension: String { self == .json ? "json" : "md" }
}

public struct ReviewNotesTransferEntry: Codable, Equatable, Sendable {
    public var location: ReviewAnnotationLocation
    public var key: ReviewRecallKey
    public var title: String
    public var playlistTitle: String
    public var episodeTitle: String
    public var show: String
    public var notes: String
    public var cue: String
    public var tags: [String]?

    init(
        location: ReviewAnnotationLocation,
        key: ReviewRecallKey,
        title: String,
        playlistTitle: String,
        episodeTitle: String,
        show: String,
        notes: String,
        cue: String
    ) {
        self.location = location
        self.key = key
        self.title = title
        self.playlistTitle = playlistTitle
        self.episodeTitle = episodeTitle
        self.show = show
        self.notes = notes
        self.cue = cue
    }

    public init(_ entry: ReviewNotesLibraryEntry) {
        location = entry.location
        key = entry.key
        title = entry.clip.title
        playlistTitle = entry.playlistTitle
        episodeTitle = entry.clip.source.episodeTitle
        show = entry.clip.source.show
        notes = entry.clip.notes
        cue = entry.cue
        tags = entry.clip.tags == nil ? nil : entry.clip.clipTags
    }
}

public struct ReviewNotesArchive: Codable, Equatable, Sendable {
    public static let maximumBytes = 20 * 1_024 * 1_024
    public static let maximumEntries = 50_000
    public static let identifier = "review-notes-library"

    public var format = ReviewNotesArchive.identifier
    public var version = 1
    public var entries: [ReviewNotesTransferEntry]

    public init(entries: [ReviewNotesLibraryEntry]) {
        self.entries = entries.map(ReviewNotesTransferEntry.init)
    }

    public func validated() throws -> ReviewNotesArchive {
        guard format == Self.identifier else {
            throw ReviewReplayError.invalid("This file is not a review notes library export")
        }
        guard version == 1 else {
            throw ReviewReplayError.invalid("This review notes file uses an unsupported version")
        }
        guard entries.count <= Self.maximumEntries else {
            throw ReviewReplayError.invalid("The review notes file contains too many clips")
        }
        guard Set(entries.map(\.location)).count == entries.count else {
            throw ReviewReplayError.invalid("The review notes file contains the same clip copy more than once")
        }
        var result = self
        for index in result.entries.indices {
            let entry = result.entries[index]
            guard ReviewMemoryCueState.valid(entry.key),
                  !entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  entry.title.count <= 300, entry.playlistTitle.count <= 200,
                  entry.episodeTitle.count <= 1_000, entry.show.count <= 1_000 else {
                throw ReviewReplayError.invalid("Clip \(index + 1) in the review notes file is invalid")
            }
            result.entries[index].notes = try ReviewAnnotationText.notes(entry.notes)
            result.entries[index].cue = try ReviewAnnotationText.cue(entry.cue)
            if let tags = entry.tags {
                do {
                    result.entries[index].tags = try ReviewClipTags.normalized(tags)
                } catch {
                    throw ReviewReplayError.invalid("Clip \(index + 1) in the review notes file has invalid tags: \(error.localizedDescription)")
                }
            }
        }
        return result
    }

    public func data(format output: ReviewNotesFormat) throws -> Data {
        let value = try validated()
        let data: Data
        switch output {
        case .json:
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            data = try encoder.encode(value)
        case .markdown:
            data = try Data(value.markdown().utf8)
        }
        guard data.count <= Self.maximumBytes else {
            throw ReviewReplayError.invalid("Export fewer clips to keep the file under 20 MB")
        }
        return data
    }

    private struct MarkdownMetadata: Codable {
        let location: ReviewAnnotationLocation
        let key: ReviewRecallKey
        let title: String
        let playlistTitle: String
        let episodeTitle: String
        let show: String
        let tags: [String]?
    }

    private static let markdownHeader = "<!-- review-notes-library:1 -->"
    private static let entryPrefix = "<!-- review-note:"
    private static let entrySuffix = " -->"
    private static let entryEnd = "<!-- /review-note -->"

    private func markdown() throws -> String {
        var lines = ["# Review Notes Library", "", Self.markdownHeader, ""]
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        for entry in entries {
            let metadata = MarkdownMetadata(
                location: entry.location,
                key: entry.key,
                title: entry.title,
                playlistTitle: entry.playlistTitle,
                episodeTitle: entry.episodeTitle,
                show: entry.show,
                tags: entry.tags
            )
            let encoded = try encoder.encode(metadata).base64EncodedString()
            lines.append(Self.entryPrefix + encoded + Self.entrySuffix)
            lines.append("## " + ReviewNotesText.inline(entry.title))
            lines.append("")
            let episode = [entry.show, entry.episodeTitle].filter { !$0.isEmpty }.joined(separator: " - ")
            lines.append("**Episode:** " + ReviewNotesText.inline(episode))
            lines.append("")
            lines.append("**Playlist:** " + ReviewNotesText.inline(entry.playlistTitle))
            lines.append("")
            lines.append("**Time:** " + ReviewReplayTime.format(entry.key.start) + " - " + ReviewReplayTime.format(entry.key.end))
            lines.append("")
            if let tags = entry.tags {
                lines.append("**Tags:** " + (tags.isEmpty ? "None" : tags.joined(separator: ", ")))
                lines.append("")
            }
            lines.append("### Memory Cue")
            lines.append("")
            lines.append(contentsOf: Self.quoted(entry.cue))
            lines.append("")
            lines.append("### Clip Notes")
            lines.append("")
            lines.append(contentsOf: Self.quoted(entry.notes))
            lines.append("")
            lines.append(Self.entryEnd)
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    private static func quoted(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        return ReviewNotesText.normalize(text).components(separatedBy: "\n").map {
            $0.isEmpty ? ">" : "> " + $0
        }
    }

    public static func decode(_ data: Data, format input: ReviewNotesFormat) throws -> ReviewNotesArchive {
        guard data.count <= maximumBytes else {
            throw ReviewReplayError.invalid("Choose a review notes file smaller than 20 MB")
        }
        switch input {
        case .json:
            let archive: ReviewNotesArchive
            do {
                archive = try JSONDecoder().decode(ReviewNotesArchive.self, from: data)
            } catch {
                throw ReviewReplayError.invalid("Could not read this JSON file as a review notes library export")
            }
            return try archive.validated()
        case .markdown:
            guard var text = String(data: data, encoding: .utf8) else {
                throw ReviewReplayError.invalid("The Markdown file is not valid UTF-8 text")
            }
            if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
            return try decodeMarkdown(ReviewNotesText.normalize(text)).validated()
        }
    }

    private static func decodeMarkdown(_ text: String) throws -> ReviewNotesArchive {
        let lines = text.components(separatedBy: "\n")
        var entries: [ReviewNotesTransferEntry] = []
        var foundHeader = false
        var metadata: MarkdownMetadata?
        var section = 0
        var cue: [String] = []
        var notes: [String] = []

        func invalid(_ index: Int) -> ReviewReplayError {
            .invalid("The Markdown review notes file is invalid at line \(index + 1)")
        }

        for (index, line) in lines.enumerated() {
            if metadata == nil {
                if line == markdownHeader {
                    guard !foundHeader else { throw invalid(index) }
                    foundHeader = true
                } else if line.hasPrefix(entryPrefix) {
                    guard foundHeader, line.hasSuffix(entrySuffix),
                          line.count >= entryPrefix.count + entrySuffix.count else { throw invalid(index) }
                    let encoded = String(line.dropFirst(entryPrefix.count).dropLast(entrySuffix.count))
                    guard let data = Data(base64Encoded: encoded),
                          let decoded = try? JSONDecoder().decode(MarkdownMetadata.self, from: data) else {
                        throw invalid(index)
                    }
                    metadata = decoded
                    section = 0
                    cue = []
                    notes = []
                } else if line == entryEnd {
                    throw invalid(index)
                }
                continue
            }
            if line == entryEnd {
                guard let value = metadata, section == 2 else { throw invalid(index) }
                var entry = ReviewNotesTransferEntry(
                    location: value.location,
                    key: value.key,
                    title: value.title,
                    playlistTitle: value.playlistTitle,
                    episodeTitle: value.episodeTitle,
                    show: value.show,
                    notes: notes.joined(separator: "\n"),
                    cue: cue.joined(separator: "\n")
                )
                entry.notes = try ReviewAnnotationText.notes(entry.notes)
                entry.tags = value.tags
                entries.append(entry)
                guard entries.count <= maximumEntries else {
                    throw ReviewReplayError.invalid("The review notes file contains too many clips")
                }
                metadata = nil
            } else if line.hasPrefix(entryPrefix) {
                throw invalid(index)
            } else if section == 0 && line == "### Memory Cue" {
                section = 1
            } else if section == 1 && line == "### Clip Notes" {
                section = 2
            } else if section > 0 {
                let content: String
                if line == ">" {
                    content = ""
                } else if line.hasPrefix("> ") {
                    content = String(line.dropFirst(2))
                } else if line.isEmpty {
                    continue
                } else {
                    content = line
                }
                if section == 1 { cue.append(content) } else { notes.append(content) }
            }
        }
        guard foundHeader else {
            throw ReviewReplayError.invalid("Choose a Markdown file exported from the Review Notes Library")
        }
        guard metadata == nil else {
            throw ReviewReplayError.invalid("The Markdown review notes file ends before the last clip is complete")
        }
        var archive = ReviewNotesArchive(entries: [])
        archive.entries = entries
        return archive
    }
}

public enum ReviewNotesImportPolicy: String, CaseIterable, Identifiable, Sendable {
    case keepExisting = "Keep Existing and Fill Empty Fields"
    case append = "Combine Notes and Keep Existing Cues"
    case replace = "Replace with Imported Notes and Cues"

    public var id: String { rawValue }
}

public struct ReviewNotesImportChange: Identifiable, Equatable, Sendable {
    public var id: ReviewAnnotationLocation { location }
    public let location: ReviewAnnotationLocation
    public let key: ReviewRecallKey
    public let title: String
    public let playlistTitle: String
    public let beforeNotes: String
    public let afterNotes: String
    public let beforeCue: String
    public let afterCue: String
    public let matchedByEpisode: Bool
    public var beforeTags: [String] = []
    public var afterTags: [String] = []
}

public struct ReviewNotesImportPreview: Equatable, Sendable {
    public let archive: ReviewNotesArchive
    public let policy: ReviewNotesImportPolicy
    public let changes: [ReviewNotesImportChange]
    public let unmatched: [String]
    public let ambiguous: [String]
    public let unchanged: Int
    let baseline: [ReviewNotesTransferEntry]

    public static func unavailable(from previous: ReviewNotesImportPreview, policy: ReviewNotesImportPolicy) -> ReviewNotesImportPreview {
        ReviewNotesImportPreview(
            archive: previous.archive,
            policy: policy,
            changes: [],
            unmatched: previous.unmatched,
            ambiguous: previous.ambiguous,
            unchanged: 0,
            baseline: previous.baseline
        )
    }
}

public struct ReviewNotesImportResult: Equatable, Sendable {
    public let changedClips: Int

    public init(changedClips: Int) {
        self.changedClips = changedClips
    }
}

public extension ReviewReplayState {
    func notesLibraryEntries() -> [ReviewNotesLibraryEntry] {
        var cues: [ReviewRecallKey: ReviewMemoryCue] = [:]
        for cue in memoryCues?.cues ?? [] { cues[cue.key] = cue }
        var schedules: [ReviewRecallKey: ReviewRecallSchedule] = [:]
        for record in recallRecords ?? [] { schedules[record.key] = record.schedule }
        var result: [ReviewNotesLibraryEntry] = []
        for playlist in playlists {
            for clip in playlist.clips {
                let key = ReviewRecallKey(clip)
                result.append(ReviewNotesLibraryEntry(
                    location: ReviewAnnotationLocation(playlistID: playlist.id, clipID: clip.id),
                    playlistTitle: playlist.title,
                    clip: clip,
                    cue: cues[key]?.text ?? "",
                    cueUpdatedAt: cues[key]?.updatedAt,
                    schedule: schedules[key]
                ))
            }
        }
        return result
    }

    func notesLibraryEpisodes() -> [ReviewNotesEpisode] {
        var seen = Set<UUID>()
        var result: [ReviewNotesEpisode] = []
        for playlist in playlists {
            for clip in playlist.clips where seen.insert(clip.source.trackID).inserted {
                result.append(ReviewNotesEpisode(id: clip.source.trackID, title: clip.source.episodeTitle, show: clip.source.show))
            }
        }
        return result.sorted {
            let order = $0.title.localizedCaseInsensitiveCompare($1.title)
            if order != .orderedSame { return order == .orderedAscending }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    func searchNotesLibrary(_ query: ReviewNotesQuery, at date: Date) -> [ReviewNotesLibraryEntry] {
        let terms = query.terms
        let filtered = notesLibraryEntries().filter { entry in
            if let playlist = query.playlistID, entry.location.playlistID != playlist { return false }
            if let track = query.trackID, entry.clip.source.trackID != track { return false }
            if query.excludesAllClipsForRemovedTags { return false }
            let clipTags = entry.clip.clipTags
            if query.untaggedOnly && !clipTags.isEmpty { return false }
            if !query.tags.isEmpty {
                let requested = query.tags.map { (try? ReviewClipTags.normalize($0)) ?? $0 }
                switch query.tagMatch {
                case .all:
                    if !requested.allSatisfy({ clipTags.contains($0) }) { return false }
                case .any:
                    if !requested.contains(where: { clipTags.contains($0) }) { return false }
                }
            }
            switch query.content {
            case .all: break
            case .annotated: if !entry.hasNotes && entry.cue.isEmpty { return false }
            case .withNotes: if !entry.hasNotes { return false }
            case .withCue: if entry.cue.isEmpty { return false }
            case .missingNotes: if entry.hasNotes { return false }
            case .missingCue: if !entry.cue.isEmpty { return false }
            }
            switch query.status {
            case .all: break
            case .due: if !entry.recallItem.isDue(at: date) { return false }
            case .suspended: if entry.schedule?.suspended != true { return false }
            case .difficult:
                let forgotten = entry.schedule?.history.filter { $0.rating == .again }.count ?? 0
                if max(entry.schedule?.lapses ?? 0, forgotten) == 0 { return false }
            }
            guard !terms.isEmpty else { return true }
            let fields = ([
                entry.clip.title, entry.clip.notes, entry.cue, entry.playlistTitle,
                entry.clip.source.episodeTitle, entry.clip.source.show
            ] + clipTags).map(ReviewNotesText.fold)
            return terms.allSatisfy { term in fields.contains(where: { $0.contains(term) }) }
        }
        if query.sort == .library { return filtered }
        return filtered.enumerated().sorted { left, right in
            let a = left.element
            let b = right.element
            switch query.sort {
            case .library:
                break
            case .title:
                let order = a.clip.title.localizedCaseInsensitiveCompare(b.clip.title)
                if order != .orderedSame { return order == .orderedAscending }
            case .episode:
                let order = a.clip.source.episodeTitle.localizedCaseInsensitiveCompare(b.clip.source.episodeTitle)
                if order != .orderedSame { return order == .orderedAscending }
                if a.clip.start != b.clip.start { return a.clip.start < b.clip.start }
            case .recentCue:
                if a.cueUpdatedAt != b.cueUpdatedAt {
                    guard let first = a.cueUpdatedAt else { return false }
                    guard let second = b.cueUpdatedAt else { return true }
                    return first > second
                }
            }
            return left.offset < right.offset
        }.map(\.element)
    }

    func previewNotesImport(
        _ input: ReviewNotesArchive,
        policy: ReviewNotesImportPolicy
    ) throws -> ReviewNotesImportPreview {
        let archive = try input.validated()
        let library = notesLibraryEntries()
        var byLocation: [ReviewAnnotationLocation: ReviewNotesLibraryEntry] = [:]
        for entry in library { byLocation[entry.location] = entry }

        func sameEpisode(_ imported: ReviewNotesTransferEntry, _ entry: ReviewNotesLibraryEntry) -> Bool {
            imported.key.start == entry.clip.start && imported.key.end == entry.clip.end &&
                ReviewNotesText.fold(imported.episodeTitle) == ReviewNotesText.fold(entry.clip.source.episodeTitle) &&
                ReviewNotesText.fold(imported.show) == ReviewNotesText.fold(entry.clip.source.show)
        }

        var targets: [Int: [ReviewNotesLibraryEntry]] = [:]
        var exactLocations = Set<ReviewAnnotationLocation>()
        var episodeMatches = Set<Int>()
        var unmatched: [String] = []
        var ambiguous: [String] = []

        for (index, imported) in archive.entries.enumerated() {
            if let entry = byLocation[imported.location],
               entry.key == imported.key || sameEpisode(imported, entry) {
                targets[index] = [entry]
                exactLocations.insert(entry.location)
                if entry.key != imported.key { episodeMatches.insert(index) }
            }
        }

        var byKey: [ReviewRecallKey: [ReviewNotesLibraryEntry]] = [:]
        for entry in library { byKey[entry.key, default: []].append(entry) }

        for (index, imported) in archive.entries.enumerated() where targets[index] == nil {
            var candidates = byKey[imported.key] ?? []
            if candidates.isEmpty {
                candidates = library.filter { sameEpisode(imported, $0) }
                if !candidates.isEmpty { episodeMatches.insert(index) }
            }
            if candidates.isEmpty {
                unmatched.append(imported.title)
                continue
            }
            if Set(candidates.map(\.key)).count > 1 {
                ambiguous.append(imported.title)
                continue
            }
            let remaining = candidates.filter { !exactLocations.contains($0.location) }
            if remaining.isEmpty {
                ambiguous.append(imported.title)
                continue
            }
            targets[index] = remaining
        }

        var assignments: [ReviewAnnotationLocation: Int] = [:]
        var orderedTargets: [ReviewNotesLibraryEntry] = []
        var importedCues: [ReviewRecallKey: String] = [:]

        for (index, imported) in archive.entries.enumerated() {
            guard let matches = targets[index] else { continue }
            for target in matches {
                if let previous = assignments[target.location] {
                    let other = archive.entries[previous]
                    guard other.notes == imported.notes && other.cue == imported.cue && other.tags == imported.tags else {
                        throw ReviewReplayError.invalid("Several imported entries would change \"\(target.clip.title)\" differently. Import fewer copies or resolve the conflicting entries")
                    }
                } else {
                    assignments[target.location] = index
                    orderedTargets.append(target)
                }
                if !imported.cue.isEmpty {
                    if let previous = importedCues[target.key], previous != imported.cue {
                        throw ReviewReplayError.invalid("The imported file contains different memory cues for \"\(target.clip.title)\"")
                    }
                    importedCues[target.key] = imported.cue
                }
            }
        }

        var changes: [ReviewNotesImportChange] = []
        for target in orderedTargets {
            guard let index = assignments[target.location] else { continue }
            let imported = archive.entries[index]
            let beforeNotes = target.clip.notes
            var afterNotes = beforeNotes
            if !imported.notes.isEmpty {
                switch policy {
                case .keepExisting:
                    if !target.hasNotes { afterNotes = imported.notes }
                case .replace:
                    afterNotes = imported.notes
                case .append:
                    let comparableNotes = ReviewNotesText.normalize(beforeNotes)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !target.hasNotes {
                        afterNotes = imported.notes
                    } else if comparableNotes == imported.notes ||
                                comparableNotes.hasPrefix(imported.notes + "\n\n") ||
                                comparableNotes.hasSuffix("\n\n" + imported.notes) ||
                                comparableNotes.contains("\n\n" + imported.notes + "\n\n") {
                        afterNotes = beforeNotes
                    } else {
                        afterNotes = beforeNotes + "\n\n" + imported.notes
                    }
                }
            }
            if afterNotes != beforeNotes {
                do {
                    afterNotes = try ReviewAnnotationText.notes(afterNotes)
                } catch {
                    throw ReviewReplayError.invalid("Combining notes for \"\(target.clip.title)\" would exceed 10,000 characters. Choose another import option")
                }
            }
            var afterCue = target.cue
            if let cue = importedCues[target.key] {
                if policy == .replace || target.cue.isEmpty { afterCue = cue }
            }
            let beforeTags = target.clip.clipTags
            var afterTags = beforeTags
            if let importedTags = imported.tags {
                switch policy {
                case .keepExisting:
                    if beforeTags.isEmpty { afterTags = importedTags }
                case .append:
                    do {
                        afterTags = try ReviewClipTags.normalized(beforeTags + importedTags)
                    } catch {
                        throw ReviewReplayError.invalid("Combining tags for \"\(target.clip.title)\" would exceed 20 tags. Choose another import option")
                    }
                case .replace:
                    afterTags = importedTags
                }
            }
            if afterNotes != beforeNotes || afterCue != target.cue || afterTags != beforeTags {
                changes.append(ReviewNotesImportChange(
                    location: target.location,
                    key: target.key,
                    title: target.clip.title,
                    playlistTitle: target.playlistTitle,
                    beforeNotes: beforeNotes,
                    afterNotes: afterNotes,
                    beforeCue: target.cue,
                    afterCue: afterCue,
                    matchedByEpisode: episodeMatches.contains(index),
                    beforeTags: beforeTags,
                    afterTags: afterTags
                ))
            }
        }
        return ReviewNotesImportPreview(
            archive: archive,
            policy: policy,
            changes: changes,
            unmatched: unmatched,
            ambiguous: ambiguous,
            unchanged: orderedTargets.count - changes.count,
            baseline: library.map(ReviewNotesTransferEntry.init)
        )
    }

    @discardableResult
    mutating func applyNotesImport(_ preview: ReviewNotesImportPreview, at date: Date) throws -> ReviewNotesImportResult {
        guard date.timeIntervalSince1970.isFinite else {
            throw ReviewReplayError.invalid("The review date is invalid")
        }
        guard notesLibraryEntries().map(ReviewNotesTransferEntry.init) == preview.baseline else {
            throw ReviewReplayError.invalid("Your review notes changed after the import preview. Refresh the preview before importing")
        }
        let checked = try previewNotesImport(preview.archive, policy: preview.policy)
        guard checked == preview else {
            throw ReviewReplayError.invalid("Refresh the import preview before importing")
        }
        var next = self
        var grouped: [ReviewRecallKey: [ReviewNotesImportChange]] = [:]
        var order: [ReviewRecallKey] = []
        for change in checked.changes {
            if grouped[change.key] == nil { order.append(change.key) }
            grouped[change.key, default: []].append(change)
        }
        for key in order {
            let changes = grouped[key] ?? []
            for change in changes {
                if change.beforeTags != change.afterTags {
                    guard let p = next.playlists.firstIndex(where: { $0.id == change.location.playlistID }),
                          let c = next.playlists[p].clips.firstIndex(where: { $0.id == change.location.clipID }) else {
                        throw ReviewReplayError.invalid("This clip is no longer in its review playlist")
                    }
                    next.playlists[p].clips[c].tags = ReviewClipTags.stored(change.afterTags)
                }
                let currentCue = next.memoryCue(for: key)
                let cueChanged = (currentCue?.text ?? "") != change.afterCue
                let noteChanged = change.beforeNotes != change.afterNotes
                guard cueChanged || noteChanged else { continue }
                var nextCue = currentCue
                if cueChanged {
                    nextCue = change.afterCue.isEmpty ? nil : ReviewMemoryCue(key: key, text: change.afterCue, updatedAt: date)
                }
                let annotation = ReviewAnnotationChange(
                    id: UUID(),
                    key: key,
                    date: date,
                    beforeNotes: noteChanged ? [ReviewAnnotationNote(location: change.location, notes: change.beforeNotes)] : [],
                    afterNotes: noteChanged ? [ReviewAnnotationNote(location: change.location, notes: change.afterNotes)] : [],
                    beforeCue: cueChanged ? currentCue : nil,
                    afterCue: cueChanged ? nextCue : nil,
                    cueChanged: cueChanged
                )
                try next.applyImportedAnnotation(annotation)
            }
        }
        next.reconcileSmartCollectionTags(previous: self)
        try next.validate()
        self = next
        return ReviewNotesImportResult(changedClips: checked.changes.count)
    }

    @discardableResult
    mutating func createNotesPlaylist(
        title: String,
        locations: Set<ReviewAnnotationLocation>,
        at date: Date,
        ordered: [ReviewAnnotationLocation]? = nil
    ) throws -> UUID {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 200 else {
            throw ReviewReplayError.invalid("Enter a playlist name of 1 to 200 characters")
        }
        guard !locations.isEmpty else {
            throw ReviewReplayError.invalid("Select at least one clip")
        }
        var entries = notesLibraryEntries().filter { locations.contains($0.location) }
        guard entries.count == locations.count else {
            throw ReviewReplayError.invalid("Some selected clips are no longer in your review playlists")
        }
        if let ordered {
            var ranks: [ReviewAnnotationLocation: Int] = [:]
            for (index, location) in ordered.enumerated() where ranks[location] == nil {
                ranks[location] = index
            }
            entries = entries.enumerated().sorted {
                let left = ranks[$0.element.id] ?? (ordered.count + $0.offset)
                let right = ranks[$1.element.id] ?? (ordered.count + $1.offset)
                return left < right
            }.map(\.element)
        }
        var mergedTags: [ReviewRecallKey: [String]] = [:]
        for entry in entries {
            for tag in entry.clip.clipTags where !(mergedTags[entry.key] ?? []).contains(tag) {
                mergedTags[entry.key, default: []].append(tag)
            }
        }
        var seen = Set<ReviewRecallKey>()
        var clips: [ReviewReplayClip] = []
        for entry in entries where seen.insert(entry.key).inserted {
            let clip = entry.clip
            var copy = ReviewReplayClip(
                title: clip.title,
                source: clip.source,
                notes: clip.notes,
                origin: clip.origin,
                impact: clip.impact,
                start: clip.start,
                end: clip.end
            )
            copy.speed = clip.speed
            let tags = mergedTags[entry.key] ?? []
            if tags.count > ReviewClipTags.maximumPerClip {
                throw ReviewReplayError.invalid("Copies of \"\(clip.title)\" have more than 20 different tags together. Select fewer copies or remove some tags")
            }
            copy.tags = ReviewClipTags.stored(tags)
            clips.append(copy)
        }
        guard clips.count <= 500 else {
            throw ReviewReplayError.invalid("Select no more than 500 different clips for one playlist")
        }
        guard playlists.count < 100 else {
            throw ReviewReplayError.invalid("You can save up to 100 different review playlists")
        }
        let playlist = ReviewReplayPlaylist(title: name, clips: clips, createdAt: date)
        var next = self
        next.playlists.append(playlist)
        try next.validate()
        if next.selectedID == nil { next.selectedID = playlist.id }
        self = next
        return playlist.id
    }
}
