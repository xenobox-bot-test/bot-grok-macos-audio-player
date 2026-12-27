import Foundation
import AudioPlayerCore

@MainActor
public final class ReviewAutoTagRulesModel: ObservableObject {
    public let replay: ReviewReplayModel
    public weak var library: ReviewNotesLibraryModel?

    @Published public var selectedRuleID: UUID?
    @Published public var scopeToActionEntries = true
    @Published public var applySelectedRuleOnly = false
    @Published public var isEditing = false
    @Published public var editingRuleID: UUID?
    @Published public var draftName = ""
    @Published public var draftIsEnabled = true
    @Published public var draftField: ReviewAutoTagField = .anyText
    @Published public var draftMatchMode: ReviewAutoTagMatchMode = .containsAny
    @Published public var draftKeywordsInput = ""
    @Published public var draftUseMinimumImpact = false
    @Published public var draftMinimumImpact = 4
    @Published public var draftTagsInput = ""
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?

    public init(replay: ReviewReplayModel, library: ReviewNotesLibraryModel? = nil) {
        self.replay = replay
        self.library = library
        self.selectedRuleID = replay.saved.savedAutoTagRules.first?.id
    }

    public var rules: [ReviewAutoTagRule] {
        replay.saved.savedAutoTagRules
    }

    public var selectedRule: ReviewAutoTagRule? {
        guard let selectedRuleID else { return rules.first }
        return rules.first(where: { $0.id == selectedRuleID }) ?? rules.first
    }

    public var canModify: Bool {
        !replay.loadFailed && replay.canEdit && replay.annotationDraft == nil
    }

    public var targetEntries: [ReviewNotesLibraryEntry] {
        if scopeToActionEntries, let library {
            return library.actionEntries
        }
        return replay.saved.notesLibraryEntries()
    }

    public var preview: ReviewAutoTagPreview? {
        let ruleID = applySelectedRuleOnly ? selectedRule?.id : nil
        return try? replay.saved.previewAutoTagRules(entries: targetEntries, ruleID: ruleID)
    }

    public func startNewRule() {
        editingRuleID = nil
        draftName = ""
        draftIsEnabled = true
        draftField = .anyText
        draftMatchMode = .containsAny
        draftKeywordsInput = ""
        draftUseMinimumImpact = false
        draftMinimumImpact = 4
        draftTagsInput = ""
        isEditing = true
        errorText = nil
    }

    public func startEditing(_ rule: ReviewAutoTagRule) {
        editingRuleID = rule.id
        selectedRuleID = rule.id
        draftName = rule.name
        draftIsEnabled = rule.isEnabled
        draftField = rule.field
        draftMatchMode = rule.matchMode
        draftKeywordsInput = rule.keywords.joined(separator: ", ")
        draftUseMinimumImpact = rule.minimumImpact != nil
        draftMinimumImpact = rule.minimumImpact ?? 4
        draftTagsInput = rule.tagsToApply.joined(separator: ", ")
        isEditing = true
        errorText = nil
    }

    public func cancelEditing() {
        isEditing = false
        editingRuleID = nil
        errorText = nil
    }

    @discardableResult
    public func saveDraft() -> Bool {
        guard canModify else {
            errorText = replay.loadFailed
                ? "Recover the saved review playlists before saving an auto-tag rule"
                : "Save or cancel your current edits before saving an auto-tag rule"
            return false
        }
        let parsedKeywords: [String]
        let parsedTags: [String]
        do {
            parsedKeywords = try ReviewAutoTagRule.parseKeywords(draftKeywordsInput)
            parsedTags = try ReviewClipTags.parse(draftTagsInput)
        } catch {
            errorText = error.localizedDescription
            return false
        }

        let now = replay.now
        let existing = editingRuleID.flatMap { id in rules.first(where: { $0.id == id }) }
        if editingRuleID != nil && existing == nil {
            statusText = nil
            errorText = "This auto-tag rule no longer exists. Cancel editing or create a new rule."
            return false
        }
        let rule = ReviewAutoTagRule(
            id: existing?.id ?? UUID(),
            name: draftName,
            isEnabled: draftIsEnabled,
            field: draftField,
            matchMode: draftMatchMode,
            keywords: parsedKeywords,
            minimumImpact: draftUseMinimumImpact ? draftMinimumImpact : nil,
            tagsToApply: parsedTags,
            createdAt: existing?.createdAt ?? now,
            updatedAt: now
        )
        let success = replay.changeNotesLibrary(existing == nil ? "Created auto-tag rule" : "Updated auto-tag rule") { state in
            try state.saveAutoTagRule(rule)
        }
        guard success else {
            errorText = replay.errorText ?? "Could not save auto-tag rule"
            return false
        }
        selectedRuleID = rule.id
        isEditing = false
        editingRuleID = nil
        errorText = nil
        statusText = existing == nil ? "Saved rule \"\(rule.name)\"" : "Updated rule \"\(rule.name)\""
        return true
    }

    @discardableResult
    public func deleteRule(_ rule: ReviewAutoTagRule) -> Bool {
        guard canModify else {
            errorText = "Save or cancel your current edits before deleting an auto-tag rule"
            return false
        }
        let success = replay.changeNotesLibrary("Deleted auto-tag rule") { state in
            try state.deleteAutoTagRule(rule.id)
        }
        guard success else {
            errorText = replay.errorText ?? "Could not delete auto-tag rule"
            return false
        }
        if selectedRuleID == rule.id {
            selectedRuleID = rules.first?.id
        }
        if editingRuleID == rule.id {
            isEditing = false
            editingRuleID = nil
        }
        errorText = nil
        statusText = "Deleted rule \"\(rule.name)\""
        return true
    }

    @discardableResult
    public func toggleRule(_ rule: ReviewAutoTagRule) -> Bool {
        guard canModify else {
            errorText = "Save or cancel your current edits before changing an auto-tag rule"
            return false
        }
        let now = replay.now
        let nextEnabled = !rule.isEnabled
        let success = replay.changeNotesLibrary(nextEnabled ? "Enabled auto-tag rule" : "Disabled auto-tag rule") { state in
            try state.toggleAutoTagRule(rule.id, isEnabled: nextEnabled, at: now)
        }
        guard success else {
            errorText = replay.errorText ?? "Could not update auto-tag rule"
            return false
        }
        errorText = nil
        statusText = nextEnabled ? "Enabled \"\(rule.name)\"" : "Disabled \"\(rule.name)\""
        return true
    }

    @discardableResult
    public func moveRule(_ rule: ReviewAutoTagRule, offset: Int) -> Bool {
        guard canModify else { return false }
        let success = replay.changeNotesLibrary("Reordered auto-tag rules") { state in
            try state.moveAutoTagRule(rule.id, offset: offset)
        }
        if !success {
            errorText = replay.errorText ?? "Could not reorder auto-tag rules"
        } else {
            errorText = nil
        }
        return success
    }

    @discardableResult
    public func installPresets() -> Int {
        guard canModify else {
            errorText = "Save or cancel your current edits before installing starter rules"
            return 0
        }
        var added = 0
        let now = replay.now
        let success = replay.changeNotesLibrary("Installed starter auto-tag rules") { state in
            added = try state.installBuiltInAutoTagRules(at: now)
        }
        guard success else {
            errorText = replay.errorText ?? "Could not install starter rules"
            return 0
        }
        if selectedRuleID == nil {
            selectedRuleID = rules.first?.id
        }
        errorText = nil
        statusText = added == 0
            ? "All starter auto-tag rules are already installed"
            : "Added \(added) starter auto-tag \(added == 1 ? "rule" : "rules")"
        return added
    }

    @discardableResult
    public func applyRules() -> Bool {
        guard canModify else {
            errorText = replay.loadFailed
                ? "Recover the saved review playlists before running auto-tag rules"
                : "Save or cancel your current edits before running auto-tag rules"
            return false
        }
        let entries = targetEntries
        let ruleID = applySelectedRuleOnly ? selectedRule?.id : nil
        var result: ReviewAutoTagApplyResult?
        let success = replay.changeNotesLibrary("Applied auto-tag rules") { state in
            result = try state.applyAutoTagRules(entries: entries, ruleID: ruleID)
        }
        guard success, let outcome = result else {
            errorText = replay.errorText ?? "No clips matched the selected auto-tag rules"
            return false
        }
        errorText = nil
        var summary = "Tagged \(outcome.updatedClips) \(outcome.updatedClips == 1 ? "clip" : "clips") with \(outcome.addedTags) new \(outcome.addedTags == 1 ? "tag" : "tags")"
        if outcome.skippedDueToLimit > 0 {
            summary += " (\(outcome.skippedDueToLimit) skipped at the 20-tag clip limit)"
        }
        statusText = summary
        return true
    }

    public func dismissError() {
        errorText = nil
    }
}
