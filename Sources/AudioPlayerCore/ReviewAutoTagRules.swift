import Foundation

public enum ReviewAutoTagField: String, Codable, CaseIterable, Identifiable, Sendable {
    case anyText = "Any Clip Text"
    case clipTitle = "Clip Title"
    case clipNotes = "Clip Notes"
    case episodeTitle = "Episode Title"
    case memoryCue = "Memory Cue"

    public var id: String { rawValue }
}

public enum ReviewAutoTagMatchMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case containsAny = "Matches Any Keyword"
    case containsAll = "Matches All Keywords"
    case exactPhrase = "Contains Exact Phrase"

    public var id: String { rawValue }
}

public struct ReviewAutoTagRule: Codable, Equatable, Identifiable, Sendable {
    public static let maximumRules = 50
    public static let maximumNameLength = 80
    public static let maximumKeywords = 20
    public static let maximumKeywordLength = 80

    public let id: UUID
    public var name: String
    public var isEnabled: Bool
    public var field: ReviewAutoTagField
    public var matchMode: ReviewAutoTagMatchMode
    public var keywords: [String]
    public var minimumImpact: Int?
    public var tagsToApply: [String]
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool = true,
        field: ReviewAutoTagField = .anyText,
        matchMode: ReviewAutoTagMatchMode = .containsAny,
        keywords: [String],
        minimumImpact: Int? = nil,
        tagsToApply: [String],
        createdAt: Date = Date(),
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.field = field
        self.matchMode = matchMode
        self.keywords = keywords
        self.minimumImpact = minimumImpact
        self.tagsToApply = tagsToApply
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }

    public static func parseKeywords(_ input: String) throws -> [String] {
        let separators = CharacterSet(charactersIn: ",，、").union(.newlines)
        let parts = input.components(separatedBy: separators)
            .map { PodcastGlossaryText.clean($0) }
            .filter { !$0.isEmpty }
        guard !parts.isEmpty else {
            throw ReviewReplayError.invalid("Enter at least one keyword or phrase")
        }
        var seen = Set<String>()
        var result: [String] = []
        for part in parts {
            guard part.count <= maximumKeywordLength else {
                throw ReviewReplayError.invalid("Each keyword must be 80 characters or fewer")
            }
            let folded = ReviewNotesText.fold(part)
            if seen.insert(folded).inserted {
                result.append(part)
            }
        }
        guard result.count <= maximumKeywords else {
            throw ReviewReplayError.invalid("A rule can have up to 20 keywords")
        }
        return result
    }

    public func validate() throws {
        let cleanedName = PodcastGlossaryText.clean(name)
        guard !cleanedName.isEmpty, cleanedName.count <= Self.maximumNameLength else {
            throw ReviewReplayError.invalid("Enter a rule name of 1 to 80 characters")
        }
        guard createdAt.timeIntervalSince1970.isFinite, updatedAt.timeIntervalSince1970.isFinite else {
            throw ReviewReplayError.invalid("The auto-tag rule timestamps are invalid")
        }
        guard !keywords.isEmpty, keywords.count <= Self.maximumKeywords else {
            throw ReviewReplayError.invalid("Enter between 1 and 20 keywords for this rule")
        }
        for keyword in keywords {
            let cleaned = PodcastGlossaryText.clean(keyword)
            guard !cleaned.isEmpty, cleaned.count <= Self.maximumKeywordLength else {
                throw ReviewReplayError.invalid("Each keyword must be 1 to 80 characters")
            }
        }
        if let minimumImpact, !(1...5).contains(minimumImpact) {
            throw ReviewReplayError.invalid("Choose a minimum impact from 1 to 5")
        }
        let normalizedTags = try ReviewClipTags.normalized(tagsToApply)
        guard !normalizedTags.isEmpty else {
            throw ReviewReplayError.invalid("Enter at least one tag to apply")
        }
    }

    public func matches(_ entry: ReviewNotesLibraryEntry) -> Bool {
        if let minimumImpact {
            guard let impact = entry.clip.impact, impact >= minimumImpact else {
                return false
            }
        }
        let rawText: String
        switch field {
        case .anyText:
            rawText = [
                entry.clip.title,
                entry.clip.notes,
                entry.clip.source.episodeTitle,
                entry.clip.source.show,
                entry.cue
            ].joined(separator: "\n")
        case .clipTitle:
            rawText = entry.clip.title
        case .clipNotes:
            rawText = entry.clip.notes
        case .episodeTitle:
            rawText = entry.clip.source.episodeTitle
        case .memoryCue:
            rawText = entry.cue
        }
        let haystack = ReviewNotesText.fold(rawText)
        let foldedKeywords = keywords
            .map { ReviewNotesText.fold(PodcastGlossaryText.clean($0)) }
            .filter { !$0.isEmpty }
        guard !foldedKeywords.isEmpty else { return false }

        switch matchMode {
        case .containsAny:
            return foldedKeywords.contains { haystack.contains($0) }
        case .containsAll:
            return foldedKeywords.allSatisfy { haystack.contains($0) }
        case .exactPhrase:
            let phrase = foldedKeywords.joined(separator: " ")
            return haystack.contains(phrase)
        }
    }
}

public struct ReviewAutoTagMatch: Identifiable, Equatable, Sendable {
    public var id: ReviewAnnotationLocation { location }
    public let location: ReviewAnnotationLocation
    public let clipTitle: String
    public let episodeTitle: String
    public let matchedRuleNames: [String]
    public let tagsToAdd: [String]
    public let cappedCount: Int
}

public struct ReviewAutoTagPreview: Equatable, Sendable {
    public let evaluatedRuleCount: Int
    public let scannedClipCount: Int
    public let matches: [ReviewAutoTagMatch]

    public var totalTagsToAdd: Int {
        matches.reduce(0) { $0 + $1.tagsToAdd.count }
    }
}

public struct ReviewAutoTagApplyResult: Equatable, Sendable {
    public let updatedClips: Int
    public let addedTags: Int
    public let skippedDueToLimit: Int
}

public extension ReviewReplayState {
    var savedAutoTagRules: [ReviewAutoTagRule] {
        autoTagRules ?? []
    }

    func validateAutoTagRules() throws {
        guard let rules = autoTagRules else { return }
        guard rules.count <= ReviewAutoTagRule.maximumRules else {
            throw ReviewReplayError.invalid("You can save up to 50 auto-tag rules")
        }
        guard Set(rules.map(\.id)).count == rules.count else {
            throw ReviewReplayError.invalid("The saved auto-tag rules contain duplicate identifiers")
        }
        var seenNames = Set<String>()
        for rule in rules {
            try rule.validate()
            let key = PodcastGlossaryText.clean(rule.name).lowercased(with: Locale(identifier: "en_US_POSIX"))
            guard seenNames.insert(key).inserted else {
                throw ReviewReplayError.invalid("An auto-tag rule named \"\(PodcastGlossaryText.clean(rule.name))\" already exists")
            }
        }
    }

    mutating func saveAutoTagRule(_ rule: ReviewAutoTagRule) throws {
        var cleaned = rule
        cleaned.name = PodcastGlossaryText.clean(rule.name)
        cleaned.keywords = try ReviewAutoTagRule.parseKeywords(rule.keywords.joined(separator: ","))
        cleaned.tagsToApply = try ReviewClipTags.normalized(rule.tagsToApply)
        try cleaned.validate()

        var next = self
        var list = next.savedAutoTagRules
        if let index = list.firstIndex(where: { $0.id == cleaned.id }) {
            list[index] = cleaned
        } else {
            list.append(cleaned)
        }
        next.autoTagRules = list.isEmpty ? nil : list
        try next.validate()
        self = next
    }

    mutating func deleteAutoTagRule(_ id: UUID) throws {
        var list = savedAutoTagRules
        guard let index = list.firstIndex(where: { $0.id == id }) else {
            throw ReviewReplayError.invalid("The selected auto-tag rule no longer exists")
        }
        list.remove(at: index)
        var next = self
        next.autoTagRules = list.isEmpty ? nil : list
        try next.validate()
        self = next
    }

    mutating func toggleAutoTagRule(_ id: UUID, isEnabled: Bool, at date: Date) throws {
        var list = savedAutoTagRules
        guard let index = list.firstIndex(where: { $0.id == id }) else {
            throw ReviewReplayError.invalid("The selected auto-tag rule no longer exists")
        }
        list[index].isEnabled = isEnabled
        list[index].updatedAt = date
        var next = self
        next.autoTagRules = list
        try next.validate()
        self = next
    }

    mutating func moveAutoTagRule(_ id: UUID, offset: Int) throws {
        var list = savedAutoTagRules
        guard let index = list.firstIndex(where: { $0.id == id }) else {
            throw ReviewReplayError.invalid("The selected auto-tag rule no longer exists")
        }
        let target = index + offset
        guard list.indices.contains(target) else {
            throw ReviewReplayError.invalid("The auto-tag rule cannot move further in that direction")
        }
        let item = list.remove(at: index)
        list.insert(item, at: target)
        var next = self
        next.autoTagRules = list
        try next.validate()
        self = next
    }

    @discardableResult
    mutating func installBuiltInAutoTagRules(at date: Date) throws -> Int {
        let presets: [ReviewAutoTagRule] = [
            ReviewAutoTagRule(
                name: "Book & Paper References",
                isEnabled: true,
                field: .anyText,
                matchMode: .containsAny,
                keywords: ["book", "paper", "author", "chapter"],
                minimumImpact: nil,
                tagsToApply: ["reading", "reference"],
                createdAt: date
            ),
            ReviewAutoTagRule(
                name: "Actionable Follow-Ups",
                isEnabled: true,
                field: .clipNotes,
                matchMode: .containsAny,
                keywords: ["todo", "try this", "follow up", "action"],
                minimumImpact: nil,
                tagsToApply: ["action"],
                createdAt: date
            ),
            ReviewAutoTagRule(
                name: "High-Impact Architecture",
                isEnabled: true,
                field: .anyText,
                matchMode: .containsAny,
                keywords: ["architecture", "design", "tradeoff", "scaling"],
                minimumImpact: 4,
                tagsToApply: ["architecture", "key-insight"],
                createdAt: date
            )
        ]
        var next = self
        var existingNames = Set(
            next.savedAutoTagRules.map {
                PodcastGlossaryText.clean($0.name).lowercased(with: Locale(identifier: "en_US_POSIX"))
            }
        )
        var list = next.savedAutoTagRules
        var added = 0
        for preset in presets {
            let key = preset.name.lowercased(with: Locale(identifier: "en_US_POSIX"))
            guard !existingNames.contains(key) else { continue }
            guard list.count < ReviewAutoTagRule.maximumRules else { break }
            list.append(preset)
            existingNames.insert(key)
            added += 1
        }
        next.autoTagRules = list.isEmpty ? nil : list
        try next.validate()
        self = next
        return added
    }

    func previewAutoTagRules(
        entries: [ReviewNotesLibraryEntry],
        ruleID: UUID? = nil
    ) throws -> ReviewAutoTagPreview {
        let rules: [ReviewAutoTagRule]
        if let ruleID {
            guard let found = savedAutoTagRules.first(where: { $0.id == ruleID }) else {
                throw ReviewReplayError.invalid("The selected auto-tag rule no longer exists")
            }
            rules = [found]
        } else {
            rules = savedAutoTagRules.filter(\.isEnabled)
        }

        var matches: [ReviewAutoTagMatch] = []
        let live = Dictionary(uniqueKeysWithValues: notesLibraryEntries().map { ($0.location, $0) })
        var seenLocations = Set<ReviewAnnotationLocation>()
        let currentEntries = entries.compactMap { entry -> ReviewNotesLibraryEntry? in
            guard seenLocations.insert(entry.location).inserted else { return nil }
            return live[entry.location]
        }
        for entry in currentEntries {
            let existing = Set(entry.clip.clipTags)
            var matchedNames: [String] = []
            var candidateTags: [String] = []
            var seenNew = Set<String>()

            for rule in rules where rule.matches(entry) {
                var ruleContributed = false
                let normalized = (try? ReviewClipTags.normalized(rule.tagsToApply)) ?? rule.tagsToApply
                for tag in normalized where !existing.contains(tag) {
                    if seenNew.insert(tag).inserted {
                        candidateTags.append(tag)
                        ruleContributed = true
                    }
                }
                if ruleContributed {
                    matchedNames.append(rule.name)
                }
            }

            guard !candidateTags.isEmpty else { continue }
            let remainingCapacity = max(0, ReviewClipTags.maximumPerClip - existing.count)
            let allowed = Array(candidateTags.prefix(remainingCapacity))
            let capped = candidateTags.count - allowed.count
            guard !allowed.isEmpty || capped > 0 else { continue }
            matches.append(
                ReviewAutoTagMatch(
                    location: entry.location,
                    clipTitle: entry.clip.title,
                    episodeTitle: entry.clip.source.episodeTitle,
                    matchedRuleNames: matchedNames,
                    tagsToAdd: allowed,
                    cappedCount: capped
                )
            )
        }

        return ReviewAutoTagPreview(
            evaluatedRuleCount: rules.count,
            scannedClipCount: currentEntries.count,
            matches: matches
        )
    }

    @discardableResult
    mutating func applyAutoTagRules(
        entries: [ReviewNotesLibraryEntry],
        ruleID: UUID? = nil
    ) throws -> ReviewAutoTagApplyResult {
        let preview = try previewAutoTagRules(entries: entries, ruleID: ruleID)
        let actionable = preview.matches.filter { !$0.tagsToAdd.isEmpty }
        let skipped = preview.matches.reduce(0) { $0 + $1.cappedCount }
        guard !actionable.isEmpty else {
            throw ReviewReplayError.invalid("No clips need new tags from the selected rules")
        }

        var byLocation: [ReviewAnnotationLocation: [String]] = [:]
        for match in actionable {
            byLocation[match.location] = match.tagsToAdd
        }

        var next = self
        var updatedClips = 0
        var addedTags = 0
        for p in next.playlists.indices {
            for c in next.playlists[p].clips.indices {
                let clip = next.playlists[p].clips[c]
                let location = ReviewAnnotationLocation(playlistID: next.playlists[p].id, clipID: clip.id)
                guard let toAdd = byLocation[location] else { continue }
                let merged = try ReviewClipTags.normalized(clip.clipTags + toAdd)
                let stored = ReviewClipTags.stored(merged)
                if stored != clip.tags {
                    next.playlists[p].clips[c].tags = stored
                    updatedClips += 1
                    addedTags += toAdd.count
                }
            }
        }
        next.reconcileSmartCollectionTags(previous: self)
        try next.validate()
        self = next
        return ReviewAutoTagApplyResult(
            updatedClips: updatedClips,
            addedTags: addedTags,
            skippedDueToLimit: skipped
        )
    }
}
