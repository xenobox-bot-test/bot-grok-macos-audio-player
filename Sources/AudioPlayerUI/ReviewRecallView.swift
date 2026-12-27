import SwiftUI
import AudioPlayerCore

struct ReviewRecallView: View {
    @ObservedObject var replay: ReviewReplayModel
    let onClose: () -> Void
    var onInsights: (() -> Void)? = nil

    private enum Filter: String, CaseIterable, Identifiable {
        case due = "Due"
        case upcoming = "Upcoming"
        case suspended = "Suspended"
        var id: String { rawValue }
    }

    @State private var filter: Filter = .due
    @State private var selectedPlaylistOnly = false
    @State private var minutes = 0
    @State private var chosen: ReviewRecallKey?
    @State private var revealed = false
    @State private var deferred: [ReviewRecallKey] = []
    @State private var reviewedCount = 0
    @State private var excludeNewClips = false

    init(
        replay: ReviewReplayModel,
        initialMinutes: Int = 0,
        initialPlaylistOnly: Bool = false,
        excludeNewClips: Bool = false,
        onInsights: (() -> Void)? = nil,
        onClose: @escaping () -> Void
    ) {
        self.replay = replay
        self.onClose = onClose
        self.onInsights = onInsights
        _minutes = State(initialValue: initialMinutes)
        _selectedPlaylistOnly = State(initialValue: initialPlaylistOnly)
        _excludeNewClips = State(initialValue: excludeNewClips)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            content(at: replay.now)
        }
    }

    private func scopedItems() -> [ReviewRecallItem] {
        let all = replay.recallItems().filter { !excludeNewClips || !$0.isNew }
        guard selectedPlaylistOnly, let playlist = replay.playlist else { return all }
        let keys = Set(playlist.clips.map { ReviewRecallKey($0) })
        return all.filter { keys.contains($0.id) }
    }

    private func content(at date: Date) -> some View {
        let items = scopedItems()
        let session = ReviewRecallPlanner.session(items, at: date, minutes: minutes) {
            replay.isAvailable($0)
        }
        let due = ReviewRecallPlanner.due(items, at: date)
        let upcoming = ReviewRecallPlanner.upcoming(items, at: date)
        let suspended = items.filter { $0.isSuspended }
        let active = activeItem(session)

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Spaced Repetition").font(.title3.bold())
                        Text("Recall each podcast moment before listening, then rate how well you remembered it.")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    if let onInsights {
                        Button("Weekly Insights") {
                            replay.endRecallPlayback()
                            onInsights()
                        }
                        .accessibilityIdentifier("reviewRecallInsightsButton")
                        .disabled(replay.annotationDraft != nil)
                    }
                    Button("Back to Playlist") {
                        replay.endRecallPlayback()
                        onClose()
                    }
                    .disabled(replay.annotationDraft != nil)
                }

                HStack {
                    Picker("Clips", selection: $selectedPlaylistOnly) {
                        Text("All Review Playlists").tag(false)
                        Text("Selected Playlist").tag(true)
                    }
                    .frame(width: 270)
                    .disabled(replay.annotationDraft != nil)
                    Picker("Listening Limit", selection: $minutes) {
                        Text("No Limit").tag(0)
                        Text("5 minutes").tag(5)
                        Text("10 minutes").tag(10)
                        Text("15 minutes").tag(15)
                        Text("30 minutes").tag(30)
                        if ![0, 5, 10, 15, 30].contains(minutes) {
                            Text("\(minutes) minutes").tag(minutes)
                        }
                    }
                    .frame(width: 220)
                    .disabled(replay.annotationDraft != nil)
                    Spacer()
                    Text("\(reviewedCount) reviewed this session")
                        .font(.caption).foregroundColor(.secondary)
                }

                if excludeNewClips {
                    HStack {
                        Text("Showing previously reviewed clips, as chosen in your reminder settings.")
                            .font(.caption).foregroundColor(.secondary)
                        Button("Include New Clips") {
                            excludeNewClips = false
                            resetSelection()
                        }
                    }
                }

                forecast(items, at: date)

                DisclosureGroup("Memory Cue Settings") {
                    ReviewHintSettingsView(replay: replay).padding(.top, 6)
                }
                .font(.callout)

                Picker("Reviews", selection: $filter) {
                    Text("Due (\(due.count))").tag(Filter.due)
                    Text("Upcoming (\(upcoming.count))").tag(Filter.upcoming)
                    Text("Suspended (\(suspended.count))").tag(Filter.suspended)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(replay.annotationDraft != nil)

                switch filter {
                case .due:
                    dueContent(session: session, due: due, active: active, upcoming: upcoming, date: date)
                case .upcoming:
                    if upcoming.isEmpty {
                        empty("No upcoming reviews. Rate a clip to schedule its next review.")
                    }
                    ForEach(upcoming) { item in
                        scheduleRow(item, date: date)
                    }
                case .suspended:
                    if suspended.isEmpty {
                        empty("No suspended clips. Suspend a clip when you no longer need to review it.")
                    }
                    ForEach(suspended) { item in
                        scheduleRow(item, date: date)
                    }
                }
            }
            .padding(.trailing, 6)
        }
        .onChange(of: selectedPlaylistOnly) { _ in resetSelection() }
        .onChange(of: minutes) { _ in resetSelection() }
        .onChange(of: active?.id) { _ in revealed = false }
    }

    private func activeItem(_ session: ReviewRecallSession) -> ReviewRecallItem? {
        if let chosen, let item = session.items.first(where: { $0.id == chosen }) {
            return item
        }
        return session.items.first(where: { !deferred.contains($0.id) }) ?? session.items.first
    }

    private func resetSelection() {
        replay.endRecallPlayback()
        chosen = nil
        revealed = false
        deferred = []
    }

    private func forecast(_ items: [ReviewRecallItem], at date: Date) -> some View {
        let days = ReviewRecallPlanner.forecast(items, at: date)
        let maximum = max(1, days.map(\.count).max() ?? 1)
        return VStack(alignment: .leading, spacing: 6) {
            Text("Next 7 Days").font(.headline)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(days) { day in
                    VStack(spacing: 3) {
                        Text("\(day.count)").font(.caption.bold()).monospacedDigit()
                        RoundedRectangle(cornerRadius: 3)
                            .fill(day.count == 0 ? Color.secondary.opacity(0.15) : Color.accentColor.opacity(0.7))
                            .frame(height: max(3, 36 * CGFloat(day.count) / CGFloat(maximum)))
                        Text(day.id == 0 ? "Today" : day.date.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.caption2).foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .help("About \(ReviewReplayTime.format(day.listeningTime.rounded(.up))) of listening")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(day.date.formatted(date: .abbreviated, time: .omitted)), \(day.count) reviews")
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(8)
    }

    @ViewBuilder
    private func dueContent(
        session: ReviewRecallSession,
        due: [ReviewRecallItem],
        active: ReviewRecallItem?,
        upcoming: [ReviewRecallItem],
        date: Date
    ) -> some View {
        if let active {
            Text("\(session.items.count) \(session.items.count == 1 ? "clip" : "clips") in this session, about \(ReviewReplayTime.format(session.listeningTime.rounded(.up))) of listening")
                .font(.caption).foregroundColor(.secondary)
            card(active, session: session, date: date)
            if session.items.count > 1 {
                Text("Also Due").font(.headline)
                ForEach(session.items.filter { $0.id != active.id }) { item in
                    Button {
                        replay.endRecallPlayback()
                        chosen = item.id
                        revealed = false
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.clip.source.episodeTitle)
                                Text("\(ReviewReplayTime.format(item.clip.start)) to \(ReviewReplayTime.format(item.clip.end)), \(item.playlistTitle)")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            ReviewCueBadge(state: replay.saved, key: item.id)
                            Text(item.status(at: date)).font(.caption)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(8)
                    .background(Color.secondary.opacity(0.04))
                    .cornerRadius(5)
                    .disabled(replay.annotationDraft != nil)
                }
            }
        } else if due.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Label("You are caught up", systemImage: "checkmark.circle").font(.headline)
                if let next = upcoming.first, let nextDate = next.schedule?.dueAt {
                    Text("Next review: \(nextDate.formatted(date: .abbreviated, time: .shortened))")
                        .foregroundColor(.secondary)
                } else {
                    Text("Add clips to a review playlist to start remembering what you hear.")
                        .foregroundColor(.secondary)
                }
            }
            .padding(.vertical, 20)
        } else {
            empty("No available clips fit this listening limit. Increase the limit to review longer clips.")
        }

        if session.excludedByLimit > 0 {
            Text("\(session.excludedByLimit) due clips are outside the listening limit")
                .font(.caption).foregroundColor(.secondary)
        }
        if session.unavailable > 0 {
            Text("Unavailable Audio").font(.headline)
            ForEach(due.filter { !replay.isAvailable($0.clip) }) { item in
                scheduleRow(item, date: date)
            }
        }
    }

    private func card(_ item: ReviewRecallItem, session: ReviewRecallSession, date: Date) -> some View {
        let playing = replay.isPlaying && replay.recallPlaybackKey == item.id
        let pausedHere = replay.recallPlaybackKey == item.id && !replay.isPlaying
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(item.status(at: date)).font(.caption.bold()).foregroundColor(.accentColor)
                Spacer()
                Text(item.playlistTitle).font(.caption).foregroundColor(.secondary)
            }
            Text(item.clip.source.episodeTitle).font(.title3.bold())
            Text("\(ReviewReplayTime.format(item.clip.start)) to \(ReviewReplayTime.format(item.clip.end))")
                .font(.caption).foregroundColor(.secondary)
            Text("What do you remember from this part of the episode?")

            ReviewMemoryHintView(replay: replay, item: item, revealed: revealed)
                .id(item.id)

            HStack {
                Button {
                    _ = replay.toggleRecallPlayback(item.id)
                } label: {
                    Label(playing ? "Pause Clip" : (pausedHere ? "Resume Clip" : "Listen to Clip"),
                          systemImage: playing ? "pause.fill" : "play.fill")
                }
                .disabled(!replay.isAvailable(item.clip))
                .accessibilityIdentifier("reviewRecallPlayButton")
                if playing || pausedHere, let current = replay.currentClip {
                    ProgressView(value: current.progress).frame(maxWidth: 180)
                    Text(ReviewReplayTime.format(current.position)).font(.caption).monospacedDigit()
                }
                Spacer()
                Button(revealed ? "Hide Notes" : "Reveal Notes") {
                    revealed.toggle()
                }
                .accessibilityIdentifier("reviewRecallRevealButton")
                .disabled(replay.annotationDraft != nil)
            }

            if revealed {
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.clip.title).font(.headline)
                    if !item.clip.notes.isEmpty {
                        Text(item.clip.notes).textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Color.accentColor.opacity(0.07))
                .cornerRadius(6)
                ReviewAnnotationPanel(replay: replay, item: item)
                    .id(item.id)
            } else if replay.annotationDraft != nil {
                ReviewAnnotationPanel(replay: replay, item: item)
            }

            Divider()
            Text(revealed ? "How well did you remember this clip?" : "Reveal the notes to check your memory and rate your recall.")
                .font(.caption).foregroundColor(.secondary)
            HStack(spacing: 8) {
                ForEach(ReviewRecallRating.allCases) { rating in
                    Button {
                        finish(item) { replay.rateRecall(item.id, rating: rating) }
                    } label: {
                        VStack(spacing: 2) {
                            Text(rating.rawValue).fontWeight(.semibold)
                            Text(preview(item, rating: rating, date: date)).font(.caption)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .disabled(!revealed || replay.annotationDraft != nil)
                    .accessibilityIdentifier("reviewRecallRate\(rating.rawValue)")
                }
            }

            HStack {
                Button("Skip for Now") {
                    replay.endRecallPlayback()
                    var next = deferred
                    next.removeAll { $0 == item.id }
                    next.append(item.id)
                    let remaining = session.items.filter { !next.contains($0.id) }
                    if let following = remaining.first {
                        chosen = following.id
                        deferred = next
                    } else {
                        deferred = []
                        chosen = session.items.first(where: { $0.id != item.id })?.id
                    }
                    revealed = false
                }
                .disabled(session.items.count < 2 || replay.annotationDraft != nil)
                Button("Snooze 1 Day") {
                    finish(item, countsAsReview: false) { replay.snoozeRecall(item.id) }
                }
                .disabled(replay.annotationDraft != nil)
                Button("Suspend") {
                    finish(item, countsAsReview: false) { replay.setRecallSuspended(item.id, suspended: true) }
                }
                .disabled(replay.annotationDraft != nil)
                Spacer()
                if let schedule = item.schedule, schedule.reviewCount > 0 {
                    Text("\(schedule.reviewCount) reviews, \(schedule.lapses) forgotten")
                        .font(.caption).foregroundColor(.secondary)
                }
            }

            if let history = item.schedule?.history, !history.isEmpty, revealed {
                DisclosureGroup("Recent Recall History") {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(history.reversed())) { attempt in
                            HStack {
                                Text(attempt.date.formatted(date: .abbreviated, time: .shortened))
                                Spacer()
                                Text(attempt.rating.rawValue)
                            }
                            .font(.caption)
                        }
                    }
                    .padding(.top, 4)
                }
                .font(.caption)
            }
        }
        .padding(14)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(8)
        .disabled(!replay.canEdit)
    }

    private func preview(_ item: ReviewRecallItem, rating: ReviewRecallRating, date: Date) -> String {
        guard let next = try? (item.schedule ?? ReviewRecallSchedule()).rated(rating, at: date),
              let due = next.dueAt else { return "" }
        return ReviewRecallSchedule.describe(seconds: due.timeIntervalSince(date))
    }

    private func finish(_ item: ReviewRecallItem, countsAsReview: Bool = true, action: () -> Bool) {
        guard action() else { return }
        if countsAsReview { reviewedCount += 1 }
        deferred.removeAll { $0 == item.id }
        chosen = nil
        revealed = false
    }

    private func scheduleRow(_ item: ReviewRecallItem, date: Date) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.clip.title).fontWeight(.medium)
                Text("\(item.clip.source.episodeTitle), \(item.playlistTitle)")
                    .font(.caption).foregroundColor(.secondary)
                ReviewCueBadge(state: replay.saved, key: item.id)
                if let due = item.schedule?.dueAt, !item.isSuspended {
                    Text("\(item.status(at: date)), \(due.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption).foregroundColor(.secondary)
                }
                if !replay.isAvailable(item.clip) {
                    Text("Audio unavailable").font(.caption).foregroundColor(.orange)
                }
            }
            Spacer()
            if item.isSuspended {
                Button("Resume") { _ = replay.setRecallSuspended(item.id, suspended: false) }
            } else {
                if !item.isDue(at: date) {
                    Button("Review Now") {
                        if replay.reviewRecallNow(item.id) {
                            chosen = item.id
                            revealed = false
                            filter = .due
                        }
                    }
                    Button("Snooze 1 Day") { _ = replay.snoozeRecall(item.id) }
                }
                Button("Suspend") { _ = replay.setRecallSuspended(item.id, suspended: true) }
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.04))
        .cornerRadius(5)
        .disabled(!replay.canEdit)
    }

    private func empty(_ text: String) -> some View {
        Text(text).foregroundColor(.secondary).padding(.vertical, 20)
    }
}
