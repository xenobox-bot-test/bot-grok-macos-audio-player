import SwiftUI
import AppKit
import UniformTypeIdentifiers
import AudioPlayerCore

public struct MiniPlayerListeningJournalView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(MiniPlayerListeningJournalText.title)
                    .font(.headline)
                Spacer(minLength: 8)
                Text(model.miniPlayerListeningJournalCountText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerJournalCount")
            }
            Text(model.miniPlayerListeningJournalTargetText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .accessibilityIdentifier("miniPlayerJournalTarget")
            HStack(spacing: 6) {
                TextField(MiniPlayerListeningJournalText.draftPlaceholder, text: $model.miniPlayerListeningJournalDraft)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        _ = model.addMiniPlayerListeningJournalEntry()
                    }
                    .accessibilityIdentifier("miniPlayerJournalDraftField")
                Button(model.miniPlayerListeningJournalAddTitle) {
                    _ = model.addMiniPlayerListeningJournalEntry()
                }
                .disabled(!model.canAddMiniPlayerListeningJournalEntry)
                .accessibilityIdentifier("miniPlayerJournalAddButton")
            }
            HStack(spacing: 6) {
                Picker("Show", selection: $model.miniPlayerListeningJournalScope) {
                    ForEach(MiniPlayerListeningJournalScope.allCases) { scope in
                        Text(scope.title).tag(scope)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("miniPlayerJournalScopePicker")
                TextField(MiniPlayerListeningJournalText.searchPlaceholder, text: $model.miniPlayerListeningJournalSearchText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("miniPlayerJournalSearchField")
            }
            HStack {
                Spacer(minLength: 0)
                Button(MiniPlayerListeningJournalText.copyVisibleTitle) {
                    _ = model.copyVisibleMiniPlayerListeningJournalNotes()
                }
                .controlSize(.small)
                .disabled(!model.canCopyVisibleMiniPlayerListeningJournalNotes)
                .accessibilityIdentifier("miniPlayerJournalCopyVisibleButton")
                Menu(MiniPlayerListeningJournalText.exportTitle) {
                    ForEach(MiniPlayerListeningJournalExportFormat.allCases) { format in
                        Button(format.title) {
                            MiniPlayerListeningJournalExportPanel.present(format: format, model: model)
                        }
                        .accessibilityIdentifier("miniPlayerJournalExport\(format.rawValue)Item")
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .controlSize(.small)
                .disabled(!model.canExportVisibleMiniPlayerListeningJournalNotes)
                .accessibilityIdentifier("miniPlayerJournalExportMenu")
            }
            Divider()
            if let empty = model.miniPlayerListeningJournalEmptyText {
                Text(empty)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerJournalEmpty")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(model.miniPlayerListeningJournalRows) { row in
                            MiniPlayerListeningJournalRowView(model: model, row: row)
                        }
                    }
                }
                .frame(maxHeight: 260)
            }
            if let undoText = model.miniPlayerListeningJournalUndoText {
                HStack(spacing: 6) {
                    Text(undoText)
                        .font(.caption)
                        .lineLimit(1)
                        .accessibilityIdentifier("miniPlayerJournalUndoText")
                    Spacer(minLength: 0)
                    Button(MiniPlayerListeningJournalText.undoDeleteTitle) {
                        _ = model.undoMiniPlayerListeningJournalDelete()
                    }
                    .controlSize(.small)
                    .accessibilityIdentifier("miniPlayerJournalUndoDeleteButton")
                }
            }
            if let status = model.miniPlayerListeningJournalStatusText {
                HStack(spacing: 6) {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerJournalStatus")
                    Spacer(minLength: 0)
                    Button {
                        model.dismissMiniPlayerListeningJournalStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .accessibilityIdentifier("miniPlayerJournalDismissStatusButton")
                }
            }
        }
        .padding(12)
        .frame(width: 380)
        .accessibilityIdentifier("miniPlayerJournalPopover")
    }
}

struct MiniPlayerListeningJournalRowView: View {
    @ObservedObject var model: PlayerViewModel
    let row: MiniPlayerListeningJournalRow

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if let positionText = row.positionText {
                    Text(positionText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(row.isCurrentEpisode ? Color.accentColor : Color.secondary)
                }
                Text(row.dayText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let episode = row.episodeText, !row.isCurrentEpisode {
                    Text(episode)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            if model.isEditingMiniPlayerListeningJournalEntry(row.id) {
                HStack(spacing: 6) {
                    TextField(MiniPlayerListeningJournalText.draftPlaceholder, text: $model.miniPlayerListeningJournalEditDraft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            _ = model.saveMiniPlayerListeningJournalEdit()
                        }
                        .accessibilityIdentifier("miniPlayerJournalEditField_\(row.id.uuidString)")
                    Button(MiniPlayerListeningJournalText.saveTitle) {
                        _ = model.saveMiniPlayerListeningJournalEdit()
                    }
                    .controlSize(.small)
                    .accessibilityIdentifier("miniPlayerJournalSaveEditButton_\(row.id.uuidString)")
                    Button(MiniPlayerListeningJournalText.cancelTitle) {
                        model.cancelEditingMiniPlayerListeningJournalEntry()
                    }
                    .controlSize(.small)
                    .accessibilityIdentifier("miniPlayerJournalCancelEditButton_\(row.id.uuidString)")
                }
            } else {
                Text(row.text)
                    .lineLimit(3)
                    .accessibilityIdentifier("miniPlayerJournalText_\(row.id.uuidString)")
                HStack(spacing: 6) {
                    Button(row.jumpTitle) {
                        _ = model.jumpToMiniPlayerListeningJournalEntry(id: row.id)
                    }
                    .disabled(!row.canJump)
                    .accessibilityIdentifier("miniPlayerJournalJumpButton_\(row.id.uuidString)")
                    Button(MiniPlayerListeningJournalText.editTitle) {
                        model.beginEditingMiniPlayerListeningJournalEntry(id: row.id)
                    }
                    .accessibilityIdentifier("miniPlayerJournalEditButton_\(row.id.uuidString)")
                    Button(MiniPlayerListeningJournalText.deleteTitle, role: .destructive) {
                        _ = model.deleteMiniPlayerListeningJournalEntry(id: row.id)
                    }
                    .accessibilityIdentifier("miniPlayerJournalDeleteButton_\(row.id.uuidString)")
                }
                .controlSize(.small)
            }
        }
    }
}

@MainActor
enum MiniPlayerListeningJournalExportPanel {
    static func present(format: MiniPlayerListeningJournalExportFormat, model: PlayerViewModel) {
        guard model.canExportVisibleMiniPlayerListeningJournalNotes else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = model.suggestedMiniPlayerListeningJournalExportFileName(format: format)
        panel.canCreateDirectories = true
        if let type = UTType(filenameExtension: format.fileExtension) {
            panel.allowedContentTypes = [type]
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        _ = model.exportVisibleMiniPlayerListeningJournalNotes(format: format, to: url)
    }
}
