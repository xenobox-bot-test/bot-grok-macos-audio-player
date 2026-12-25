import SwiftUI
import AudioPlayerCore

struct ListeningRecapView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void

    var body: some View {
        let report = model.currentListeningRecapReport
        VStack(spacing: 0) {
            HStack {
                Text("Listening Recap")
                    .font(.title2)
                Spacer()
                Button("Copy Recap") {
                    model.copyListeningRecapMarkdown()
                }
                .accessibilityIdentifier("listeningRecapCopyButton")
                Button("Done", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
            .padding()

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Picker("Period", selection: Binding(
                        get: { model.listeningRecapPreferences.period },
                        set: { model.setListeningRecapPeriod($0) }
                    )) {
                        ForEach(ListeningRecapPeriod.allCases) { period in
                            Text(period.title).tag(period)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("listeningRecapPeriodPicker")

                    Picker("Top Shows", selection: Binding(
                        get: { model.listeningRecapPreferences.topShowLimit },
                        set: { model.setListeningRecapTopShowLimit($0) }
                    )) {
                        ForEach(ListeningRecapBuilder.topShowLimitChoices, id: \.self) { limit in
                            Text("Top \(limit)").tag(limit)
                        }
                    }
                    .frame(width: 110)
                    .accessibilityIdentifier("listeningRecapLimitPicker")
                }

                Toggle("Include highlights when copying recap", isOn: Binding(
                    get: { model.listeningRecapPreferences.includeHighlightsInExport },
                    set: { model.setListeningRecapIncludeHighlightsInExport($0) }
                ))
                .toggleStyle(.checkbox)
                .accessibilityIdentifier("listeningRecapIncludeHighlightsToggle")

                Text(ListeningRecapBuilder.summaryText(report: report))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("listeningRecapSummary")
            }
            .padding(.horizontal)
            .padding(.bottom, 8)

            if let error = model.listeningRecapErrorText {
                Text(error)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.bottom, 4)
                    .accessibilityIdentifier("listeningRecapError")
            }

            if let status = model.listeningRecapStatusText {
                Text(status)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.bottom, 4)
                    .accessibilityIdentifier("listeningRecapStatus")
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if report.uniqueEpisodesCount > 0 {
                        HStack(spacing: 12) {
                            recapMetric(title: "Episodes", value: "\(report.uniqueEpisodesCount)")
                            recapMetric(title: "Total Time", value: ListeningRecapBuilder.formatDuration(report.estimatedListeningSeconds))
                            recapMetric(title: "Completed", value: "\(Int((report.completionRate * 100).rounded()))%")
                            recapMetric(title: "Active Days", value: "\(report.activeDayCount)")
                        }

                        HStack(spacing: 16) {
                            if let busiest = report.busiestWeekdayName {
                                Text("Busiest day: \(busiest)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if let tod = report.preferredTimeOfDay {
                                Text("Preferred time: \(tod.title)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text("Avg episode: \(ListeningRecapBuilder.formatDuration(report.averageEpisodeSeconds))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if !report.topShows.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Top Shows")
                                .font(.headline)
                            ForEach(Array(report.topShows.enumerated()), id: \.element.id) { index, show in
                                HStack {
                                    Text("\(index + 1). \(show.showName)")
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(ListeningRecapBuilder.formatDuration(show.estimatedSeconds)) · \(show.episodeCount) ep · \(Int((show.shareFraction * 100).rounded()))%")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    if !report.highlights.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Highlights")
                                .font(.headline)
                            ForEach(report.highlights) { item in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .lineLimit(1)
                                        Text(highlightDetail(for: item))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("Play") {
                                        model.playListeningRecapHighlight(trackID: item.trackID)
                                    }
                                    .accessibilityIdentifier("listeningRecapPlay-\(item.trackID.uuidString)")
                                }
                            }
                        }
                    }
                }
                .padding()
            }
        }
        .frame(minWidth: 660, minHeight: 500)
    }

    private func recapMetric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func highlightDetail(for item: ListeningRecapHighlight) -> String {
        var parts: [String] = []
        if let show = item.showName { parts.append(show) }
        if let rating = item.rating { parts.append("\(rating)/5") }
        if item.bookmarkCount > 0 { parts.append("\(item.bookmarkCount) bookmarks") }
        if item.playCount >= 2 { parts.append("\(item.playCount) plays") }
        return parts.joined(separator: " · ")
    }
}
