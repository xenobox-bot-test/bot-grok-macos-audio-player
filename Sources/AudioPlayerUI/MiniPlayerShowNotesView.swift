import SwiftUI
import AudioPlayerCore

public struct MiniPlayerShowNotesView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(model.miniPlayerShowNotesTitle)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(model.miniPlayerShowNotesTimestampCountText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerShowNotesTimestampCount")
            }
            if model.canEditMiniPlayerShowNotes {
                TextEditor(text: $model.miniPlayerShowNotesDraft)
                    .font(.body)
                    .frame(height: 90)
                    .overlay(alignment: .topLeading) {
                        if model.miniPlayerShowNotesDraft.isEmpty {
                            Text(MiniPlayerShowNotesText.editorPlaceholder)
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 8)
                                .allowsHitTesting(false)
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
                    .accessibilityIdentifier("miniPlayerShowNotesEditor")
                HStack(spacing: 8) {
                    Button(model.miniPlayerShowNotesInsertTimestampTitle) {
                        _ = model.insertCurrentTimeIntoMiniPlayerShowNotes()
                    }
                    .accessibilityIdentifier("miniPlayerShowNotesInsertTimestampButton")
                    Button(MiniPlayerShowNotesText.saveTitle) {
                        _ = model.saveMiniPlayerShowNotes()
                    }
                    .disabled(!model.canSaveMiniPlayerShowNotes)
                    .accessibilityIdentifier("miniPlayerShowNotesSaveButton")
                    Button(MiniPlayerShowNotesText.clearTitle) {
                        _ = model.clearMiniPlayerShowNotes()
                    }
                    .disabled(!model.canClearMiniPlayerShowNotes)
                    .accessibilityIdentifier("miniPlayerShowNotesClearButton")
                }
                Divider()
                HStack(spacing: 8) {
                    TextField(MiniPlayerShowNotesText.filterPlaceholder, text: $model.miniPlayerShowNotesFilter)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("miniPlayerShowNotesFilterField")
                    Toggle(MiniPlayerShowNotesText.currentSectionOnlyTitle, isOn: $model.miniPlayerShowNotesCurrentSectionOnly)
                        .toggleStyle(.checkbox)
                        .controlSize(.small)
                        .accessibilityIdentifier("miniPlayerShowNotesCurrentSectionToggle")
                }
            }
            if let empty = model.miniPlayerShowNotesEmptyText {
                Text(empty)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerShowNotesEmpty")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(model.miniPlayerShowNotesSections) { section in
                            MiniPlayerShowNoteSectionRow(model: model, section: section)
                        }
                    }
                }
                .frame(maxHeight: 200)
            }
            if let status = model.miniPlayerShowNotesStatusText {
                HStack(spacing: 6) {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerShowNotesPopoverStatus")
                    Spacer(minLength: 4)
                    Button {
                        model.dismissMiniPlayerShowNotesStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .accessibilityIdentifier("miniPlayerShowNotesPopoverDismissStatusButton")
                }
            }
        }
        .padding(12)
        .frame(width: 360)
        .onDisappear {
            model.syncMiniPlayerShowNotesDraftTrack()
            if model.miniPlayerShowNotesHasUnsavedChanges {
                _ = model.saveMiniPlayerShowNotes()
            }
        }
        .accessibilityIdentifier("miniPlayerShowNotesPopover")
    }
}

struct MiniPlayerShowNoteSectionRow: View {
    @ObservedObject var model: PlayerViewModel
    let section: MiniPlayerShowNoteSection

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: section.isCurrent ? "text.line.first.and.arrowtriangle.forward" : "text.alignleft")
                .foregroundStyle(section.isCurrent ? Color.accentColor : Color.secondary)
            Text(section.text)
                .font(.caption)
                .fontWeight(section.isCurrent ? .semibold : .regular)
                .foregroundStyle(section.isCurrent ? Color.primary : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let target = model.miniPlayerShowNoteSectionJumpTarget(section) {
                Button(target.stamp) {
                    _ = model.jumpToMiniPlayerShowNoteTimestamp(target)
                }
                .buttonStyle(.borderless)
                .font(.caption.monospacedDigit())
                .disabled(!model.canJumpToMiniPlayerShowNoteTimestamp(target.time))
                .accessibilityIdentifier("miniPlayerShowNotesJumpButton")
            }
        }
        .padding(4)
        .background(section.isCurrent ? Color.accentColor.opacity(0.12) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityIdentifier(section.isCurrent ? "miniPlayerShowNotesCurrentSection" : "miniPlayerShowNotesSection")
    }
}
