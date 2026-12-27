import Foundation

public enum ReviewAuditSeverity: String, Codable, CaseIterable, Identifiable, Sendable {
    case warning = "Warning"
    case suggestion = "Suggestion"

    public var id: String { rawValue }
}

public enum ReviewAuditIssueKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case missingNotes = "Missing Clip Notes"
    case missingCue = "Missing Memory Cue"
    case untagged = "Untagged Clip"
    case tooShort = "Very Short Clip"
    case tooLong = "Very Long Clip"
    case unratedImpact = "Unrated Impact"
    case neverPlayed = "Never Played"

    public var id: String { rawValue }

    public var severity: ReviewAuditSeverity {
        switch self {
        case .missingNotes, .tooShort, .tooLong:
            return .warning
        case .missingCue, .untagged, .unratedImpact, .neverPlayed:
            return .suggestion
        }
    }
}

public struct ReviewAuditPreferences: Codable, Equatable, Sendable {
    public static let minimumSecondsRange = 3...120
    public static let maximumSecondsRange = 60...1_800

    public var minimumClipSeconds: Int = 8
    public var maximumClipSeconds: Int = 300
    public var disabledKinds: [ReviewAuditIssueKind] = []

    public init(
        minimumClipSeconds: Int = 8,
        maximumClipSeconds: Int = 300,
        disabledKinds: [ReviewAuditIssueKind] = []
    ) {
        self.minimumClipSeconds = minimumClipSeconds
        self.maximumClipSeconds = maximumClipSeconds
        self.disabledKinds = disabledKinds
    }

    public func isEnabled(_ kind: ReviewAuditIssueKind) -> Bool {
        !disabledKinds.contains(kind)
    }

    public func validate() throws {
        guard Self.minimumSecondsRange.contains(minimumClipSeconds) else {
            throw ReviewReplayError.invalid("Choose a minimum clip length between 3 and 120 seconds")
        }
        guard Self.maximumSecondsRange.contains(maximumClipSeconds) else {
            throw ReviewReplayError.invalid("Choose a maximum clip length between 60 and 1,800 seconds")
        }
        guard minimumClipSeconds < maximumClipSeconds else {
            throw ReviewReplayError.invalid("The minimum clip length must be shorter than the maximum clip length")
        }
        guard Set(disabledKinds).count == disabledKinds.count else {
            throw ReviewReplayError.invalid("The saved audit preferences contain duplicate disabled checks")
        }
    }
}

public struct ReviewAuditFinding: Identifiable, Equatable, Sendable {
    public var id: String {
        "\(location.playlistID.uuidString):\(location.clipID.uuidString):\(kind.rawValue)"
    }
    public let location: ReviewAnnotationLocation
    public let playlistTitle: String
    public let episodeTitle: String
    public let clipTitle: String
    public let clipDuration: TimeInterval
    public let kind: ReviewAuditIssueKind
    public let detail: String

    public var severity: ReviewAuditSeverity { kind.severity }
}

public struct ReviewAuditKindSummary: Identifiable, Equatable, Sendable {
    public var id: ReviewAuditIssueKind { kind }
    public let kind: ReviewAuditIssueKind
    public let count: Int
}

public struct ReviewAuditReport: Equatable, Sendable {
    public let totalClips: Int
    public let healthyClips: Int
    public let flaggedClips: Int
    public let warningCount: Int
    public let suggestionCount: Int
    public let healthScore: Int
    public let summaries: [ReviewAuditKindSummary]
    public let findings: [ReviewAuditFinding]
}

public extension ReviewReplayState {
    var effectiveAuditPreferences: ReviewAuditPreferences {
        auditPreferences ?? ReviewAuditPreferences()
    }

    mutating func saveAuditPreferences(_ preferences: ReviewAuditPreferences) throws {
        var normalized = preferences
        normalized.disabledKinds = ReviewAuditIssueKind.allCases.filter { preferences.disabledKinds.contains($0) }
        try normalized.validate()
        var next = self
        next.auditPreferences = normalized
        try next.validate()
        self = next
    }

    func auditReport(
        preferences: ReviewAuditPreferences? = nil,
        entries: [ReviewNotesLibraryEntry]? = nil
    ) -> ReviewAuditReport {
        let config = preferences ?? effectiveAuditPreferences
        let scope = entries ?? notesLibraryEntries()
        var findings: [ReviewAuditFinding] = []
        var flaggedLocations = Set<ReviewAnnotationLocation>()
        var counts: [ReviewAuditIssueKind: Int] = [:]

        for entry in scope {
            let clip = entry.clip
            let duration = clip.duration
            let durationSeconds = Int(duration.rounded())
            var entryFindings: [(ReviewAuditIssueKind, String)] = []

            if config.isEnabled(.missingNotes),
               clip.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                entryFindings.append((.missingNotes, "Add notes explaining why this clip matters"))
            }
            if config.isEnabled(.missingCue),
               entry.cue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                entryFindings.append((.missingCue, "Add a short memory cue for active recall"))
            }
            if config.isEnabled(.untagged), clip.clipTags.isEmpty {
                entryFindings.append((.untagged, "Assign at least one tag for filtering"))
            }
            if config.isEnabled(.tooShort), duration < Double(config.minimumClipSeconds) {
                entryFindings.append((.tooShort, "Clip is \(durationSeconds)s (shorter than \(config.minimumClipSeconds)s threshold)"))
            }
            if config.isEnabled(.tooLong), duration > Double(config.maximumClipSeconds) {
                entryFindings.append((.tooLong, "Clip is \(durationSeconds)s (longer than \(config.maximumClipSeconds)s threshold)"))
            }
            if config.isEnabled(.unratedImpact), clip.impact == nil {
                entryFindings.append((.unratedImpact, "Set a 1 to 5 impact rating to prioritize study"))
            }
            if config.isEnabled(.neverPlayed), clip.playCount == 0 && clip.status == .pending {
                entryFindings.append((.neverPlayed, "Clip has not been played yet"))
            }

            if !entryFindings.isEmpty {
                flaggedLocations.insert(entry.location)
                for (kind, detail) in entryFindings {
                    counts[kind, default: 0] += 1
                    findings.append(
                        ReviewAuditFinding(
                            location: entry.location,
                            playlistTitle: entry.playlistTitle,
                            episodeTitle: clip.source.episodeTitle,
                            clipTitle: clip.title,
                            clipDuration: duration,
                            kind: kind,
                            detail: detail
                        )
                    )
                }
            }
        }

        let sortedFindings = findings.sorted { left, right in
            if left.severity != right.severity {
                return left.severity == .warning
            }
            if left.kind != right.kind {
                return left.kind.rawValue < right.kind.rawValue
            }
            let titleOrder = left.clipTitle.localizedStandardCompare(right.clipTitle)
            if titleOrder != .orderedSame { return titleOrder == .orderedAscending }
            return left.id < right.id
        }

        let total = scope.count
        let flagged = flaggedLocations.count
        let healthy = max(0, total - flagged)
        let score = total == 0 ? 100 : Int((Double(healthy) / Double(total) * 100).rounded())
        let warnings = sortedFindings.filter { $0.severity == .warning }.count
        let suggestions = sortedFindings.count - warnings
        let summaries = ReviewAuditIssueKind.allCases.map { kind in
            ReviewAuditKindSummary(kind: kind, count: counts[kind, default: 0])
        }

        return ReviewAuditReport(
            totalClips: total,
            healthyClips: healthy,
            flaggedClips: flagged,
            warningCount: warnings,
            suggestionCount: suggestions,
            healthScore: score,
            summaries: summaries,
            findings: sortedFindings
        )
    }

    @discardableResult
    mutating func applyAuditDefaultImpact(
        _ impact: Int,
        to locations: Set<ReviewAnnotationLocation>
    ) throws -> Int {
        guard (1...5).contains(impact) else {
            throw ReviewReplayError.invalid("Choose an impact rating from 1 to 5")
        }
        guard !locations.isEmpty else {
            throw ReviewReplayError.invalid("No clips are available to update")
        }
        var next = self
        var found = Set<ReviewAnnotationLocation>()
        var updated = 0
        for p in next.playlists.indices {
            for c in next.playlists[p].clips.indices {
                let clip = next.playlists[p].clips[c]
                let location = ReviewAnnotationLocation(playlistID: next.playlists[p].id, clipID: clip.id)
                guard locations.contains(location) else { continue }
                found.insert(location)
                if clip.impact == nil {
                    next.playlists[p].clips[c].impact = impact
                    updated += 1
                }
            }
        }
        guard found == locations else {
            throw ReviewReplayError.invalid("Some flagged clips are no longer in your review playlists")
        }
        try next.validate()
        self = next
        return updated
    }

    @discardableResult
    mutating func applyAuditTriageTag(
        _ tag: String,
        to locations: Set<ReviewAnnotationLocation>
    ) throws -> Int {
        let normalized = try ReviewClipTags.normalize(tag)
        return try editClipTags(.add([normalized]), at: locations)
    }

    @discardableResult
    mutating func createAuditCleanupPlaylist(
        title: String,
        from findings: [ReviewAuditFinding],
        at date: Date
    ) throws -> UUID {
        guard !findings.isEmpty else {
            throw ReviewReplayError.invalid("There are no matching audit findings to add to a playlist")
        }
        var seen = Set<ReviewAnnotationLocation>()
        var ordered: [ReviewAnnotationLocation] = []
        for finding in findings where seen.insert(finding.location).inserted {
            ordered.append(finding.location)
        }
        return try createNotesPlaylist(
            title: title,
            locations: seen,
            at: date,
            ordered: ordered
        )
    }
}
