import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

struct ChapterInsightsMonitoring: ViewModifier {
    let player: PlayerViewModel

    func body(content: Content) -> some View {
        content
            .onAppear {
                player.chapterPlaylists.insights.startMonitoring(player: player)
            }
            .onDisappear {
                player.chapterPlaylists.insights.stopMonitoring()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                player.chapterPlaylists.insights.stopMonitoring()
            }
    }
}

struct ChapterInsightsLauncherButton: View {
    @ObservedObject var player: PlayerViewModel
    @State private var presented = false

    var body: some View {
        Button {
            player.chapterPlaylists.insights.connect(player: player)
            player.chapterPlaylists.insights.sample()
            presented = true
        } label: {
            Label("Chapter Insights", systemImage: "chart.bar")
        }
        .help("See chapter completion, playlist listening, and weekly goals")
        .accessibilityIdentifier("openChapterInsights")
        .sheet(isPresented: $presented) {
            ChapterInsightsView(
                player: player,
                model: player.chapterPlaylists.insights,
                close: { presented = false }
            )
        }
    }
}

struct ChapterInsightsView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: ChapterInsightsModel
    let close: () -> Void

    @State private var minutes = ""
    @State private var chapters = ""
    @State private var threshold = 90.0
    @State private var customStart = Date()
    @State private var customEnd = Date()
    @State private var confirmingClear = false
    @State private var confirmingRecovery = false
    @State private var unfinishedOnly = false

    var body: some View {
        let summary = model.summary
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Chapter Insights").font(.title2.weight(.semibold))
                Spacer()
                Toggle("Record Listening", isOn: Binding(
                    get: { model.state.recordingEnabled },
                    set: { model.setRecordingEnabled($0) }
                ))
                .toggleStyle(.switch)
                .disabled(model.loadFailed)
                Button("Done", action: close)
                    .keyboardShortcut(.cancelAction)
            }

            filters

            if let error = model.errorText {
                HStack {
                    Text(error).foregroundStyle(.red)
                    Spacer()
                    if model.loadFailed {
                        Button("Back Up and Reset…") { confirmingRecovery = true }
                    } else {
                        if model.hasUnsavedChanges {
                            Button("Retry Saving") { model.flush() }
                        }
                        Button("Dismiss") { model.dismissError() }
                    }
                }
                .font(.caption)
            }
            if let status = model.statusText {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 12) {
                        metric("Listening Time", ChapterInsights.duration(summary.listeningSeconds))
                        metric("Audio Covered", ChapterInsights.duration(summary.audioSeconds))
                        metric("Completed Chapters", "\(summary.completedChapters) / \(summary.chapters.count)")
                        metric("Completion Rate", "\(Int((summary.completionRate * 100).rounded()))%")
                    }

                    goals(summary)

                    if summary.chapters.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("No chapter listening recorded for these filters.")
                                .foregroundStyle(.secondary)
                            Button("Create Playlist of Unheard Chapters") {
                                model.createUnfinishedPlaylist(includeUnheard: true)
                            }
                            .disabled(player.library.isEmpty)
                        }
                        .padding(.vertical, 12)
                    } else {
                        dailyChart(summary)
                        episodeSection(summary)
                        playlistSection(summary)
                        chapterSection(summary)
                    }
                }
                .padding(.trailing, 4)
            }

            HStack {
                Button("Clear History…", role: .destructive) { confirmingClear = true }
                    .disabled(model.state.records.isEmpty || model.loadFailed)
                Spacer()
                Button("Export CSV…") { exportCSV() }
                    .disabled(summary.chapters.isEmpty)
            }
        }
        .padding(16)
        .frame(minWidth: 760, idealWidth: 880, minHeight: 540, idealHeight: 680)
        .onAppear {
            model.connect(player: player)
            minutes = String(model.state.weeklyMinutesGoal)
            chapters = String(model.state.weeklyChaptersGoal)
            threshold = model.state.completionThreshold * 100
            customEnd = model.state.customEnd ?? model.currentDate
            customStart = model.state.customStart
                ?? model.calendar.date(byAdding: .day, value: -6, to: model.currentDate)
                ?? model.currentDate
        }
        .onDisappear { model.flush() }
        .confirmationDialog("Clear all chapter listening history?", isPresented: $confirmingClear, titleVisibility: .visible) {
            Button("Clear History", role: .destructive) { model.clearHistory() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your weekly goals and filters will be kept.")
        }
        .confirmationDialog("Reset unreadable chapter insights?", isPresented: $confirmingRecovery, titleVisibility: .visible) {
            Button("Back Up and Reset", role: .destructive) { model.recoverUnreadableHistory() }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("Period", selection: Binding(
                    get: { model.state.period },
                    set: { value in
                        if model.setPeriod(value), value == .custom {
                            customStart = model.state.customStart ?? customStart
                            customEnd = model.state.customEnd ?? customEnd
                        }
                    }
                )) {
                    ForEach(ChapterInsightsPeriod.allCases) { period in
                        Text(period.title).tag(period)
                    }
                }
                .frame(maxWidth: 220)
                Picker("Source", selection: Binding(
                    get: { model.state.source },
                    set: { model.setSource($0) }
                )) {
                    ForEach(ChapterInsightsSource.allCases) { source in
                        Text(source.title).tag(source)
                    }
                }
                .frame(maxWidth: 230)
                Picker("Episode", selection: Binding(
                    get: { model.state.trackFilter },
                    set: { model.setTrackFilter($0) }
                )) {
                    Text("All Episodes").tag(UUID?.none)
                    ForEach(model.episodes) { episode in
                        Text(episode.title).tag(Optional(episode.id))
                    }
                }
                .frame(maxWidth: 260)
                Button("Reset") { model.resetFilters() }
            }
            if model.state.period == .custom {
                HStack {
                    DatePicker("From", selection: $customStart, displayedComponents: .date)
                    DatePicker("To", selection: $customEnd, displayedComponents: .date)
                    Button("Apply Dates") {
                        model.setCustomRange(start: customStart, end: customEnd)
                    }
                    Spacer()
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .disabled(model.loadFailed)
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func goals(_ summary: ChapterInsightsSummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("This Week's Goals").font(.headline)
            let minuteGoal = Double(model.state.weeklyMinutesGoal * 60)
            HStack {
                Text("Listening")
                ProgressView(value: min(1, summary.weeklyListeningSeconds / minuteGoal))
                Text("\(ChapterInsights.duration(summary.weeklyListeningSeconds)) / \(model.state.weeklyMinutesGoal) min")
                    .monospacedDigit()
            }
            HStack {
                Text("Chapters")
                ProgressView(value: min(1, Double(summary.weeklyCompletedChapters) / Double(model.state.weeklyChaptersGoal)))
                Text("\(summary.weeklyCompletedChapters) / \(model.state.weeklyChaptersGoal)")
                    .monospacedDigit()
            }
            HStack {
                TextField("Minutes", text: $minutes)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 70)
                Text("minutes per week")
                TextField("Chapters", text: $chapters)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 70)
                Text("chapters per week")
                Spacer()
                Picker("Completed at", selection: $threshold) {
                    ForEach([50.0, 60.0, 70.0, 80.0, 90.0, 100.0], id: \.self) { value in
                        Text("\(Int(value))%").tag(value)
                    }
                }
                .frame(width: 180)
                Button("Save Goals") {
                    model.setGoals(minutes: minutes, chapters: chapters, thresholdPercent: threshold)
                }
            }
            Text("Weekly goals include all listening during the current calendar week.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .disabled(model.loadFailed)
    }

    private func dailyChart(_ summary: ChapterInsightsSummary) -> some View {
        let days = Array(summary.days.suffix(31))
        let maximum = max(1, days.map { $0.listeningSeconds }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 8) {
            Text(summary.days.count > 31 ? "Daily Listening (Latest 31 Recorded Days)" : "Daily Listening")
                .font(.headline)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(days) { day in
                    VStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.accentColor.opacity(day.listeningSeconds > 0 ? 0.85 : 0.15))
                            .frame(height: max(2, CGFloat(day.listeningSeconds / maximum) * 90))
                        if days.count <= 7 {
                            Text(String(day.id.suffix(5)))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .help("\(day.id): \(ChapterInsights.duration(day.listeningSeconds))")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(day.id), \(ChapterInsights.duration(day.listeningSeconds))")
                }
            }
            .frame(height: 112, alignment: .bottom)
        }
    }

    private func episodeSection(_ summary: ChapterInsightsSummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Episodes").font(.headline)
            ForEach(summary.episodes) { episode in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(episode.title).lineLimit(1)
                        Text("\(episode.completedChapters) of \(episode.chapters) started chapters completed")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    ProgressView(value: episode.coverage).frame(width: 140)
                    Text(ChapterInsights.duration(episode.listeningSeconds))
                        .monospacedDigit()
                        .frame(width: 110, alignment: .trailing)
                    Menu {
                        Button("Show Only This Episode") { model.setTrackFilter(episode.id) }
                        Button("Remove Episode History", role: .destructive) {
                            model.removeEpisodeHistory(episode.id)
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .fixedSize()
                }
            }
        }
    }

    private func playlistSection(_ summary: ChapterInsightsSummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Chapter Playlists").font(.headline)
            if summary.playlists.isEmpty {
                Text("No chapter playlists were played in this period.")
                    .foregroundStyle(.secondary)
            }
            ForEach(summary.playlists) { playlist in
                HStack {
                    Text(playlist.name)
                    if !player.chapterPlaylists.saved.playlists.contains(where: { $0.id == playlist.id }) {
                        Text("Deleted").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(playlist.completedChapters) / \(playlist.chapters) chapters completed")
                        .foregroundStyle(.secondary)
                    Text(ChapterInsights.duration(playlist.listeningSeconds))
                        .monospacedDigit()
                        .frame(width: 110, alignment: .trailing)
                }
            }
        }
    }

    private func chapterSection(_ summary: ChapterInsightsSummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Chapters").font(.headline)
                Spacer()
                Toggle("Unfinished Only", isOn: $unfinishedOnly).toggleStyle(.checkbox)
                Menu("Create Unfinished Playlist") {
                    Button("Started but Unfinished Chapters") {
                        model.createUnfinishedPlaylist()
                    }
                    Button("All Unheard and Unfinished Podcast Chapters") {
                        model.createUnfinishedPlaylist(includeUnheard: true)
                    }
                }
                .fixedSize()
            }
            ForEach(summary.chapters.filter { !unfinishedOnly || !$0.completed }) { chapter in
                HStack {
                    Image(systemName: chapter.completed ? "checkmark.circle.fill" : "circle.lefthalf.filled")
                        .foregroundStyle(chapter.completed ? Color.green : Color.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(chapter.title).lineLimit(1)
                        Text(chapter.episodeTitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text("\(Int((chapter.coverage * 100).rounded()))%")
                        .monospacedDigit()
                    Button(chapter.completed ? "Play Again" : "Continue") {
                        model.continueListening(chapter)
                    }
                    .disabled(!player.library.contains(where: { $0.id == chapter.trackID })
                              && player.currentTrack?.id != chapter.trackID)
                }
            }
        }
    }

    private func exportCSV() {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "Chapter Insights.csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        if panel.runModal() == .OK, let url = panel.url {
            model.exportCSV(to: url)
        }
    }
}
