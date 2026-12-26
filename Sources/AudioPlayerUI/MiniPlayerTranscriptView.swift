import SwiftUI
import AudioPlayerCore

public struct MiniPlayerTranscriptView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(MiniPlayerTranscriptText.title)
                    .font(.headline)
                Spacer(minLength: 8)
                Text(model.miniPlayerTranscriptCountText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerTranscriptCount")
                Button(MiniPlayerTranscriptText.reloadTitle) {
                    _ = model.reloadMiniPlayerTranscript()
                }
                .controlSize(.small)
                .disabled(!model.canReloadMiniPlayerTranscript)
                .accessibilityIdentifier("miniPlayerTranscriptReloadButton")
            }
            Text(model.miniPlayerTranscriptEpisodeText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .accessibilityIdentifier("miniPlayerTranscriptEpisode")
            if !model.miniPlayerTranscriptCurrentLineText.isEmpty {
                Text(model.miniPlayerTranscriptCurrentLineText)
                    .font(.callout.weight(.semibold))
                    .lineLimit(2)
                    .accessibilityIdentifier("miniPlayerTranscriptCurrentLine")
            }
            HStack(spacing: 6) {
                TextField(MiniPlayerTranscriptText.searchPlaceholder, text: $model.miniPlayerTranscriptSearchText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("miniPlayerTranscriptSearchField")
                if !model.miniPlayerTranscriptSearchText.isEmpty {
                    Button {
                        model.clearMiniPlayerTranscriptSearch()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("miniPlayerTranscriptClearSearchButton")
                }
            }
            Picker(MiniPlayerTranscriptText.title, selection: $model.miniPlayerTranscriptSavedFilter) {
                ForEach(MiniPlayerTranscriptSavedFilter.allCases) { filter in
                    Text(model.miniPlayerTranscriptFilterTitle(filter)).tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(!model.miniPlayerTranscriptHasLines)
            .accessibilityIdentifier("miniPlayerTranscriptSavedFilterPicker")
            HStack(spacing: 6) {
                Button(MiniPlayerTranscriptText.previousLineTitle) {
                    _ = model.jumpToPreviousMiniPlayerTranscriptLine()
                }
                .disabled(!model.canJumpToPreviousMiniPlayerTranscriptLine)
                .accessibilityIdentifier("miniPlayerTranscriptPreviousLineButton")
                Button(MiniPlayerTranscriptText.nextLineTitle) {
                    _ = model.jumpToNextMiniPlayerTranscriptLine()
                }
                .disabled(!model.canJumpToNextMiniPlayerTranscriptLine)
                .accessibilityIdentifier("miniPlayerTranscriptNextLineButton")
                Button(MiniPlayerTranscriptText.jumpToCurrentTitle) {
                    _ = model.jumpToCurrentMiniPlayerTranscriptLine()
                }
                .disabled(!model.canJumpToCurrentMiniPlayerTranscriptLine)
                .accessibilityIdentifier("miniPlayerTranscriptJumpToCurrentButton")
                Spacer(minLength: 0)
            }
            .controlSize(.small)
            HStack(spacing: 6) {
                Button(MiniPlayerTranscriptText.copyCurrentLineTitle) {
                    _ = model.copyCurrentMiniPlayerTranscriptLine()
                }
                .disabled(!model.canCopyCurrentMiniPlayerTranscriptLine)
                .accessibilityIdentifier("miniPlayerTranscriptCopyCurrentButton")
                Button(MiniPlayerTranscriptText.copyVisibleTitle) {
                    _ = model.copyVisibleMiniPlayerTranscriptLines()
                }
                .disabled(!model.canCopyVisibleMiniPlayerTranscriptLines)
                .accessibilityIdentifier("miniPlayerTranscriptCopyVisibleButton")
                Spacer(minLength: 0)
            }
            .controlSize(.small)
            HStack(spacing: 6) {
                Button(MiniPlayerTranscriptText.bookmarkCurrentLineTitle) {
                    _ = model.bookmarkCurrentMiniPlayerTranscriptLine()
                }
                .disabled(!model.canSaveCurrentMiniPlayerTranscriptLine)
                .accessibilityIdentifier("miniPlayerTranscriptBookmarkCurrentButton")
                Button(MiniPlayerTranscriptText.saveCurrentLineToJournalTitle) {
                    _ = model.saveCurrentMiniPlayerTranscriptLineToJournal()
                }
                .disabled(!model.canSaveCurrentMiniPlayerTranscriptLine)
                .accessibilityIdentifier("miniPlayerTranscriptSaveCurrentToJournalButton")
                Spacer(minLength: 0)
            }
            .controlSize(.small)
            Divider()
            if let empty = model.miniPlayerTranscriptEmptyText {
                Text(empty)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerTranscriptEmpty")
                if model.canShowAllMiniPlayerTranscriptLines {
                    Button(MiniPlayerTranscriptText.showAllLinesTitle) {
                        model.showAllMiniPlayerTranscriptLines()
                    }
                    .controlSize(.small)
                    .accessibilityIdentifier("miniPlayerTranscriptShowAllLinesButton")
                }
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(model.miniPlayerTranscriptRows) { row in
                                MiniPlayerTranscriptSavedRowView(model: model, row: row)
                                    .id(row.cueID)
                            }
                        }
                    }
                    .frame(maxHeight: 280)
                    .onAppear {
                        if let id = model.miniPlayerFollowedTranscriptCueID {
                            proxy.scrollTo(id, anchor: .center)
                        }
                    }
                    .onChange(of: model.miniPlayerFollowedTranscriptCueID) { id in
                        if let id {
                            withAnimation { proxy.scrollTo(id, anchor: .center) }
                        }
                    }
                }
            }
            if model.miniPlayerTranscriptStatusText != nil || model.canUndoMiniPlayerTranscriptSave {
                HStack(spacing: 6) {
                    if let status = model.miniPlayerTranscriptStatusText {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerTranscriptStatus")
                    }
                    if model.canUndoMiniPlayerTranscriptSave {
                        Button(MiniPlayerTranscriptText.undoSaveTitle) {
                            _ = model.undoMiniPlayerTranscriptSave()
                        }
                        .controlSize(.small)
                        .help(model.miniPlayerTranscriptUndoSaveHelp ?? MiniPlayerTranscriptText.undoSaveTitle)
                        .accessibilityIdentifier("miniPlayerTranscriptUndoSaveButton")
                    }
                    Spacer(minLength: 0)
                    if model.miniPlayerTranscriptStatusText != nil {
                    Button {
                        model.dismissMiniPlayerTranscriptStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .accessibilityIdentifier("miniPlayerTranscriptDismissStatusButton")
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 400)
        .accessibilityIdentifier("miniPlayerTranscriptPopover")
    }
}

struct MiniPlayerTranscriptRowView: View {
    @ObservedObject var model: PlayerViewModel
    let row: MiniPlayerTranscriptRow

    var body: some View {
        Button {
            _ = model.jumpToMiniPlayerTranscriptRow(row)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(row.timeText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(row.isCurrent ? Color.accentColor : Color.secondary)
                    .frame(minWidth: 40, alignment: .trailing)
                Text(row.text)
                    .fontWeight(row.isCurrent ? .semibold : .regular)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 2)
            .padding(.horizontal, 4)
            .background(row.isCurrent ? Color.accentColor.opacity(0.15) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!model.canJumpToMiniPlayerTranscriptRow(row))
        .help(row.jumpHelp)
        .accessibilityIdentifier("miniPlayerTranscriptLine_\(row.cueID)")
    }
}

struct MiniPlayerTranscriptSavedRowView: View {
    @ObservedObject var model: PlayerViewModel
    let row: MiniPlayerTranscriptRow

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            MiniPlayerTranscriptRowView(model: model, row: row)
            if model.isMiniPlayerTranscriptRowBookmarked(row) {
                Image(systemName: "bookmark.fill")
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
                    .help(MiniPlayerTranscriptText.bookmarkedBadgeHelp)
                    .accessibilityIdentifier("miniPlayerTranscriptBookmarkedBadge_\(row.cueID)")
            }
            if model.isMiniPlayerTranscriptRowSavedToJournal(row) {
                Image(systemName: "text.book.closed.fill")
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
                    .help(MiniPlayerTranscriptText.journalBadgeHelp)
                    .accessibilityIdentifier("miniPlayerTranscriptJournalBadge_\(row.cueID)")
            }
            Button {
                _ = model.bookmarkMiniPlayerTranscriptRow(row)
            } label: {
                Image(systemName: model.isMiniPlayerTranscriptRowBookmarked(row) ? "bookmark.fill" : "bookmark")
            }
            .buttonStyle(.borderless)
            .disabled(!model.canSaveMiniPlayerTranscriptRow(row))
            .help(model.miniPlayerTranscriptRowBookmarkTitle(row))
            .accessibilityIdentifier("miniPlayerTranscriptBookmarkLine_\(row.cueID)")
            Button {
                _ = model.saveMiniPlayerTranscriptRowToJournal(row)
            } label: {
                Image(systemName: model.isMiniPlayerTranscriptRowSavedToJournal(row) ? "text.book.closed.fill" : "text.book.closed")
            }
            .buttonStyle(.borderless)
            .disabled(!model.canSaveMiniPlayerTranscriptRow(row))
            .help(model.miniPlayerTranscriptRowJournalTitle(row))
            .accessibilityIdentifier("miniPlayerTranscriptSaveLineToJournal_\(row.cueID)")
        }
        .contextMenu {
            Button(MiniPlayerTranscriptText.bookmarkLineTitle) {
                _ = model.bookmarkMiniPlayerTranscriptRow(row)
            }
            .disabled(!model.canSaveMiniPlayerTranscriptRow(row))
            Button(MiniPlayerTranscriptText.saveLineToJournalTitle) {
                _ = model.saveMiniPlayerTranscriptRowToJournal(row)
            }
            .disabled(!model.canSaveMiniPlayerTranscriptRow(row))
        }
    }
}
