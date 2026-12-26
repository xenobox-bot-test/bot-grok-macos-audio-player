import SwiftUI
import AudioPlayerCore

public struct SeriesTrackerView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void

    @State private var newSeriesName = ""
    @State private var newSeriesNote = ""
    @State private var selectedTrackIDs = Set<UUID>()
    @State private var expandedArcIDs = Set<UUID>()

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerBar
            filterBar

            if let errorText = model.seriesTrackerErrorText {
                Text(errorText)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.1))
                    .cornerRadius(6)
            }

            if let statusText = model.seriesTrackerStatusText {
                Text(statusText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !model.seriesAutoSuggestions.isEmpty {
                        suggestionsBox
                    }
                    createSeriesBox
                    trackedSeriesList
                }
            }
        }
        .padding(18)
        .frame(minWidth: 700, minHeight: 560)
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Episode Series & Arc Tracker")
                    .font(.title2.bold())
                Text("\(model.allSeriesSummaries.count) tracked series")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Scan Multi-Part") {
                model.scanForMultiPartSeriesSuggestions()
            }
            Button("Copy Markdown") {
                model.copySeriesTrackerMarkdown()
            }
            Button("Done") {
                onClose()
            }
            .keyboardShortcut(.cancelAction)
        }
    }

    private var filterBar: some View {
        HStack(spacing: 10) {
            TextField("Search series...", text: $model.seriesTrackerSearchText)
                .textFieldStyle(.roundedBorder)
            Toggle(
                "Hide Completed",
                isOn: Binding(
                    get: { model.seriesTrackerPreferences.hideCompletedArcs },
                    set: { model.setSeriesHideCompleted($0) }
                )
            )
            Picker(
                "Sort",
                selection: Binding(
                    get: { model.seriesTrackerPreferences.sortOrder },
                    set: { model.setSeriesSortOrder($0) }
                )
            ) {
                ForEach(SeriesSortOrder.allCases) { order in
                    Text(order.displayName).tag(order)
                }
            }
            .labelsHidden()
            .frame(width: 170)
        }
    }

    private var suggestionsBox: some View {
        GroupBox("Detected Multi-Part Series") {
            VStack(spacing: 8) {
                ForEach(model.seriesAutoSuggestions) { suggestion in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(suggestion.suggestedName)
                                .font(.body.weight(.medium))
                            Text("\(suggestion.showName) • \(suggestion.trackIDs.count) episodes")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Track Series") {
                            _ = model.acceptSeriesSuggestion(suggestion)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    Divider()
                }
            }
            .padding(.top, 4)
        }
    }

    private var createSeriesBox: some View {
        GroupBox("Create New Series") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    TextField("Series name (e.g. Supernova in the East)", text: $newSeriesName)
                        .textFieldStyle(.roundedBorder)
                    TextField("Optional note", text: $newSeriesNote)
                        .textFieldStyle(.roundedBorder)
                    Button("Create") {
                        let orderedIDs = model.library.map(\.id).filter { selectedTrackIDs.contains($0) }
                        if model.createSeriesArc(name: newSeriesName, note: newSeriesNote, trackIDs: orderedIDs) != nil {
                            newSeriesName = ""
                            newSeriesNote = ""
                            selectedTrackIDs.removeAll()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
                if !model.library.isEmpty {
                    ScrollView(.horizontal, showsIndicators: true) {
                        HStack(spacing: 6) {
                            ForEach(model.library.prefix(20)) { track in
                                let isSelected = selectedTrackIDs.contains(track.id)
                                Button {
                                    if isSelected {
                                        selectedTrackIDs.remove(track.id)
                                    } else {
                                        selectedTrackIDs.insert(track.id)
                                    }
                                } label: {
                                    Text(model.displayTitle(for: track))
                                        .font(.caption)
                                        .lineLimit(1)
                                }
                                .buttonStyle(.bordered)
                                .tint(isSelected ? .accentColor : .secondary)
                            }
                        }
                    }
                }
            }
            .padding(.top, 4)
        }
    }

    private var trackedSeriesList: some View {
        GroupBox("Tracked Series") {
            let summaries = model.visibleSeriesSummaries
            if summaries.isEmpty {
                Text("No tracked series match the current filter.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 10) {
                    ForEach(summaries) { summary in
                        seriesCard(summary)
                        Divider()
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    private func seriesCard(_ summary: SeriesProgressSummary) -> some View {
        let isExpanded = expandedArcIDs.contains(summary.arc.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        if summary.arc.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                        Text(summary.arc.name)
                            .font(.headline)
                        Text(summary.status.displayName)
                            .font(.caption)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.12))
                            .cornerRadius(6)
                    }
                    if !summary.arc.note.isEmpty {
                        Text(summary.arc.note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text("\(summary.completedEpisodes)/\(summary.totalEpisodes) played (\(summary.completionPercent)%) • \(EpisodeSeriesAnalyzer.formatDuration(summary.remainingSeconds)) remaining")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Play Next") {
                    _ = model.playNextEpisodeInSeries(arcID: summary.arc.id)
                }
                .buttonStyle(.borderedProminent)
                .disabled(summary.nextTrackID == nil)

                Button("Queue Remaining") {
                    _ = model.queueRemainingEpisodesInSeries(arcID: summary.arc.id)
                }
                .buttonStyle(.bordered)
                .disabled(summary.remainingTrackIDs.isEmpty)

                Button {
                    model.toggleSeriesArcPinned(id: summary.arc.id)
                } label: {
                    Image(systemName: summary.arc.isPinned ? "pin.slash" : "pin")
                }
                .buttonStyle(.bordered)

                Button(isExpanded ? "Hide" : "Episodes") {
                    if isExpanded {
                        expandedArcIDs.remove(summary.arc.id)
                    } else {
                        expandedArcIDs.insert(summary.arc.id)
                    }
                }
                .buttonStyle(.bordered)

                Button(role: .destructive) {
                    model.deleteSeriesArc(id: summary.arc.id)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.bordered)
            }

            ProgressView(value: summary.completionFraction)

            if isExpanded {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(summary.arc.trackIDs.enumerated()), id: \.element) { index, trackID in
                        let trackTitle = model.displayTitle(forTrackID: trackID) ?? "Missing Episode"
                        HStack {
                            Text("\(index + 1). \(trackTitle)")
                                .font(.caption)
                            Spacer()
                            Button {
                                _ = model.moveSeriesTrack(arcID: summary.arc.id, from: index, to: max(0, index - 1))
                            } label: {
                                Image(systemName: "chevron.up")
                            }
                            .buttonStyle(.plain)
                            .disabled(index == 0)

                            Button {
                                _ = model.moveSeriesTrack(arcID: summary.arc.id, from: index, to: min(summary.arc.trackIDs.count - 1, index + 1))
                            } label: {
                                Image(systemName: "chevron.down")
                            }
                            .buttonStyle(.plain)
                            .disabled(index >= summary.arc.trackIDs.count - 1)

                            Button {
                                _ = model.removeTrackFromSeriesArc(trackID: trackID, arcID: summary.arc.id)
                            } label: {
                                Image(systemName: "xmark.circle")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.leading, 12)
            }
        }
    }
}
