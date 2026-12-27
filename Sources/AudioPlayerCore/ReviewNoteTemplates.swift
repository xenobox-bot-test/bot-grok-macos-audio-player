import Foundation

public enum ReviewNoteTemplateTarget: String, Codable, CaseIterable, Identifiable, Sendable {
    case notesOnly = "Clip Notes Only"
    case cueOnly = "Memory Cue Only"
    case notesAndCue = "Notes and Memory Cue"

    public var id: String { rawValue }
}

public enum ReviewNoteTemplateApplyMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case append = "Append to Existing"
    case fillEmptyOnly = "Fill Empty Fields Only"
    case replace = "Replace Existing"

    public var id: String { rawValue }
}

public struct ReviewNoteTemplate: Codable, Equatable, Identifiable, Sendable {
    public static let maximumTemplates = 50
    public static let maximumNameLength = 80

    public let id: UUID
    public var name: String
    public var notesBody: String
    public var cueBody: String
    public var defaultTags: [String]?
    public var target: ReviewNoteTemplateTarget
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        notesBody: String = "",
        cueBody: String = "",
        defaultTags: [String]? = nil,
        target: ReviewNoteTemplateTarget = .notesAndCue,
        createdAt: Date = Date(),
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.notesBody = notesBody
        self.cueBody = cueBody
        self.defaultTags = defaultTags
        self.target = target
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }

    public var templateTags: [String] {
        ReviewClipTags.display(defaultTags)
    }

    public func validate() throws {
        let cleanedName = PodcastGlossaryText.clean(name)
        guard !cleanedName.isEmpty, cleanedName.count <= Self.maximumNameLength else {
            throw ReviewReplayError.invalid("Enter a template name of 1 to 80 characters")
        }
        guard createdAt.timeIntervalSince1970.isFinite, updatedAt.timeIntervalSince1970.isFinite else {
            throw ReviewReplayError.invalid("The note template timestamps are invalid")
        }
        let cleanedNotes = try ReviewAnnotationText.notes(notesBody)
        let cleanedCue = try ReviewAnnotationText.cue(cueBody)
        switch target {
        case .notesOnly:
            guard !cleanedNotes.isEmpty else {
                throw ReviewReplayError.invalid("Enter clip note text for this template")
            }
        case .cueOnly:
            guard !cleanedCue.isEmpty else {
                throw ReviewReplayError.invalid("Enter memory cue text for this template")
            }
        case .notesAndCue:
            guard !cleanedNotes.isEmpty || !cleanedCue.isEmpty else {
                throw ReviewReplayError.invalid("Enter clip note text or a memory cue for this template")
            }
        }
        if let defaultTags {
            _ = try ReviewClipTags.normalized(defaultTags)
        }
    }

    public static func builtInPresets(at date: Date = Date()) -> [ReviewNoteTemplate] {
        [
            ReviewNoteTemplate(
                name: "Key Takeaway",
                notesBody: "Episode: {{episode}} ({{timestamp}})\nKey idea:\nWhy it matters:",
                cueBody: "Main takeaway from {{title}}?",
                defaultTags: ["takeaway"],
                target: .notesAndCue,
                createdAt: date,
                updatedAt: date
            ),
            ReviewNoteTemplate(
                name: "Action Item",
                notesBody: "Action from {{episode}}:\nNext step:\nWhen to apply:",
                cueBody: "What action comes from {{title}}?",
                defaultTags: ["action"],
                target: .notesAndCue,
                createdAt: date,
                updatedAt: date
            ),
            ReviewNoteTemplate(
                name: "Vocabulary & Concept",
                notesBody: "Term: {{title}}\nDefinition:\nExample from {{show}}:",
                cueBody: "Define {{title}}",
                defaultTags: ["concept"],
                target: .notesAndCue,
                createdAt: date,
                updatedAt: date
            )
        ]
    }
}

public struct ReviewNoteTemplatePreviewItem: Identifiable, Equatable, Sendable {
    public let id: ReviewAnnotationLocation
    public let clipTitle: String
    public let playlistTitle: String
    public let notesBefore: String
    public let notesAfter: String
    public let cueBefore: String
    public let cueAfter: String
    public let addedTags: [String]
    public let willChange: Bool
}

public struct ReviewNoteTemplateApplyPreview: Equatable, Sendable {
    public let templateID: UUID
    public let templateName: String
    public let mode: ReviewNoteTemplateApplyMode
    public let items: [ReviewNoteTemplatePreviewItem]
    public let changedCount: Int
    public let unchangedCount: Int
    public let skippedTagLimitCount: Int
}

public struct ReviewNoteTemplateApplyResult: Equatable, Sendable {
    public let updatedClips: Int
    public let updatedCues: Int
    public let taggedClips: Int
    public let unchangedClips: Int
}

public extension ReviewReplayState {
    var savedNoteTemplates: [ReviewNoteTemplate] {
        noteTemplates ?? []
    }

    func validateNoteTemplates() throws {
        let items = savedNoteTemplates
        guard items.count <= ReviewNoteTemplate.maximumTemplates else {
            throw ReviewReplayError.invalid("You can save up to 50 note templates")
        }
        guard Set(items.map(\.id)).count == items.count else {
            throw ReviewReplayError.invalid("Saved note templates must have unique identifiers")
        }
        var seenNames = Set<String>()
        for item in items {
            try item.validate()
            let folded = ReviewNotesText.fold(PodcastGlossaryText.clean(item.name))
            guard seenNames.insert(folded).inserted else {
                throw ReviewReplayError.invalid("Note template names must be unique")
            }
        }
    }

    mutating func saveNoteTemplate(_ template: ReviewNoteTemplate) throws {
        var cleaned = template
        cleaned.name = PodcastGlossaryText.clean(template.name)
        cleaned.notesBody = try ReviewAnnotationText.notes(template.notesBody)
        cleaned.cueBody = try ReviewAnnotationText.cue(template.cueBody)
        if let rawTags = template.defaultTags {
            let normalized = try ReviewClipTags.normalized(rawTags)
            cleaned.defaultTags = normalized.isEmpty ? nil : normalized
        }
        try cleaned.validate()

        var list = savedNoteTemplates
        let foldedName = ReviewNotesText.fold(cleaned.name)
        if list.contains(where: { $0.id != cleaned.id && ReviewNotesText.fold($0.name) == foldedName }) {
            throw ReviewReplayError.invalid("A note template named \"\(cleaned.name)\" already exists")
        }
        if let index = list.firstIndex(where: { $0.id == cleaned.id }) {
            list[index] = cleaned
        } else {
            guard list.count < ReviewNoteTemplate.maximumTemplates else {
                throw ReviewReplayError.invalid("You can save up to 50 note templates")
            }
            list.append(cleaned)
        }

        var next = self
        next.noteTemplates = list.isEmpty ? nil : list
        try next.validate()
        self = next
    }

    mutating func deleteNoteTemplate(_ id: UUID) throws {
        var list = savedNoteTemplates
        guard let index = list.firstIndex(where: { $0.id == id }) else {
            throw ReviewReplayError.invalid("This note template no longer exists")
        }
        list.remove(at: index)
        var next = self
        next.noteTemplates = list.isEmpty ? nil : list
        try next.validate()
        self = next
    }

    mutating func moveNoteTemplate(_ id: UUID, offset: Int) throws {
        var list = savedNoteTemplates
        guard let index = list.firstIndex(where: { $0.id == id }) else {
            throw ReviewReplayError.invalid("This note template no longer exists")
        }
        let target = index + offset
        guard list.indices.contains(target) else { return }
        let item = list.remove(at: index)
        list.insert(item, at: target)
        var next = self
        next.noteTemplates = list
        try next.validate()
        self = next
    }

    @discardableResult
    mutating func installBuiltInNoteTemplates(at date: Date = Date()) throws -> Int {
        var next = self
        var existingNames = Set(next.savedNoteTemplates.map { ReviewNotesText.fold($0.name) })
        var added = 0
        for preset in ReviewNoteTemplate.builtInPresets(at: date) {
            let folded = ReviewNotesText.fold(preset.name)
            if existingNames.insert(folded).inserted {
                try next.saveNoteTemplate(preset)
                added += 1
            }
        }
        self = next
        return added
    }

    func previewNoteTemplate(
        _ templateID: UUID,
        entries: [ReviewNotesLibraryEntry],
        mode: ReviewNoteTemplateApplyMode = .append,
        includeDefaultTags: Bool = true
    ) throws -> ReviewNoteTemplateApplyPreview {
        guard let template = savedNoteTemplates.first(where: { $0.id == templateID }) else {
            throw ReviewReplayError.invalid("Choose a saved note template first")
        }
        guard !entries.isEmpty else {
            throw ReviewReplayError.invalid("Select at least one clip to apply a note template")
        }

        let liveLookup = Dictionary(uniqueKeysWithValues: notesLibraryEntries().map { ($0.location, $0) })
        var items: [ReviewNoteTemplatePreviewItem] = []
        var changedCount = 0
        var unchangedCount = 0
        var skippedTagLimitCount = 0
        var sharedCues: [ReviewRecallKey: String] = [:]
        var seenLocations = Set<ReviewAnnotationLocation>()

        for requested in entries {
            guard seenLocations.insert(requested.location).inserted,
                  let entry = liveLookup[requested.location] else { continue }
            let renderedNotes = Self.expandTemplatePlaceholders(template.notesBody, for: entry)
            let renderedCue = Self.expandTemplatePlaceholders(template.cueBody, for: entry)

            let notesBefore = entry.clip.notes.trimmingCharacters(in: .whitespacesAndNewlines)
            let cueBefore = entry.cue.trimmingCharacters(in: .whitespacesAndNewlines)

            let notesAfter: String
            if template.target == .notesOnly || template.target == .notesAndCue {
                notesAfter = Self.resolvedText(existing: notesBefore, incoming: renderedNotes, mode: mode, separator: "\n\n", maxLength: ReviewAnnotationText.maximumNotes)
            } else {
                notesAfter = notesBefore
            }

            let cueAfter: String
            if template.target == .cueOnly || template.target == .notesAndCue {
                if let shared = sharedCues[entry.key] {
                    cueAfter = shared
                } else {
                    let candidate = Self.resolvedText(existing: cueBefore, incoming: renderedCue, mode: mode, separator: " ", maxLength: ReviewAnnotationText.maximumCue)
                    cueAfter = (try? ReviewAnnotationText.cue(candidate)) ?? cueBefore
                    sharedCues[entry.key] = cueAfter
                }
            } else {
                cueAfter = cueBefore
            }

            var addedTags: [String] = []
            if includeDefaultTags, !template.templateTags.isEmpty {
                let existing = Set(entry.clip.clipTags)
                var remainingCapacity = max(0, ReviewClipTags.maximumPerClip - existing.count)
                for tag in template.templateTags where !existing.contains(tag) {
                    if remainingCapacity > 0 {
                        addedTags.append(tag)
                        remainingCapacity -= 1
                    } else {
                        skippedTagLimitCount += 1
                    }
                }
            }

            let willChange = (notesAfter != notesBefore) || (cueAfter != cueBefore) || !addedTags.isEmpty
            if willChange {
                changedCount += 1
            } else {
                unchangedCount += 1
            }

            items.append(ReviewNoteTemplatePreviewItem(
                id: entry.location,
                clipTitle: entry.clip.title,
                playlistTitle: entry.playlistTitle,
                notesBefore: notesBefore,
                notesAfter: notesAfter,
                cueBefore: cueBefore,
                cueAfter: cueAfter,
                addedTags: addedTags,
                willChange: willChange
            ))
        }

        guard !items.isEmpty else {
            throw ReviewReplayError.invalid("The selected clips are no longer in your review playlists")
        }

        return ReviewNoteTemplateApplyPreview(
            templateID: template.id,
            templateName: template.name,
            mode: mode,
            items: items,
            changedCount: changedCount,
            unchangedCount: unchangedCount,
            skippedTagLimitCount: skippedTagLimitCount
        )
    }

    @discardableResult
    mutating func applyNoteTemplate(
        _ templateID: UUID,
        entries: [ReviewNotesLibraryEntry],
        mode: ReviewNoteTemplateApplyMode = .append,
        includeDefaultTags: Bool = true,
        at date: Date = Date()
    ) throws -> ReviewNoteTemplateApplyResult {
        let preview = try previewNoteTemplate(
            templateID,
            entries: entries,
            mode: mode,
            includeDefaultTags: includeDefaultTags
        )
        guard preview.changedCount > 0 else {
            throw ReviewReplayError.invalid("All selected clips already match this template")
        }

        var next = self
        var updatedClips = 0
        var updatedCues = 0
        var taggedClips = 0
        var cueState = next.memoryCues ?? ReviewMemoryCueState()
        var cuesModified = false
        var writtenCueKeys = Set<ReviewRecallKey>()

        for item in preview.items where item.willChange {
            guard let playlistIndex = next.playlists.firstIndex(where: { $0.id == item.id.playlistID }),
                  let clipIndex = next.playlists[playlistIndex].clips.firstIndex(where: { $0.id == item.id.clipID }) else {
                continue
            }

            var clip = next.playlists[playlistIndex].clips[clipIndex]
            var clipChanged = false

            if item.notesAfter != item.notesBefore {
                clip.notes = try ReviewAnnotationText.notes(item.notesAfter)
                clipChanged = true
            }
            if !item.addedTags.isEmpty {
                let combined = try ReviewClipTags.normalized(clip.clipTags + item.addedTags)
                clip.tags = combined.isEmpty ? nil : combined
                taggedClips += 1
                clipChanged = true
            }
            if clipChanged {
                next.playlists[playlistIndex].clips[clipIndex] = clip
                updatedClips += 1
            }

            if item.cueAfter != item.cueBefore && writtenCueKeys.insert(ReviewRecallKey(clip)).inserted {
                let key = ReviewRecallKey(clip)
                cueState.cues.removeAll { $0.key == key }
                if !item.cueAfter.isEmpty {
                    let normalizedCue = try ReviewAnnotationText.cue(item.cueAfter)
                    if !normalizedCue.isEmpty {
                        cueState.cues.append(ReviewMemoryCue(key: key, text: normalizedCue, updatedAt: date))
                    }
                }
                cuesModified = true
                updatedCues += 1
            }
        }

        if cuesModified {
            next.memoryCues = cueState
        }

        try next.validate()
        self = next
        return ReviewNoteTemplateApplyResult(
            updatedClips: updatedClips,
            updatedCues: updatedCues,
            taggedClips: taggedClips,
            unchangedClips: preview.unchangedCount
        )
    }

    private static func expandTemplatePlaceholders(_ text: String, for entry: ReviewNotesLibraryEntry) -> String {
        text
            .replacingOccurrences(of: "{{episode}}", with: entry.clip.source.episodeTitle)
            .replacingOccurrences(of: "{{show}}", with: entry.clip.source.show)
            .replacingOccurrences(of: "{{title}}", with: entry.clip.title)
            .replacingOccurrences(of: "{{timestamp}}", with: ReviewReplayTime.format(entry.clip.start))
    }

    private static func resolvedText(
        existing: String,
        incoming: String,
        mode: ReviewNoteTemplateApplyMode,
        separator: String,
        maxLength: Int
    ) -> String {
        let trimmedIncoming = incoming.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedIncoming.isEmpty else { return existing }
        switch mode {
        case .fillEmptyOnly:
            guard existing.isEmpty else { return existing }
            return String(trimmedIncoming.prefix(maxLength))
        case .replace:
            return String(trimmedIncoming.prefix(maxLength))
        case .append:
            if existing.isEmpty {
                return String(trimmedIncoming.prefix(maxLength))
            }
            if ReviewNotesText.fold(existing).contains(ReviewNotesText.fold(trimmedIncoming)) {
                return existing
            }
            return String((existing + separator + trimmedIncoming).prefix(maxLength))
        }
    }
}
