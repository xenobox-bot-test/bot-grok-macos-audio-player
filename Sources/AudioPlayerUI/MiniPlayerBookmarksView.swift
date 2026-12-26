import SwiftUI
import AudioPlayerCore

public struct MiniPlayerBookmarksView: View {
    @ObservedObject private var model: PlayerViewModel
    @State private var labelDraft = ""
    @State private var noteDraft = ""

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(MiniPlayerBookmarkText.buttonTitle)
                    .font(.headline)
                Spacer(minLength: 8)
                if let count = model.miniPlayerBookmarkCountText {
                    Text(count)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("miniPlayerBookmarkCount")
                }
            }
            if model.currentTrack == nil {
                Text(MiniPlayerBookmarkText.noTrack)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerBookmarkEmpty")
            } else {
                TextField(MiniPlayerBookmarkText.labelPlaceholder, text: $labelDraft)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("miniPlayerBookmarkLabelField")
                TextField(MiniPlayerBookmarkText.notePlaceholder, text: $noteDraft)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("miniPlayerBookmarkNoteField")
                Button {
                    if model.addMiniPlayerBookmark(label: labelDraft, note: noteDraft) {
                        labelDraft = ""
                        noteDraft = ""
                    }
                } label: {
                    Label("\(MiniPlayerBookmarkText.addTitle) at \(model.miniPlayerBookmarkMomentText)", systemImage: "bookmark")
                }
                .disabled(!model.canAddMiniPlayerBookmark)
                .help(model.miniPlayerBookmarkAddHelp)
                .accessibilityIdentifier("miniPlayerAddBookmarkButton")
                Divider()
                if let empty = model.miniPlayerBookmarkEmptyText {
                    Text(empty)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("miniPlayerBookmarkEmpty")
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(model.miniPlayerBookmarkRows) { row in
                                if model.isEditingMiniPlayerBookmark(row.id) {
                                    MiniPlayerBookmarkEditRow(model: model, timeText: row.timeText)
                                } else {
                                    HStack(alignment: .top, spacing: 6) {
                                        Button {
                                            _ = model.jumpToMiniPlayerBookmark(row.id)
                                        } label: {
                                            HStack(alignment: .top, spacing: 6) {
                                                Image(systemName: row.isAtPlayhead ? "bookmark.fill" : "bookmark")
                                                    .foregroundStyle(row.isAtPlayhead ? Color.accentColor : Color.secondary)
                                                VStack(alignment: .leading, spacing: 1) {
                                                    Text(row.title)
                                                        .lineLimit(1)
                                                        .foregroundStyle(row.isAhead || row.isAtPlayhead ? Color.primary : Color.secondary)
                                                    if let note = row.note {
                                                        Text(note)
                                                            .font(.caption)
                                                            .foregroundStyle(.secondary)
                                                            .lineLimit(2)
                                                    }
                                                }
                                                Spacer(minLength: 8)
                                                Text(row.timeText)
                                                    .font(.caption.monospacedDigit())
                                                    .foregroundStyle(.secondary)
                                            }
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(!model.canJumpToMiniPlayerBookmark(row.id))
                                        .help(MiniPlayerBookmarkText.jumpHelp(title: row.title, timeText: row.timeText))
                                        .accessibilityIdentifier("miniPlayerBookmarkRow")
                                        Button {
                                            _ = model.beginEditingMiniPlayerBookmark(row.id)
                                        } label: {
                                            Image(systemName: "pencil")
                                        }
                                        .buttonStyle(.borderless)
                                        .disabled(!model.canEditMiniPlayerBookmark(row.id))
                                        .help(MiniPlayerBookmarkText.editHelp(title: row.title))
                                        .accessibilityIdentifier("miniPlayerEditBookmarkButton")
                                        Button {
                                            _ = model.removeMiniPlayerBookmark(row.id)
                                        } label: {
                                            Image(systemName: "trash")
                                        }
                                        .buttonStyle(.borderless)
                                        .disabled(!model.canRemoveMiniPlayerBookmark(row.id))
                                        .help(MiniPlayerBookmarkText.removeHelp(title: row.title))
                                        .accessibilityIdentifier("miniPlayerRemoveBookmarkButton")
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 220)
                }
            }
            if let status = model.miniPlayerBookmarkStatusText {
                HStack(spacing: 6) {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerBookmarkPopoverStatus")
                    Spacer(minLength: 0)
                    Button {
                        model.dismissMiniPlayerBookmarkStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help("Dismiss Bookmark Status")
                    .accessibilityIdentifier("miniPlayerDismissBookmarkPopoverStatusButton")
                }
            }
        }
        .padding(12)
        .frame(width: 280)
        .accessibilityIdentifier("miniPlayerBookmarksPopover")
        .onAppear {
            model.reconcileMiniPlayerBookmarkEdit()
        }
        .onChange(of: model.currentTrack?.id) { _ in
            model.reconcileMiniPlayerBookmarkEdit()
        }
    }
}

struct MiniPlayerBookmarkEditRow: View {
    @ObservedObject var model: PlayerViewModel
    let timeText: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(MiniPlayerBookmarkText.editTitle)
                    .font(.caption.weight(.semibold))
                Spacer(minLength: 8)
                Text(timeText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerBookmarkEditTime")
            }
            TextField(
                MiniPlayerBookmarkText.editLabelPlaceholder,
                text: Binding(
                    get: { model.miniPlayerBookmarkEditLabelDraft },
                    set: { model.setMiniPlayerBookmarkEditLabelDraft($0) }
                )
            )
            .textFieldStyle(.roundedBorder)
            .onSubmit {
                _ = model.saveMiniPlayerBookmarkEdit()
            }
            .accessibilityIdentifier("miniPlayerBookmarkEditLabelField")
            TextField(
                MiniPlayerBookmarkText.notePlaceholder,
                text: Binding(
                    get: { model.miniPlayerBookmarkEditNoteDraft },
                    set: { model.setMiniPlayerBookmarkEditNoteDraft($0) }
                )
            )
            .textFieldStyle(.roundedBorder)
            .accessibilityIdentifier("miniPlayerBookmarkEditNoteField")
            if let problem = model.miniPlayerBookmarkEditProblemText {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("miniPlayerBookmarkEditProblem")
            }
            HStack {
                Spacer(minLength: 0)
                Button(MiniPlayerBookmarkText.cancelTitle) {
                    model.cancelMiniPlayerBookmarkEdit()
                }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("miniPlayerCancelBookmarkEditButton")
                Button(MiniPlayerBookmarkText.saveTitle) {
                    _ = model.saveMiniPlayerBookmarkEdit()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canSaveMiniPlayerBookmarkEdit)
                .accessibilityIdentifier("miniPlayerSaveBookmarkEditButton")
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
        .accessibilityIdentifier("miniPlayerBookmarkEditRow")
    }
}
