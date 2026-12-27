import Foundation
import AudioPlayerCore

@MainActor
public final class ReviewNoteTemplatesModel: ObservableObject {
    public let replay: ReviewReplayModel
    public weak var library: ReviewNotesLibraryModel?

    @Published public var selectedTemplateID: UUID?
    @Published public var isEditing = false
    @Published public var editingTemplateID: UUID?
    @Published public var draftName = ""
    @Published public var draftTarget: ReviewNoteTemplateTarget = .notesAndCue
    @Published public var draftNotesBody = ""
    @Published public var draftCueBody = ""
    @Published public var draftTagsInput = ""
    @Published public var applyMode: ReviewNoteTemplateApplyMode = .append
    @Published public var includeDefaultTags = true
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?

    public init(replay: ReviewReplayModel, library: ReviewNotesLibraryModel? = nil) {
        self.replay = replay
        self.library = library
        self.selectedTemplateID = replay.saved.savedNoteTemplates.first?.id
    }

    public var templates: [ReviewNoteTemplate] {
        replay.saved.savedNoteTemplates
    }

    public var selectedTemplate: ReviewNoteTemplate? {
        guard let selectedTemplateID else { return templates.first }
        return templates.first(where: { $0.id == selectedTemplateID }) ?? templates.first
    }

    public var canModify: Bool {
        !replay.loadFailed && replay.canEdit && replay.annotationDraft == nil
    }

    public var targetEntries: [ReviewNotesLibraryEntry] {
        library?.actionEntries ?? replay.saved.notesLibraryEntries()
    }

    public var applyPreview: ReviewNoteTemplateApplyPreview? {
        guard let template = selectedTemplate, !targetEntries.isEmpty else { return nil }
        return try? replay.saved.previewNoteTemplate(
            template.id,
            entries: targetEntries,
            mode: applyMode,
            includeDefaultTags: includeDefaultTags
        )
    }

    public func startNewTemplate() {
        editingTemplateID = nil
        draftName = ""
        draftTarget = .notesAndCue
        draftNotesBody = ""
        draftCueBody = ""
        draftTagsInput = ""
        isEditing = true
        errorText = nil
    }

    public func startEditing(_ template: ReviewNoteTemplate) {
        editingTemplateID = template.id
        draftName = template.name
        draftTarget = template.target
        draftNotesBody = template.notesBody
        draftCueBody = template.cueBody
        draftTagsInput = template.templateTags.joined(separator: ", ")
        isEditing = true
        errorText = nil
    }

    public func cancelEditing() {
        isEditing = false
        editingTemplateID = nil
        errorText = nil
    }

    @discardableResult
    public func saveDraft() -> Bool {
        guard canModify else {
            errorText = replay.loadFailed
                ? "Recover the saved review playlists before saving a template"
                : "Save or cancel your current edits before saving a template"
            return false
        }
        let parsedTags: [String]?
        let trimmedTags = draftTagsInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedTags.isEmpty {
            parsedTags = nil
        } else {
            do {
                parsedTags = try ReviewClipTags.parse(trimmedTags)
            } catch {
                errorText = error.localizedDescription
                return false
            }
        }

        let now = replay.now
        let existing = editingTemplateID.flatMap { id in templates.first(where: { $0.id == id }) }
        if editingTemplateID != nil && existing == nil {
            statusText = nil
            errorText = "This note template no longer exists. Cancel editing or create a new template."
            return false
        }
        let template = ReviewNoteTemplate(
            id: existing?.id ?? UUID(),
            name: draftName,
            notesBody: draftNotesBody,
            cueBody: draftCueBody,
            defaultTags: parsedTags,
            target: draftTarget,
            createdAt: existing?.createdAt ?? now,
            updatedAt: now
        )

        let success = replay.changeNotesLibrary(existing == nil ? "Created note template" : "Updated note template") { state in
            try state.saveNoteTemplate(template)
        }
        guard success else {
            errorText = replay.errorText ?? "Could not save note template"
            return false
        }
        selectedTemplateID = template.id
        isEditing = false
        editingTemplateID = nil
        errorText = nil
        statusText = existing == nil ? "Saved template \"\(template.name)\"" : "Updated template \"\(template.name)\""
        return true
    }

    @discardableResult
    public func deleteTemplate(_ template: ReviewNoteTemplate) -> Bool {
        guard canModify else {
            errorText = "Save or cancel your current edits before deleting a template"
            return false
        }
        let success = replay.changeNotesLibrary("Deleted note template") { state in
            try state.deleteNoteTemplate(template.id)
        }
        guard success else {
            errorText = replay.errorText ?? "Could not delete note template"
            return false
        }
        if selectedTemplateID == template.id {
            selectedTemplateID = templates.first?.id
        }
        if editingTemplateID == template.id {
            isEditing = false
            editingTemplateID = nil
        }
        errorText = nil
        statusText = "Deleted template \"\(template.name)\""
        return true
    }

    @discardableResult
    public func moveTemplate(_ template: ReviewNoteTemplate, offset: Int) -> Bool {
        guard canModify else { return false }
        let success = replay.changeNotesLibrary("Reordered note templates") { state in
            try state.moveNoteTemplate(template.id, offset: offset)
        }
        if !success {
            errorText = replay.errorText ?? "Could not reorder note templates"
        } else {
            errorText = nil
        }
        return success
    }

    @discardableResult
    public func installPresets() -> Int {
        guard canModify else {
            errorText = "Save or cancel your current edits before adding starter templates"
            return 0
        }
        var added = 0
        let now = replay.now
        let success = replay.changeNotesLibrary("Installed starter note templates") { state in
            added = try state.installBuiltInNoteTemplates(at: now)
        }
        guard success else {
            errorText = replay.errorText ?? "Could not install starter templates"
            return 0
        }
        if selectedTemplateID == nil {
            selectedTemplateID = templates.first?.id
        }
        errorText = nil
        statusText = added == 0
            ? "All starter templates are already installed"
            : "Added \(added) starter \(added == 1 ? "template" : "templates")"
        return added
    }

    @discardableResult
    public func applySelectedTemplate() -> Bool {
        guard canModify else {
            errorText = replay.loadFailed
                ? "Recover the saved review playlists before applying a template"
                : "Save or cancel your current edits before applying a template"
            return false
        }
        guard let template = selectedTemplate else {
            errorText = "Choose a note template to apply"
            return false
        }
        let entries = targetEntries
        let mode = applyMode
        let includeTags = includeDefaultTags
        let now = replay.now
        var result: ReviewNoteTemplateApplyResult?
        let success = replay.changeNotesLibrary("Applied note template \"\(template.name)\"") { state in
            result = try state.applyNoteTemplate(
                template.id,
                entries: entries,
                mode: mode,
                includeDefaultTags: includeTags,
                at: now
            )
        }
        guard success, let outcome = result else {
            errorText = replay.errorText ?? "Could not apply template \"\(template.name)\""
            return false
        }
        errorText = nil
        statusText = "Applied \"\(template.name)\" (\(outcome.updatedClips) clips, \(outcome.updatedCues) cues, \(outcome.taggedClips) tagged)"
        return true
    }

    public func dismissError() {
        errorText = nil
    }
}
