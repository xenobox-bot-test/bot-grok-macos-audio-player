import SwiftUI
import AudioPlayerCore

public struct MiniPlayerQuickPicksView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(MiniPlayerQuickPicksText.title)
                    .font(.headline)
                Spacer(minLength: 8)
                Button(MiniPlayerQuickPicksText.playPickTitle) {
                    _ = model.playMiniPlayerQuickPick()
                }
                .controlSize(.small)
                .disabled(!model.canPlayMiniPlayerQuickPick)
                .accessibilityIdentifier("miniPlayerQuickPickPlayPickButton")
                Button(MiniPlayerQuickPicksText.addPickToUpNextTitle) {
                    _ = model.addMiniPlayerQuickPickToUpNext()
                }
                .controlSize(.small)
                .disabled(!model.canAddMiniPlayerQuickPickToUpNext)
                .accessibilityIdentifier("miniPlayerQuickPickAddPickButton")
                Button(MiniPlayerQuickPicksText.replaceQueueTitle) {
                    _ = model.replaceQueueWithMiniPlayerQuickPick()
                }
                .controlSize(.small)
                .disabled(!model.canReplaceQueueWithMiniPlayerQuickPick)
                .accessibilityIdentifier("miniPlayerQuickPickReplaceQueueButton")
                if model.canUndoMiniPlayerQuickPickReplaceQueue {
                    Button(MiniPlayerQuickPicksText.undoReplaceQueueTitle) {
                        _ = model.undoMiniPlayerQuickPickReplaceQueue()
                    }
                    .controlSize(.small)
                    .accessibilityIdentifier("miniPlayerQuickPickUndoReplaceQueueButton")
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(model.miniPlayerQuickPickSources) { item in
                        Button {
                            _ = model.selectMiniPlayerQuickPickSource(item.source)
                        } label: {
                            Label(item.buttonTitle, systemImage: item.source.symbolName)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(model.isMiniPlayerQuickPickSourceSelected(item.source) ? Color.accentColor : Color.secondary)
                        .accessibilityIdentifier("miniPlayerQuickPickSource_" + item.source.id)
                    }
                }
            }
            HStack(spacing: 6) {
                Text(model.miniPlayerQuickPickSummaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerQuickPickSummary")
                Spacer(minLength: 4)
                TextField(MiniPlayerQuickPicksText.searchPlaceholder, text: $model.miniPlayerQuickPickQuery)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 160)
                    .accessibilityIdentifier("miniPlayerQuickPickSearchField")
            }
            if !model.miniPlayerQuickPickVisibleRows.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(model.miniPlayerQuickPickVisibleRows) { row in
                            pickRow(row)
                        }
                    }
                }
                .frame(maxHeight: 280)
            }
            if let status = model.miniPlayerQuickPickStatusText {
                HStack(spacing: 6) {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerQuickPickPopoverStatus")
                    Spacer(minLength: 4)
                    Button {
                        model.dismissMiniPlayerQuickPickStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .accessibilityIdentifier("miniPlayerQuickPickPopoverDismissStatusButton")
                }
            }
        }
        .padding(12)
        .frame(width: 600)
        .accessibilityIdentifier("miniPlayerQuickPicksPopover")
    }

    private func pickRow(_ row: MiniPlayerQuickPickRow) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: row.isCurrent ? "speaker.wave.2.fill" : row.status.badgeSystemImage)
                .foregroundStyle(row.isCurrent ? Color.accentColor : Color.secondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.miniPlayerQuickPickTitle(row))
                    .font(.callout)
                    .fontWeight(row.isCurrent ? .semibold : .regular)
                    .lineLimit(1)
                Text(model.miniPlayerQuickPickDetailText(row))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button(model.miniPlayerQuickPickPlayTitle(row)) {
                _ = model.playMiniPlayerQuickPickTrack(row.trackID)
            }
            .controlSize(.small)
            .disabled(row.isCurrent && row.isPlaying)
            .accessibilityIdentifier("miniPlayerQuickPickPlayButton")
            Button(MiniPlayerQuickPicksText.playNextTitle) {
                _ = model.playNextMiniPlayerQuickPickTrack(row.trackID)
            }
            .controlSize(.small)
            .disabled(!model.canPlayNextMiniPlayerQuickPickRow(row))
            .accessibilityIdentifier("miniPlayerQuickPickPlayNextButton")
        }
        .accessibilityIdentifier("miniPlayerQuickPickRow")
    }
}
