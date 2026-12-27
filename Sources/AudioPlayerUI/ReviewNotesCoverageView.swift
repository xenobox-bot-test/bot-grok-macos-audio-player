import SwiftUI
import AudioPlayerCore

struct ReviewNotesCoverageView: View {
    @ObservedObject var replay: ReviewReplayModel
    @StateObject private var model: ReviewNotesCoverageModel
    let onClose: () -> Void

    init(replay: ReviewReplayModel, library: ReviewNotesLibraryModel, onClose: @escaping () -> Void) {
        self.replay = replay
        self.onClose = onClose
        _model = StateObject(wrappedValue: ReviewNotesCoverageModel(replay: replay, library: library))
    }

    var body: some View {
        let report = model.report
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Label("Notes and Cue Coverage", systemImage: "chart.bar.doc.horizontal")
                        .font(.title3.bold())
                    Text("See which episodes and tags still need clip notes, memory cues, or recall review.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("Done") { onClose() }
            }

            summaryCards(report.overall)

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
                    .accessibilityIdentifier("reviewNotesCoverageStatus")
            }

            HStack(spacing: 10) {
                Picker("View", selection: $model.tab) {
                    ForEach(ReviewNotesCoverageTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 200)
                Picker("Sort", selection: $model.sort) {
                    ForEach(ReviewNotesCoverageSort.allCases) { order in
                        Text(order.rawValue).tag(order)
                    }
                }
                .frame(maxWidth: 200)
                Spacer()
                if report.overall.untaggedCount > 0 {
                    Button("Untagged (\(report.overall.untaggedCount))") {
                        model.filterLibraryUntagged()
                        onClose()
                    }
                }
                if report.overall.needsAttentionCount > 0 {
                    Button {
                        if model.createNeedsAttentionPlaylist(scope: .all, play: true) != nil {
                            onClose()
                        }
                    } label: {
                        Label("Play Unfinished (\(report.overall.needsAttentionCount))", systemImage: "play.fill")
                    }
                    .disabled(!model.canCreatePlaylist)
                    .accessibilityIdentifier("reviewNotesCoveragePlayAllUnfinishedButton")
                }
            }
            .controlSize(.small)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if model.tab == .episodes {
                        if report.episodes.isEmpty {
                            emptyState("Add clips to a review playlist to track episode note coverage.")
                        } else {
                            ForEach(report.episodes) { item in
                                episodeRow(item)
                            }
                        }
                    } else {
                        if report.tags.isEmpty {
                            emptyState("Tag clips in the review notes library to compare coverage by tag.")
                        } else {
                            ForEach(report.tags) { item in
                                tagRow(item)
                            }
                        }
                    }
                }
                .padding(.trailing, 4)
            }
        }
        .padding(16)
        .frame(minWidth: 640, minHeight: 460)
    }

    private func summaryCards(_ summary: ReviewNotesCoverageSummary) -> some View {
        HStack(spacing: 10) {
            metricCard("Total Clips", value: "\(summary.totalClips)", detail: "\(summary.dueCount) due")
            metricCard("With Notes", value: model.percentageText(summary.notesRate), detail: "\(summary.withNotesCount) of \(summary.totalClips)")
            metricCard("With Cues", value: model.percentageText(summary.cueRate), detail: "\(summary.withCueCount) of \(summary.totalClips)")
            metricCard("Needs Attention", value: "\(summary.needsAttentionCount)", detail: "Missing notes or cue")
        }
    }

    private func metricCard(_ title: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundColor(.secondary)
            Text(value).font(.title3.bold())
            Text(detail).font(.caption2).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.08)))
    }

    private func episodeRow(_ item: ReviewNotesEpisodeCoverage) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.episodeTitle).font(.callout.weight(.medium))
                Text(item.show.isEmpty ? "Local Episode" : item.show)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                coverageLine(item.summary)
            }
            Spacer()
            Button("Filter") {
                model.filterLibrary(byEpisode: item.trackID)
                onClose()
            }
            if item.summary.needsAttentionCount > 0 {
                Button("Play Unfinished") {
                    if model.createNeedsAttentionPlaylist(scope: .episode(item.trackID), play: true) != nil {
                        onClose()
                    }
                }
                .disabled(!model.canCreatePlaylist)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.06)))
        .controlSize(.small)
    }

    private func tagRow(_ item: ReviewNotesTagCoverage) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("#\(item.tag)").font(.callout.weight(.medium))
                coverageLine(item.summary)
            }
            Spacer()
            Button("Filter") {
                model.filterLibrary(byTag: item.tag)
                onClose()
            }
            if item.summary.needsAttentionCount > 0 {
                Button("Play Unfinished") {
                    if model.createNeedsAttentionPlaylist(scope: .tag(item.tag), play: true) != nil {
                        onClose()
                    }
                }
                .disabled(!model.canCreatePlaylist)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.06)))
        .controlSize(.small)
    }

    private func coverageLine(_ summary: ReviewNotesCoverageSummary) -> some View {
        HStack(spacing: 8) {
            ProgressView(value: summary.completionRate)
                .frame(width: 90)
            Text("\(summary.totalClips) clips | Notes \(model.percentageText(summary.notesRate)) | Cues \(model.percentageText(summary.cueRate)) | \(summary.needsAttentionCount) unfinished | \(summary.dueCount) due")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }

    private func emptyState(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity)
            .padding(24)
    }
}
