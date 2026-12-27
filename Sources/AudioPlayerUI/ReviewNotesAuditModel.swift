import Foundation
import AudioPlayerCore

@MainActor
public final class ReviewNotesAuditModel: ObservableObject {
    public let replay: ReviewReplayModel
    public weak var library: ReviewNotesLibraryModel?

    @Published public var selectedKind: ReviewAuditIssueKind?
    @Published public var scopeToFilteredResults = false
    @Published public var minimumClipSeconds: Int
    @Published public var maximumClipSeconds: Int
    @Published public var disabledKinds: Set<ReviewAuditIssueKind>
    @Published public var defaultImpact = 3
    @Published public var triageTagInput = "needs-review"
    @Published public var cleanupPlaylistTitle = "Audit Cleanup"
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?

    public init(replay: ReviewReplayModel, library: ReviewNotesLibraryModel? = nil) {
        self.replay = replay
        self.library = library
        let prefs = replay.saved.effectiveAuditPreferences
        self.minimumClipSeconds = prefs.minimumClipSeconds
        self.maximumClipSeconds = prefs.maximumClipSeconds
        self.disabledKinds = Set(prefs.disabledKinds)
    }

    public var canModify: Bool {
        !replay.loadFailed && replay.canEdit && replay.annotationDraft == nil
    }

    public var draftPreferences: ReviewAuditPreferences {
        ReviewAuditPreferences(
            minimumClipSeconds: minimumClipSeconds,
            maximumClipSeconds: maximumClipSeconds,
            disabledKinds: ReviewAuditIssueKind.allCases.filter { disabledKinds.contains($0) }
        )
    }

    public var hasUnsavedPreferenceChanges: Bool {
        draftPreferences != replay.saved.effectiveAuditPreferences
    }

    public var report: ReviewAuditReport {
        let entries = scopeToFilteredResults ? library?.results : nil
        return replay.saved.auditReport(preferences: draftPreferences, entries: entries)
    }

    public var filteredFindings: [ReviewAuditFinding] {
        guard let selectedKind else { return report.findings }
        return report.findings.filter { $0.kind == selectedKind }
    }

    public var filteredLocations: Set<ReviewAnnotationLocation> {
        Set(filteredFindings.map(\.location))
    }

    public func toggleKindEnabled(_ kind: ReviewAuditIssueKind) {
        if disabledKinds.contains(kind) {
            disabledKinds.remove(kind)
        } else {
            disabledKinds.insert(kind)
            if selectedKind == kind {
                selectedKind = nil
            }
        }
    }

    @discardableResult
    public func savePreferences() -> Bool {
        guard canModify else {
            errorText = replay.loadFailed
                ? "Recover the saved review playlists before saving audit settings"
                : "Save or cancel your current edits before saving audit settings"
            return false
        }
        let prefs = draftPreferences
        let success = replay.changeNotesLibrary("Updated audit preferences") { state in
            try state.saveAuditPreferences(prefs)
        }
        guard success else {
            errorText = replay.errorText ?? "Could not save audit preferences"
            return false
        }
        errorText = nil
        statusText = "Saved audit thresholds (\(prefs.minimumClipSeconds)s to \(prefs.maximumClipSeconds)s)"
        return true
    }

    @discardableResult
    public func resetPreferences() -> Bool {
        let defaults = ReviewAuditPreferences()
        minimumClipSeconds = defaults.minimumClipSeconds
        maximumClipSeconds = defaults.maximumClipSeconds
        disabledKinds = Set(defaults.disabledKinds)
        return savePreferences()
    }

    public func selectFindingsInLibrary() {
        guard let library else { return }
        let locations = filteredLocations
        guard !locations.isEmpty else {
            errorText = "There are no matching flagged clips to select"
            return
        }
        library.selection = locations
        errorText = nil
        statusText = "Selected \(locations.count) flagged \(locations.count == 1 ? "clip" : "clips") in the library"
    }

    @discardableResult
    public func applyDefaultImpactToUnrated() -> Bool {
        guard canModify else {
            errorText = replay.loadFailed
                ? "Recover the saved review playlists before updating impact ratings"
                : "Save or cancel your current edits before updating impact ratings"
            return false
        }
        let unratedLocations = Set(
            filteredFindings
                .filter { $0.kind == .unratedImpact }
                .map(\.location)
        )
        let targetLocations = unratedLocations.isEmpty ? filteredLocations : unratedLocations
        guard !targetLocations.isEmpty else {
            errorText = "There are no flagged clips to rate"
            return false
        }
        let rating = defaultImpact
        var updated = 0
        let success = replay.changeNotesLibrary("Assigned default impact rating") { state in
            updated = try state.applyAuditDefaultImpact(rating, to: targetLocations)
        }
        guard success else {
            errorText = replay.errorText ?? "Could not update impact ratings"
            return false
        }
        errorText = nil
        statusText = updated == 0
            ? "All matching clips already have an impact rating"
            : "Set impact \(rating) on \(updated) unrated \(updated == 1 ? "clip" : "clips")"
        return true
    }

    @discardableResult
    public func applyTriageTagToFiltered() -> Bool {
        guard canModify else {
            errorText = replay.loadFailed
                ? "Recover the saved review playlists before tagging flagged clips"
                : "Save or cancel your current edits before tagging flagged clips"
            return false
        }
        let locations = filteredLocations
        guard !locations.isEmpty else {
            errorText = "There are no matching flagged clips to tag"
            return false
        }
        let tag = triageTagInput
        var updated = 0
        let success = replay.changeNotesLibrary("Tagged flagged clips for triage") { state in
            updated = try state.applyAuditTriageTag(tag, to: locations)
        }
        guard success else {
            errorText = replay.errorText ?? "Could not tag flagged clips"
            return false
        }
        let displayTag = (try? ReviewClipTags.normalize(tag)) ?? tag
        errorText = nil
        statusText = updated == 0
            ? "All matching clips already have #\(displayTag)"
            : "Added #\(displayTag) to \(updated) \(updated == 1 ? "clip" : "clips")"
        return true
    }

    @discardableResult
    public func createCleanupPlaylist() -> Bool {
        guard canModify else {
            errorText = replay.loadFailed
                ? "Recover the saved review playlists before creating a cleanup playlist"
                : "Save or cancel your current edits before creating a cleanup playlist"
            return false
        }
        let findings = filteredFindings
        guard !findings.isEmpty else {
            errorText = "There are no matching audit findings to put into a playlist"
            return false
        }
        let title = cleanupPlaylistTitle
        let now = replay.now
        let success = replay.changeNotesLibrary("Created audit cleanup playlist") { state in
            _ = try state.createAuditCleanupPlaylist(title: title, from: findings, at: now)
        }
        guard success else {
            errorText = replay.errorText ?? "Could not create cleanup playlist"
            return false
        }
        let uniqueCount = Set(findings.map(\.location)).count
        errorText = nil
        statusText = "Created playlist \"\(title.trimmingCharacters(in: .whitespacesAndNewlines))\" with \(uniqueCount) \(uniqueCount == 1 ? "clip" : "clips")"
        return true
    }

    public func dismissError() {
        errorText = nil
    }
}
