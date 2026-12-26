import SwiftUI
import AudioPlayerCore

public struct MiniPlayerListeningHistoryView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(MiniPlayerListeningHistoryText.title)
                    .font(.headline)
                Spacer(minLength: 8)
                Button(MiniPlayerListeningHistoryText.clearTitle, role: .destructive) {
                    _ = model.clearMiniPlayerHistory()
                }
                .controlSize(.small)
                .disabled(!model.miniPlayerHistoryCanClear)
                .accessibilityIdentifier("miniPlayerClearHistoryButton")
            }
            HStack(spacing: 6) {
                ForEach(model.miniPlayerHistoryFilters) { filter in
                    Button(model.miniPlayerHistoryFilterTitle(filter)) {
                        _ = model.selectMiniPlayerHistoryFilter(filter)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(model.isMiniPlayerHistoryFilterSelected(filter) ? Color.accentColor : Color.secondary)
                    .accessibilityIdentifier("miniPlayerHistoryFilter_" + filter.rawValue)
                }
                Spacer(minLength: 4)
                TextField(MiniPlayerListeningHistoryText.searchPlaceholder, text: $model.miniPlayerHistoryQuery)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
                    .accessibilityIdentifier("miniPlayerHistorySearchField")
            }
            Text(model.miniPlayerHistorySummaryText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("miniPlayerHistorySummary")
            if !model.miniPlayerHistoryVisibleRows.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(model.miniPlayerHistoryVisibleRows) { row in
                            historyRow(row)
                        }
                    }
                }
                .frame(maxHeight: 280)
            }
            if let status = model.miniPlayerHistoryStatusText {
                HStack(spacing: 6) {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerHistoryPopoverStatus")
                    Spacer(minLength: 4)
                    Button {
                        model.dismissMiniPlayerHistoryStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .accessibilityIdentifier("miniPlayerHistoryPopoverDismissStatusButton")
                }
            }
        }
        .padding(12)
        .frame(width: 460)
        .accessibilityIdentifier("miniPlayerHistoryPopover")
    }

    private func historyRow(_ row: MiniPlayerHistoryRow) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: symbolName(for: row))
                .foregroundStyle(row.isCurrent ? Color.accentColor : Color.secondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.miniPlayerHistoryTitle(row))
                    .font(.callout)
                    .fontWeight(row.isCurrent ? .semibold : .regular)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(model.miniPlayerHistoryProgressText(row))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Text(model.miniPlayerHistoryRecencyText(row))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .lineLimit(1)
                ProgressView(value: model.miniPlayerHistoryFraction(row))
                    .progressViewStyle(.linear)
                    .controlSize(.mini)
            }
            Spacer(minLength: 4)
            Button(model.miniPlayerHistoryResumeTitle(row)) {
                _ = model.resumeMiniPlayerHistoryTrack(row.trackID)
            }
            .controlSize(.small)
            .disabled(row.isCurrent && model.isPlaying)
            .accessibilityIdentifier("miniPlayerHistoryResumeButton")
            if model.canStartOverMiniPlayerHistoryRow(row) {
                Button(MiniPlayerListeningHistoryText.startOverTitle) {
                    _ = model.startOverMiniPlayerHistoryTrack(row.trackID)
                }
                .controlSize(.small)
                .accessibilityIdentifier("miniPlayerHistoryStartOverButton")
            }
            Button {
                _ = model.removeMiniPlayerHistoryTrack(row.trackID)
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .help("Remove \(model.miniPlayerHistoryTitle(row)) from history")
            .accessibilityIdentifier("miniPlayerHistoryRemoveButton")
        }
        .accessibilityIdentifier("miniPlayerHistoryRow")
    }

    private func symbolName(for row: MiniPlayerHistoryRow) -> String {
        if row.isCurrent { return "speaker.wave.2.fill" }
        switch row.progress {
        case .completed: return "checkmark.circle"
        case .inProgress: return "circle.lefthalf.filled"
        case .notStarted: return "circle"
        }
    }
}
