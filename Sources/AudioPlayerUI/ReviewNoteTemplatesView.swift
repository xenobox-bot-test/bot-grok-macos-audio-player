import SwiftUI
import AudioPlayerCore

struct ReviewNoteTemplatesView: View {
    @ObservedObject var replay: ReviewReplayModel
    @ObservedObject var library: ReviewNotesLibraryModel
    @StateObject private var model: ReviewNoteTemplatesModel
    let onClose: () -> Void

    init(replay: ReviewReplayModel, library: ReviewNotesLibraryModel, onClose: @escaping () -> Void) {
        self.replay = replay
        self.library = library
        self.onClose = onClose
        _model = StateObject(wrappedValue: ReviewNoteTemplatesModel(replay: replay, library: library))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Review Note Templates", systemImage: "doc.text.below.ecg")
                        .font(.title3.bold())
                    Text("Save reusable clip note and memory cue formats with placeholders like {{episode}}, {{show}}, {{title}}, and {{timestamp}}.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                if !replay.undoStack.isEmpty {
                    Button("Undo") { _ = replay.undo() }
                        .disabled(!model.canModify)
                }
                Button("Done") { onClose() }
            }

            if let error = model.errorText {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                    Spacer()
                    Button("Dismiss") { model.dismissError() }
                }
                .font(.callout)
            }

            if let status = model.statusText {
                Text(status)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .accessibilityIdentifier("reviewNoteTemplatesStatus")
            }

            HStack(alignment: .top, spacing: 12) {
                sidebar.frame(width: 240)
                Divider()
                if model.isEditing {
                    editorPanel
                } else {
                    applyPanel
                }
            }
        }
        .padding(16)
        .frame(minWidth: 760, minHeight: 540)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button("New Template") { model.startNewTemplate() }
                    .disabled(!model.canModify)
                    .accessibilityIdentifier("reviewNoteTemplatesNewButton")
                Button("Presets") { _ = model.installPresets() }
                    .disabled(!model.canModify)
                    .accessibilityIdentifier("reviewNoteTemplatesPresetsButton")
            }
            .controlSize(.small)

            if model.templates.isEmpty {
                VStack(spacing: 8) {
                    Text("No saved templates yet.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Button("Install Starter Templates") {
                        _ = model.installPresets()
                    }
                    .disabled(!model.canModify)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(model.templates.enumerated()), id: \.element.id) { index, template in
                            let isSelected = model.selectedTemplate?.id == template.id && !model.isEditing
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(template.name).font(.subheadline.bold())
                                    Spacer()
                                    Button {
                                        _ = model.moveTemplate(template, offset: -1)
                                    } label: {
                                        Image(systemName: "chevron.up")
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(index == 0 || !model.canModify)
                                    Button {
                                        _ = model.moveTemplate(template, offset: 1)
                                    } label: {
                                        Image(systemName: "chevron.down")
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(index == model.templates.count - 1 || !model.canModify)
                                }
                                Text(template.target.rawValue)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                HStack(spacing: 8) {
                                    Button("Edit") { model.startEditing(template) }
                                        .disabled(!model.canModify)
                                    Button("Delete", role: .destructive) {
                                        _ = model.deleteTemplate(template)
                                    }
                                    .disabled(!model.canModify)
                                }
                                .font(.caption)
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(isSelected ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.05))
                            .cornerRadius(6)
                            .onTapGesture {
                                model.selectedTemplateID = template.id
                                model.isEditing = false
                            }
                        }
                    }
                }
            }
        }
    }

    private var editorPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.editingTemplateID == nil ? "New Note Template" : "Edit Note Template")
                .font(.headline)

            TextField("Template name", text: $model.draftName)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("reviewNoteTemplateNameField")

            Picker("Applies To", selection: $model.draftTarget) {
                ForEach(ReviewNoteTemplateTarget.allCases) { target in
                    Text(target.rawValue).tag(target)
                }
            }
            .pickerStyle(.segmented)

            if model.draftTarget == .notesOnly || model.draftTarget == .notesAndCue {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Clip Notes Body").font(.caption.bold())
                    TextEditor(text: $model.draftNotesBody)
                        .font(.body)
                        .frame(minHeight: 110)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
                }
            }

            if model.draftTarget == .cueOnly || model.draftTarget == .notesAndCue {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Memory Cue (max 160 characters)").font(.caption.bold())
                    TextField("Memory cue prompt", text: $model.draftCueBody)
                        .textFieldStyle(.roundedBorder)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Default Tags (comma-separated, optional)").font(.caption.bold())
                TextField("takeaway, action", text: $model.draftTagsInput)
                    .textFieldStyle(.roundedBorder)
            }

            Spacer()

            HStack {
                Spacer()
                Button("Cancel") { model.cancelEditing() }
                Button("Save Template") { _ = model.saveDraft() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canModify)
                    .accessibilityIdentifier("reviewNoteTemplateSaveButton")
            }
        }
    }

    private var applyPanel: some View {
        let preview = model.applyPreview
        return VStack(alignment: .leading, spacing: 10) {
            if let template = model.selectedTemplate {
                HStack {
                    Text("Apply \"\(template.name)\"").font(.headline)
                    Spacer()
                    Text("\(model.targetEntries.count) target \(model.targetEntries.count == 1 ? "clip" : "clips")")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                HStack(spacing: 12) {
                    Picker("Mode", selection: $model.applyMode) {
                        ForEach(ReviewNoteTemplateApplyMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .frame(width: 240)

                    Toggle("Add Default Tags", isOn: $model.includeDefaultTags)
                }
                .controlSize(.small)

                if let preview {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(preview.changedCount) will update, \(preview.unchangedCount) unchanged")
                            .font(.subheadline.bold())
                        if preview.skippedTagLimitCount > 0 {
                            Text("\(preview.skippedTagLimitCount) tags skipped due to the 20-tag limit.")
                                .font(.caption)
                                .foregroundColor(.orange)
                        }
                    }

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(preview.items) { item in
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(item.clipTitle).font(.subheadline.bold())
                                        Text(item.playlistTitle).font(.caption).foregroundColor(.secondary)
                                        Spacer()
                                        Text(item.willChange ? "Will Update" : "Unchanged")
                                            .font(.caption2.bold())
                                            .foregroundColor(item.willChange ? .accentColor : .secondary)
                                    }
                                    if item.notesAfter != item.notesBefore {
                                        Text(item.notesAfter)
                                            .font(.caption)
                                            .lineLimit(2)
                                    }
                                    if item.cueAfter != item.cueBefore {
                                        Text("Cue: \(item.cueAfter)")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                    if !item.addedTags.isEmpty {
                                        Text("Add tags: " + item.addedTags.map { "#\($0)" }.joined(separator: " "))
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                }
                                .padding(6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.secondary.opacity(0.05))
                                .cornerRadius(6)
                            }
                        }
                    }

                    HStack {
                        Spacer()
                        Button("Apply to \(preview.changedCount) \(preview.changedCount == 1 ? "Clip" : "Clips")") {
                            _ = model.applySelectedTemplate()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!model.canModify || preview.changedCount == 0)
                        .accessibilityIdentifier("reviewNoteTemplatesApplyButton")
                    }
                } else {
                    Text("No clips are currently visible in the Review Notes Library.")
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                Text("Create or install a starter template to format clip notes and memory cues consistently.")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}
