import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

struct ReviewStudyDigestView: View {
    @ObservedObject var replay: ReviewReplayModel
    @StateObject private var model: ReviewStudyDigestModel
    let onClose: () -> Void

    init(replay: ReviewReplayModel, library: ReviewNotesLibraryModel, onClose: @escaping () -> Void) {
        self.replay = replay
        self.onClose = onClose
        _model = StateObject(wrappedValue: ReviewStudyDigestModel(replay: replay, library: library))
    }

    var body: some View {
        let preview = model.previewDocument
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Label("Study Digest Generator", systemImage: "doc.richtext")
                        .font(.title3.bold())
                    Text("Compile review clips into a formatted Markdown, Plain Text, or HTML study sheet.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("Add Starter Profiles") {
                    _ = model.installPresets()
                }
                .disabled(!model.canModify)
                Button("Done") { onClose() }
            }

            if let error = model.errorText {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundColor(.red)
                    Spacer()
                    Button("Dismiss") { model.dismissError() }
                }
                .font(.caption)
            }
            if let status = model.statusText {
                Text(status)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .accessibilityIdentifier("reviewStudyDigestStatus")
            }

            HSplitView {
                controlsColumn
                    .frame(minWidth: 270, idealWidth: 300, maxWidth: 340)
                previewColumn(preview)
                    .frame(minWidth: 420)
            }
        }
        .padding()
        .frame(minWidth: 780, minHeight: 580)
    }

    private var controlsColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Saved Profiles").font(.headline)
                        Spacer()
                        Button("New") { model.startNewProfile() }
                            .disabled(!model.canModify)
                    }
                    if model.profiles.isEmpty {
                        Text("No saved profiles yet. Add starter profiles or save your current options.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(model.profiles) { profile in
                            HStack {
                                Button {
                                    model.selectProfile(profile)
                                } label: {
                                    HStack {
                                        Image(systemName: model.selectedProfile?.id == profile.id ? "checkmark.circle.fill" : "circle")
                                        Text(profile.name).lineLimit(1)
                                    }
                                }
                                .buttonStyle(.plain)
                                Spacer()
                                Button("Edit") { model.startEditing(profile) }
                                    .disabled(!model.canModify)
                                Button(role: .destructive) {
                                    _ = model.deleteProfile(profile)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                                .disabled(!model.canModify)
                            }
                            .font(.callout)
                        }
                    }
                }

                if model.isEditing {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.editingProfileID == nil ? "New Profile Name" : "Rename Profile")
                            .font(.caption.bold())
                        TextField("Profile name", text: $model.draftName)
                            .textFieldStyle(.roundedBorder)
                        HStack {
                            Button("Cancel") { model.cancelEditing() }
                            Spacer()
                            Button("Save Profile") { _ = model.saveDraft() }
                                .buttonStyle(.borderedProminent)
                                .disabled(!model.canModify)
                        }
                    }
                    .padding(8)
                    .background(Color.secondary.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("Digest Options").font(.headline)
                    TextField("Digest Title", text: $model.digestTitle)
                        .textFieldStyle(.roundedBorder)
                    Toggle("Current Selection / Filtered Results Only", isOn: $model.scopeToActionEntries)
                        .toggleStyle(.checkbox)
                    Picker("Format", selection: $model.draftFormat) {
                        ForEach(ReviewDigestFormat.allCases) { format in
                            Text(format.rawValue).tag(format)
                        }
                    }
                    Picker("Group", selection: $model.draftGrouping) {
                        ForEach(ReviewDigestGrouping.allCases) { grouping in
                            Text(grouping.rawValue).tag(grouping)
                        }
                    }
                    Toggle("Clip Notes", isOn: $model.includeNotes)
                    Toggle("Memory Cues", isOn: $model.includeMemoryCues)
                    Toggle("Tags", isOn: $model.includeTags)
                    Toggle("Timestamps", isOn: $model.includeTimestamps)
                    Toggle("Impact Ratings", isOn: $model.includeImpact)
                    Toggle("Summary Header", isOn: $model.includeSummaryHeader)
                    Toggle("Table of Contents", isOn: $model.includeTableOfContents)
                }
                .controlSize(.small)
            }
            .padding(.trailing, 8)
        }
    }

    private func previewColumn(_ preview: ReviewDigestDocument?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if let preview {
                    Text("\(preview.clipCount) clips | \(preview.sections.count) sections | \(preview.content.count) chars")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    Text("No clips available for preview")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("Copy") {
                    _ = model.copyToClipboard()
                }
                .disabled(preview == nil)
                Button("Export File...") {
                    exportFile(preview)
                }
                .buttonStyle(.borderedProminent)
                .disabled(preview == nil)
            }
            if let preview {
                ScrollView {
                    Text(preview.content)
                        .font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(10)
                }
                .background(Color.secondary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text("Add or select clips to preview your study digest.")
                        .font(.callout)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.leading, 8)
    }

    private func exportFile(_ preview: ReviewDigestDocument?) {
        guard let preview else { return }
        let panel = NSSavePanel()
        let ext = preview.format.fileExtension
        panel.allowedContentTypes = [UTType(filenameExtension: ext) ?? .plainText]
        panel.nameFieldStringValue = preview.suggestedFilename
        if panel.runModal() == .OK, let url = panel.url {
            _ = model.export(to: url)
        }
    }
}
