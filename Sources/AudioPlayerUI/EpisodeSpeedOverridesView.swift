import SwiftUI
import AudioPlayerCore

struct EpisodeSpeedOverridesView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Episode Speeds")
                    .font(.title2)
                Spacer()
                Text(model.episodeSpeedOverrideSummaryText)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("episodeSpeedOverrideSummary")
                Button("Done", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
            HStack {
                TextField("Search episodes and shows", text: $model.episodeSpeedOverrideSearchText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("episodeSpeedOverrideSearchField")
                Button(model.saveSpeedForCurrentEpisodeTitle) { model.saveCurrentSpeedForCurrentEpisode() }
                    .disabled(!model.canSaveCurrentSpeedForCurrentEpisode)
                    .accessibilityIdentifier("episodeSpeedOverrideSaveCurrentButton")
                Button("Clear All", role: .destructive) { model.clearAllEpisodeSpeedOverrides() }
                    .disabled(model.episodeSpeedOverrideRows.isEmpty)
                    .accessibilityIdentifier("episodeSpeedOverrideClearAllButton")
            }
            .padding(.horizontal)
            if let status = model.episodeSpeedStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 6)
            }
            if let error = model.episodeSpeedOverrideErrorText {
                Text(error)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 6)
                    .accessibilityIdentifier("episodeSpeedOverrideErrorText")
            } else if let status = model.episodeSpeedOverrideStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 6)
                    .accessibilityIdentifier("episodeSpeedOverrideStatusText")
            }
            List {
                if model.visibleEpisodeSpeedOverrideRows.isEmpty {
                    Text(model.episodeSpeedOverridesEmptyText)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("episodeSpeedOverridesEmptyText")
                } else {
                    ForEach(model.visibleEpisodeSpeedOverrideRows) { row in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.title)
                                    .lineLimit(1)
                                Text(model.episodeSpeedDetailText(row))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Picker("Speed", selection: Binding(
                                get: { row.rate },
                                set: { model.setEpisodeSpeedOverride($0, for: row.trackID) }
                            )) {
                                ForEach(EpisodeSpeedOverrideLog.presetRates, id: \.self) { rate in
                                    Text(EpisodeSpeedOverrideLog.rateText(rate)).tag(rate)
                                }
                                if !EpisodeSpeedOverrideLog.presetRates.contains(row.rate) {
                                    Text(EpisodeSpeedOverrideLog.rateText(row.rate)).tag(row.rate)
                                }
                            }
                            .frame(width: 90)
                            .accessibilityIdentifier("episodeSpeedOverrideRatePicker")
                            Button("Play") { model.playEpisodeSpeedOverrideTrack(row.trackID) }
                            Button("Remove") { model.clearEpisodeSpeedOverride(for: row.trackID) }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .frame(minWidth: 640, minHeight: 420)
    }
}
