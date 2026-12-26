import SwiftUI
import AudioPlayerCore

public struct MiniPlayerSavedEpisodesView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(MiniPlayerSavedEpisodesText.title)
                    .font(.headline)
                Spacer(minLength: 8)
                Button(MiniPlayerSavedEpisodesText.queueAllTitle) {
                    _ = model.queueAllMiniPlayerSavedListenLater()
                }
                .controlSize(.small)
                .disabled(!model.canQueueAllMiniPlayerSavedListenLater)
                .accessibilityIdentifier("miniPlayerSavedQueueAllButton")
                Button(MiniPlayerSavedEpisodesText.clearListenLaterTitle, role: .destructive) {
                    _ = model.clearMiniPlayerSavedListenLater()
                }
                .controlSize(.small)
                .disabled(!model.canClearMiniPlayerSavedListenLater)
                .accessibilityIdentifier("miniPlayerSavedClearListenLaterButton")
            }
            if model.canEditMiniPlayerSavedCurrent {
                HStack(spacing: 8) {
                    Text(model.miniPlayerSavedCurrentTitle)
                        .font(.callout)
                        .lineLimit(1)
                        .accessibilityIdentifier("miniPlayerSavedCurrentTitle")
                    Spacer(minLength: 4)
                    Button {
                        _ = model.toggleMiniPlayerSavedCurrentFavorite()
                    } label: {
                        Label(model.miniPlayerSavedCurrentFavoriteTitle, systemImage: model.miniPlayerSavedCurrentIsFavorite ? "heart.fill" : "heart")
                    }
                    .controlSize(.small)
                    .accessibilityIdentifier("miniPlayerSavedCurrentFavoriteButton")
                    Button {
                        _ = model.toggleMiniPlayerSavedCurrentListenLater()
                    } label: {
                        Label(model.miniPlayerSavedCurrentListenLaterTitle, systemImage: model.miniPlayerSavedCurrentIsListenLater ? "bookmark.fill" : "bookmark")
                    }
                    .controlSize(.small)
                    .accessibilityIdentifier("miniPlayerSavedCurrentListenLaterButton")
                }
            } else {
                Text(MiniPlayerSavedEpisodesText.noTrack)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerSavedNoTrack")
            }
            HStack(spacing: 6) {
                ForEach(model.miniPlayerSavedFilters) { filter in
                    Button(model.miniPlayerSavedFilterTitle(filter)) {
                        _ = model.selectMiniPlayerSavedFilter(filter)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(model.isMiniPlayerSavedFilterSelected(filter) ? Color.accentColor : Color.secondary)
                    .accessibilityIdentifier("miniPlayerSavedFilter_" + filter.rawValue)
                }
                Spacer(minLength: 4)
                TextField(MiniPlayerSavedEpisodesText.searchPlaceholder, text: $model.miniPlayerSavedQuery)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 160)
                    .accessibilityIdentifier("miniPlayerSavedSearchField")
            }
            Text(model.miniPlayerSavedSummaryText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("miniPlayerSavedSummary")
            if !model.miniPlayerSavedVisibleRows.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(model.miniPlayerSavedVisibleRows) { row in
                            savedRow(row)
                        }
                    }
                }
                .frame(maxHeight: 280)
            }
            if let status = model.miniPlayerSavedStatusText {
                HStack(spacing: 6) {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerSavedPopoverStatus")
                    Spacer(minLength: 4)
                    Button {
                        model.dismissMiniPlayerSavedStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .accessibilityIdentifier("miniPlayerSavedPopoverDismissStatusButton")
                }
            }
        }
        .padding(12)
        .frame(width: 500)
        .accessibilityIdentifier("miniPlayerSavedPopover")
    }

    private func savedRow(_ row: MiniPlayerSavedRow) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: row.isCurrent ? "speaker.wave.2.fill" : (row.isFavorite ? "heart.fill" : "bookmark.fill"))
                .foregroundStyle(row.isCurrent ? Color.accentColor : Color.secondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.miniPlayerSavedTitle(row))
                    .font(.callout)
                    .fontWeight(row.isCurrent ? .semibold : .regular)
                    .lineLimit(1)
                Text(model.miniPlayerSavedDetailText(row))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button(model.miniPlayerSavedPlayTitle(row)) {
                _ = model.playMiniPlayerSavedTrack(row.trackID)
            }
            .controlSize(.small)
            .disabled(row.isCurrent && row.isPlaying)
            .accessibilityIdentifier("miniPlayerSavedPlayButton")
            Button(MiniPlayerSavedEpisodesText.playNextTitle) {
                _ = model.playNextMiniPlayerSavedTrack(row.trackID)
            }
            .controlSize(.small)
            .disabled(!model.canPlayNextMiniPlayerSavedRow(row))
            .accessibilityIdentifier("miniPlayerSavedPlayNextButton")
            Button {
                _ = model.removeMiniPlayerSavedTrack(row.trackID)
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .help(model.miniPlayerSavedRemoveHelp(row))
            .accessibilityIdentifier("miniPlayerSavedRemoveButton")
        }
        .accessibilityIdentifier("miniPlayerSavedRow")
    }
}
