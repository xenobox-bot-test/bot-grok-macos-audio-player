import SwiftUI
import AudioPlayerCore

struct ReviewAutoTagRulesView: View {
    @ObservedObject var replay: ReviewReplayModel
    @StateObject private var model: ReviewAutoTagRulesModel
    let onClose: () -> Void

    init(replay: ReviewReplayModel, library: ReviewNotesLibraryModel, onClose: @escaping () -> Void) {
        self.replay = replay
        self.onClose = onClose
        _model = StateObject(wrappedValue: ReviewAutoTagRulesModel(replay: replay, library: library))
    }

    var body: some View {
        let preview = model.preview
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Label("Auto-Tagging Rules", systemImage: "wand.and.stars")
                        .font(.title3.bold())
                    Text("Automatically tag review clips based on keywords, fields, and impact rating.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("Add Starter Rules") {
                    _ = model.installPresets()
                }
                .disabled(!model.canModify)
                Button("New Rule") {
                    model.startNewRule()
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
                    .accessibilityIdentifier("reviewAutoTagRulesStatus")
            }

            if model.isEditing {
                editorPanel
            }

            HSplitView {
                rulesColumn
                    .frame(minWidth: 280, idealWidth: 320, maxWidth: 360)
                previewColumn(preview)
                    .frame(minWidth: 400)
            }
        }
        .padding()
        .frame(minWidth: 780, minHeight: 580)
    }

    private var editorPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.editingRuleID == nil ? "Create Auto-Tag Rule" : "Edit Auto-Tag Rule")
                .font(.headline)
            HStack(spacing: 10) {
                TextField("Rule name", text: $model.draftName)
                    .textFieldStyle(.roundedBorder)
                Toggle("Enabled", isOn: $model.draftIsEnabled)
                    .toggleStyle(.checkbox)
            }
            HStack(spacing: 10) {
                Picker("Search In", selection: $model.draftField) {
                    ForEach(ReviewAutoTagField.allCases) { field in
                        Text(field.rawValue).tag(field)
                    }
                }
                Picker("Condition", selection: $model.draftMatchMode) {
                    ForEach(ReviewAutoTagMatchMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
            }
            TextField("Keywords (comma-separated, e.g. swift, concurrency, actor)", text: $model.draftKeywordsInput)
                .textFieldStyle(.roundedBorder)
            HStack(spacing: 10) {
                TextField("Tags to apply (comma-separated, e.g. swift, ios)", text: $model.draftTagsInput)
                    .textFieldStyle(.roundedBorder)
                Toggle("Min Impact", isOn: $model.draftUseMinimumImpact)
                    .toggleStyle(.checkbox)
                if model.draftUseMinimumImpact {
                    Stepper("\(model.draftMinimumImpact)+", value: $model.draftMinimumImpact, in: 1...5)
                        .frame(width: 90)
                }
            }
            HStack {
                Button("Cancel") { model.cancelEditing() }
                Spacer()
                Button("Save Rule") { _ = model.saveDraft() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canModify)
            }
        }
        .controlSize(.small)
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var rulesColumn: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Saved Rules (\(model.rules.count))")
                .font(.headline)
            if model.rules.isEmpty {
                VStack(spacing: 8) {
                    Text("No auto-tag rules yet.")
                        .font(.callout)
                        .foregroundColor(.secondary)
                    Button("Install Starter Rules") {
                        _ = model.installPresets()
                    }
                    .disabled(!model.canModify)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(Array(model.rules.enumerated()), id: \.element.id) { index, rule in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Toggle(
                                "",
                                isOn: Binding(
                                    get: { rule.isEnabled },
                                    set: { _ in _ = model.toggleRule(rule) }
                                )
                            )
                            .labelsHidden()
                            .toggleStyle(.checkbox)
                            .disabled(!model.canModify)

                            Button {
                                model.selectedRuleID = rule.id
                            } label: {
                                Text(rule.name)
                                    .font(.subheadline.bold())
                                    .foregroundColor(model.selectedRule?.id == rule.id ? .accentColor : .primary)
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Button {
                                _ = model.moveRule(rule, offset: -1)
                            } label: {
                                Image(systemName: "arrow.up")
                            }
                            .buttonStyle(.borderless)
                            .disabled(!model.canModify || index == 0)

                            Button {
                                _ = model.moveRule(rule, offset: 1)
                            } label: {
                                Image(systemName: "arrow.down")
                            }
                            .buttonStyle(.borderless)
                            .disabled(!model.canModify || index == model.rules.count - 1)

                            Button("Edit") {
                                model.startEditing(rule)
                            }
                            .buttonStyle(.borderless)
                            .disabled(!model.canModify)

                            Button(role: .destructive) {
                                _ = model.deleteRule(rule)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .disabled(!model.canModify)
                        }
                        Text("\(rule.field.rawValue) | \(rule.matchMode.rawValue)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Text("Keywords: " + rule.keywords.joined(separator: ", "))
                            .font(.caption)
                            .lineLimit(1)
                        Text("Adds: " + rule.tagsToApply.map { "#\($0)" }.joined(separator: " "))
                            .font(.caption)
                            .foregroundColor(.accentColor)
                    }
                    .padding(.vertical, 3)
                }
            }
        }
        .padding(.trailing, 8)
    }

    private func previewColumn(_ preview: ReviewAutoTagPreview?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Toggle("Selection / Results Only", isOn: $model.scopeToActionEntries)
                    .toggleStyle(.checkbox)
                Toggle("Selected Rule Only", isOn: $model.applySelectedRuleOnly)
                    .toggleStyle(.checkbox)
                    .disabled(model.selectedRule == nil)
                Spacer()
                Button("Apply Rules") {
                    _ = model.applyRules()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canModify || (preview?.totalTagsToAdd ?? 0) == 0)
            }
            .controlSize(.small)

            if let preview {
                Text("Evaluated \(preview.evaluatedRuleCount) rules across \(preview.scannedClipCount) clips: \(preview.matches.count) clips will receive \(preview.totalTagsToAdd) new tags.")
                    .font(.caption)
                    .foregroundColor(.secondary)

                if preview.matches.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "tag.slash")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text("No clips need new tags right now.")
                            .font(.callout)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(preview.matches) { match in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(match.clipTitle).font(.subheadline.bold())
                            Text(match.episodeTitle)
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text("Rules: " + match.matchedRuleNames.joined(separator: ", "))
                                .font(.caption2)
                                .foregroundColor(.secondary)
                            HStack {
                                Text("Adds: " + match.tagsToAdd.map { "#\($0)" }.joined(separator: " "))
                                    .font(.caption.bold())
                                    .foregroundColor(.accentColor)
                                if match.cappedCount > 0 {
                                    Text("(\(match.cappedCount) skipped at 20-tag limit)")
                                        .font(.caption2)
                                        .foregroundColor(.orange)
                                }
                            }
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
        }
        .padding(.leading, 8)
    }
}
