import SwiftUI
import AudioPlayerCore

struct ReviewInsightsView: View {
    @ObservedObject var replay: ReviewReplayModel
    let onClose: () -> Void

    @State private var playlistID: UUID?
    @State private var weeksAgo = 0
    @State private var selectedDay: Int?
    @State private var revealedKey: ReviewRecallKey?
    @State private var showsSettings = false
    @State private var showsRecovered = false
    @State private var cueFilter: ReviewCueFilter = .all

    private var scope: UUID? {
        guard let playlistID, replay.saved.playlists.contains(where: { $0.id == playlistID }) else {
            return nil
        }
        return playlistID
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Weekly Review Insights").font(.title3.bold())
                            Text("See what you remembered and practice the clips you often forget.")
                                .font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Button("Back to Playlist") {
                            replay.endRecallPlayback()
                            onClose()
                        }
                        .disabled(replay.annotationDraft != nil)
                    }
                    if let drill = replay.saved.insights?.drill {
                        drillContent(drill)
                    } else {
                        dashboard
                    }
                }
                .padding(.trailing, 6)
            }
        }
    }

    @ViewBuilder
    private var dashboard: some View {
        let report = replay.insightReport(playlistID: scope, weeksAgo: weeksAgo)
        let preferences = replay.saved.insightData().preferences
        let plan = replay.focusedDrillPlan(playlistID: scope)

        HStack {
            Picker("Playlist", selection: Binding<UUID?>(
                get: { scope },
                set: {
                    playlistID = $0
                    selectedDay = nil
                }
            )) {
                Text("All Review Playlists").tag(UUID?.none)
                ForEach(replay.saved.playlists) { playlist in
                    Text(playlist.title).tag(Optional(playlist.id))
                }
            }
            .frame(maxWidth: 300)
            .disabled(replay.annotationDraft != nil)
            Spacer()
            Button {
                weeksAgo = min(52, weeksAgo + 1)
                selectedDay = nil
            } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(weeksAgo >= 52)
            .help("Previous 7 days")
            .accessibilityLabel("Previous 7 days")
            Text(periodTitle(report)).font(.caption).monospacedDigit()
            Button {
                weeksAgo = max(0, weeksAgo - 1)
                selectedDay = nil
            } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(weeksAgo == 0)
            .help("Next 7 days")
            .accessibilityLabel("Next 7 days")
        }

        HStack(alignment: .top, spacing: 8) {
            metric("Reviews", value: "\(report.total)",
                   detail: "\(report.uniqueClips) different clips")
            metric("Retention", value: percent(report.retention),
                   detail: comparison(report))
            metric("Forgotten", value: "\(report.count(.again))",
                   detail: "\(report.lapses) after previously remembering")
            metric("Current Streak", value: days(report.currentStreak),
                   detail: "Longest: \(days(report.longestStreak))")
        }

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Today's Goal").font(.headline)
                Spacer()
                Text("\(report.todayCount) of \(preferences.dailyGoal) reviews")
                    .font(.caption).monospacedDigit()
            }
            ProgressView(value: min(1, Double(report.todayCount) / Double(max(1, preferences.dailyGoal))))
            Text("\(report.goalDays) of 7 days in this period reached your daily goal. \(report.focused) reviews were in focused drills.")
                .font(.caption).foregroundColor(.secondary)
        }
        .padding(10)
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(8)

        dailyChart(report, preferences: preferences)

        ReviewCueCoverageView(replay: replay, playlistID: scope, weeksAgo: weeksAgo)

        if let draft = replay.annotationDraft,
           !draft.openedFromCoverage,
           !replay.saved.filterDifficultClips(report.difficult, by: cueFilter).contains(where: { $0.id == draft.key }) {
            if let item = dashboardAnnotationItem(draft) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.clip.title).font(.headline)
                    ReviewAnnotationPanel(replay: replay, item: item, display: .editorOnly)
                }
            } else {
                HStack {
                    Text("The clip you were editing is no longer available.")
                    Spacer()
                    Button("Discard Edit") { replay.cancelAnnotation() }
                }
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Difficult Clips").font(.headline)
                    Text("\(plan.items.count) clips ready, about \(ReviewReplayTime.format(plan.listeningTime.rounded(.up))) of listening")
                        .font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Button {
                    revealedKey = nil
                    _ = replay.startFocusedDrill(playlistID: scope)
                } label: {
                    Label("Start Focused Drill", systemImage: "target")
                }
                .buttonStyle(.borderedProminent)
                .disabled(plan.items.isEmpty || !replay.canEdit || replay.annotationDraft != nil)
                .accessibilityIdentifier("reviewInsightsStartDrillButton")
            }

            if plan.unavailable > 0 || plan.suspended > 0 || plan.excludedByLimit > 0 {
                Text("Left out: \(plan.unavailable) unavailable, \(plan.suspended) suspended, \(plan.excludedByLimit) beyond session limits")
                    .font(.caption).foregroundColor(.secondary)
            }

            DisclosureGroup("Drill Settings and Daily Goal", isExpanded: $showsSettings) {
                settings(preferences).padding(.top, 8)
            }
            .font(.callout)

            if report.difficult.isEmpty {
                Text(report.total == 0 && replay.saved.insightData().events.isEmpty
                     ? "Rate clips in Spaced Repetition to build your weekly insights."
                     : "No difficult clips need extra practice right now.")
                    .foregroundColor(.secondary)
                    .padding(.vertical, 8)
            } else {
                Picker("Memory Cues", selection: $cueFilter) {
                    ForEach(ReviewCueFilter.allCases) { filter in
                        Text("\(filter.rawValue) (\(replay.saved.filterDifficultClips(report.difficult, by: filter).count))")
                            .tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("reviewInsightsCueFilter")
                .disabled(replay.annotationDraft != nil)

                let filtered = replay.saved.filterDifficultClips(report.difficult, by: cueFilter)
                if filtered.isEmpty {
                    Text(cueFilter == .withCue
                         ? "No difficult clips have a memory cue yet."
                         : "Every difficult clip has a memory cue.")
                        .foregroundColor(.secondary)
                        .padding(.vertical, 8)
                }
                ForEach(filtered) { difficult in
                    difficultRow(difficult)
                }
            }

            if !report.recovered.isEmpty {
                DisclosureGroup("Recovered Clips (\(report.recovered.count))", isExpanded: $showsRecovered) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("These clips were remembered well in their last three reviews.")
                            .font(.caption).foregroundColor(.secondary)
                        ForEach(report.recovered) { recovered in
                            HStack {
                                Text(recovered.item.clip.title)
                                ReviewCueBadge(state: replay.saved, key: recovered.id)
                                Spacer()
                                Text(recovered.item.clip.source.episodeTitle)
                                    .foregroundColor(.secondary)
                                Button("Edit Notes and Cue") {
                                    _ = replay.beginAnnotation(recovered.item)
                                }
                                .disabled(!replay.canEdit || replay.annotationDraft != nil)
                            }
                            .font(.caption)
                        }
                    }
                    .padding(.top, 6)
                }
            }
        }
    }

    private func periodTitle(_ report: ReviewInsightReport) -> String {
        guard let first = report.days.first, let last = report.days.last else { return "" }
        return first.date.formatted(.dateTime.month(.abbreviated).day()) + " – " +
            last.date.formatted(.dateTime.month(.abbreviated).day())
    }

    private func metric(_ title: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundColor(.secondary)
            Text(value).font(.title2.bold()).monospacedDigit()
            Text(detail).font(.caption2).foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .topLeading)
        .padding(10)
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(8)
        .accessibilityElement(children: .combine)
    }

    private func percent(_ value: Double?) -> String {
        guard let value else { return "No data" }
        return "\(Int((value * 100).rounded()))%"
    }

    private func days(_ count: Int) -> String {
        count == 1 ? "1 day" : "\(count) days"
    }

    private func comparison(_ report: ReviewInsightReport) -> String {
        guard let change = report.retentionChange else {
            return "Previous 7 days: \(percent(report.previousRetention))"
        }
        let points = Int((change * 100).rounded())
        if points == 0 { return "Same as previous 7 days" }
        return points > 0 ? "Up \(points) points from previous 7 days" : "Down \(-points) points from previous 7 days"
    }

    private func color(_ rating: ReviewRecallRating) -> Color {
        switch rating {
        case .again: return .red
        case .hard: return .orange
        case .good: return .blue
        case .easy: return .green
        }
    }

    private func dailyChart(_ report: ReviewInsightReport, preferences: ReviewInsightPreferences) -> some View {
        let maximum = max(1, report.days.map(\.total).max() ?? 1)
        let chosen = selectedDay.flatMap { index in report.days.first(where: { $0.id == index }) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Daily Ratings").font(.headline)
                Spacer()
                ForEach(ReviewRecallRating.allCases) { rating in
                    HStack(spacing: 3) {
                        Circle().fill(color(rating)).frame(width: 7, height: 7)
                        Text(rating.rawValue).font(.caption2)
                    }
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(report.days) { day in
                    Button {
                        selectedDay = selectedDay == day.id ? nil : day.id
                    } label: {
                        VStack(spacing: 3) {
                            Text("\(day.total)").font(.caption.bold()).monospacedDigit()
                            VStack(spacing: 0) {
                                Spacer(minLength: 0)
                                if day.total == 0 {
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(Color.secondary.opacity(0.15))
                                        .frame(height: 3)
                                } else {
                                    ForEach(ReviewRecallRating.allCases) { rating in
                                        Rectangle()
                                            .fill(color(rating))
                                            .frame(height: 64 * CGFloat(day.count(rating)) / CGFloat(maximum))
                                    }
                                }
                            }
                            .frame(height: 64)
                            Text(day.date.formatted(.dateTime.weekday(.abbreviated)))
                                .font(.caption2).foregroundColor(.secondary)
                            Image(systemName: day.total >= preferences.dailyGoal ? "checkmark.circle.fill" : "circle")
                                .font(.caption2)
                                .foregroundColor(day.total >= preferences.dailyGoal ? .green : .secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .background(selectedDay == day.id ? Color.accentColor.opacity(0.12) : Color.clear)
                        .cornerRadius(5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(day.date.formatted(date: .abbreviated, time: .omitted)), \(day.total) reviews")
                }
            }

            HStack(spacing: 12) {
                Text(chosen.map { $0.date.formatted(date: .abbreviated, time: .omitted) } ?? "All 7 days")
                    .fontWeight(.semibold)
                ForEach(ReviewRecallRating.allCases) { rating in
                    let count = chosen?.count(rating) ?? report.count(rating)
                    Text("\(rating.rawValue): \(count)")
                }
                Spacer()
                if chosen != nil {
                    Button("Show All Days") { selectedDay = nil }
                        .buttonStyle(.link)
                }
            }
            .font(.caption)

            if let chosen {
                Text(chosen.total == 0
                     ? "No reviews on this day."
                     : "Retention: \(percent(Double(chosen.remembered) / Double(chosen.total))). \(chosen.focused) focused drill reviews.")
                    .font(.caption).foregroundColor(.secondary)
            }
            Text("Retention counts Hard, Good and Easy as remembered. Select a day to see its ratings.")
                .font(.caption2).foregroundColor(.secondary)
        }
        .padding(10)
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(8)
    }

    private func preference<Value>(_ path: WritableKeyPath<ReviewInsightPreferences, Value>) -> Binding<Value> {
        Binding<Value>(
            get: { replay.saved.insightData().preferences[keyPath: path] },
            set: { value in
                var updated = replay.saved.insightData().preferences
                updated[keyPath: path] = value
                _ = replay.updateInsightPreferences(updated)
            }
        )
    }

    private func settings(_ preferences: ReviewInsightPreferences) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Stepper(
                "Daily goal: \(preferences.dailyGoal) reviews",
                value: preference(\.dailyGoal),
                in: 1...200
            )
            Stepper(
                "Mark as frequently forgotten after \(preferences.leechThreshold) Again ratings",
                value: preference(\.leechThreshold),
                in: 1...10
            )
            Stepper(
                "Clips per drill: \(preferences.maximumClips)",
                value: preference(\.maximumClips),
                in: 1...50
            )
            Picker("Drill Listening Limit", selection: preference(\.listeningMinutes)) {
                Text("No Limit").tag(0)
                Text("5 minutes").tag(5)
                Text("10 minutes").tag(10)
                Text("15 minutes").tag(15)
                Text("30 minutes").tag(30)
                if ![0, 5, 10, 15, 30].contains(preferences.listeningMinutes) {
                    Text("\(preferences.listeningMinutes) minutes").tag(preferences.listeningMinutes)
                }
            }
            .frame(maxWidth: 320)
            Toggle("Repeat clips rated Again or Hard once at the end of the drill",
                   isOn: preference(\.repeatMissed))
        }
        .disabled(!replay.canEdit)
    }

    private func difficultRow(_ difficult: ReviewDifficultClip) -> some View {
        let item = difficult.item
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(item.clip.title).fontWeight(.medium)
                    if difficult.isLeech {
                        Label("Frequently Forgotten", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundColor(.orange)
                    }
                    ReviewCueBadge(state: replay.saved, key: item.id, showMissing: true)
                }
                if let cue = replay.saved.memoryCue(for: item.id) {
                    Text(cue.text)
                        .font(.callout)
                        .textSelection(.enabled)
                }
                Text("\(item.clip.source.episodeTitle), \(item.playlistTitle)")
                    .font(.caption).foregroundColor(.secondary)
                Text("\(difficult.forgotten) Again, \(difficult.hard) Hard, \(difficult.reviews) reviews")
                    .font(.caption).foregroundColor(.secondary)
                HStack(spacing: 4) {
                    Text("Recent:").font(.caption2).foregroundColor(.secondary)
                    ForEach(Array(difficult.recentRatings.enumerated()), id: \.offset) { entry in
                        Text(entry.element.rawValue)
                            .font(.caption2)
                            .foregroundColor(color(entry.element))
                    }
                }
                if !replay.isAvailable(item.clip) {
                    Text("Audio unavailable").font(.caption).foregroundColor(.orange)
                }
                ReviewAnnotationPanel(replay: replay, item: item, compact: true, display: .list)
            }
            Spacer()
            if item.isSuspended {
                Button("Resume") {
                    _ = replay.resumeDifficultClip(item.id)
                }
            } else {
                Button("Practice") {
                    revealedKey = nil
                    _ = replay.startFocusedDrill(playlistID: scope, only: item.id)
                }
                .disabled(!replay.isAvailable(item.clip) || exceedsLimit(item) || replay.annotationDraft != nil)
                .help(exceedsLimit(item) ? "Increase the drill listening limit to practice this clip" : "Practice this clip now")
                Button("Suspend") {
                    _ = replay.setRecallSuspended(item.id, suspended: true)
                }
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.04))
        .cornerRadius(5)
        .disabled(!replay.canEdit)
    }

    private func dashboardAnnotationItem(_ draft: ReviewAnnotationDraft) -> ReviewRecallItem? {
        for playlist in replay.saved.playlists where playlist.id == draft.location.playlistID {
            if let clip = playlist.clips.first(where: { $0.id == draft.location.clipID && ReviewRecallKey($0) == draft.key }) {
                return ReviewRecallItem(
                    playlistID: playlist.id,
                    playlistTitle: playlist.title,
                    clip: clip,
                    schedule: replay.saved.recallSchedule(for: clip),
                    speed: playlist.effectiveSpeed(for: clip, defaultSpeed: replay.defaultSpeed)
                )
            }
        }
        return nil
    }

    private func exceedsLimit(_ item: ReviewRecallItem) -> Bool {
        let minutes = replay.saved.insightData().preferences.listeningMinutes
        return minutes > 0 && item.listeningTime > Double(minutes) * 60
    }

    @ViewBuilder
    private func drillContent(_ drill: ReviewDrillSession) -> some View {
        let current = replay.saved.currentDrillItem(defaultSpeed: replay.defaultSpeed)
        let remaining = remainingItems(drill)
        let completed = drill.initialKeys.filter { key in
            !remaining.contains(where: { $0.id == key })
        }.count

        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("Focused Drill").font(.headline)
                Text("\(completed) of \(drill.initialKeys.count) clips finished, \(drill.answers.count) ratings")
                    .font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            Button("Undo Last Rating") {
                if replay.undoFocusedDrill() { revealedKey = nil }
            }
            .disabled(!replay.saved.canUndoFocusedDrill() || !replay.canEdit)
            .accessibilityIdentifier("reviewDrillUndoButton")
            Button(current == nil ? "Back to Insights" : "End Drill") {
                if replay.endFocusedDrill() { revealedKey = nil }
            }
            .disabled(!replay.canEdit || replay.annotationDraft != nil)
        }
        ProgressView(value: Double(completed), total: Double(max(1, drill.initialKeys.count)))

        if let current {
            drillCard(current, drill: drill, remaining: remaining.count)
            if remaining.count > 1 {
                Text("Up Next").font(.headline)
                ForEach(remaining.filter { $0.id != current.id }) { item in
                    HStack {
                        Text(item.clip.source.episodeTitle)
                        ReviewCueBadge(state: replay.saved, key: item.id)
                        Spacer()
                        Text("\(ReviewReplayTime.format(item.clip.start)) to \(ReviewReplayTime.format(item.clip.end))")
                            .foregroundColor(.secondary)
                    }
                    .font(.caption)
                }
            }
        } else {
            summary(drill)
        }
    }

    private func remainingItems(_ drill: ReviewDrillSession) -> [ReviewRecallItem] {
        drill.queue.compactMap { key in
            guard let item = replay.saved.drillItem(for: key, defaultSpeed: replay.defaultSpeed),
                  !item.isSuspended else { return nil }
            return item
        }
    }

    private func drillCard(_ item: ReviewRecallItem, drill: ReviewDrillSession, remaining: Int) -> some View {
        let revealed = revealedKey == item.id
        let playing = replay.isPlaying && replay.recallPlaybackKey == item.id
        let pausedHere = replay.recallPlaybackKey == item.id && !replay.isPlaying
        let retry = drill.answers.contains(where: { $0.key == item.id })
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(retry ? "Second Attempt" : "Practice Recall")
                    .font(.caption.bold()).foregroundColor(.accentColor)
                Spacer()
                Text(item.playlistTitle).font(.caption).foregroundColor(.secondary)
            }
            Text(item.clip.source.episodeTitle).font(.title3.bold())
            Text("\(ReviewReplayTime.format(item.clip.start)) to \(ReviewReplayTime.format(item.clip.end))")
                .font(.caption).foregroundColor(.secondary)
            Text("Try to remember this part of the episode, then listen and check your notes.")

            ReviewMemoryHintView(replay: replay, item: item, revealed: revealed)
                .id("\(drill.id.uuidString)-\(drill.answers.count)")

            HStack {
                Button {
                    _ = replay.toggleFocusedDrillPlayback(item.id)
                } label: {
                    Label(playing ? "Pause Clip" : (pausedHere ? "Resume Clip" : "Listen to Clip"),
                          systemImage: playing ? "pause.fill" : "play.fill")
                }
                .disabled(!replay.isAvailable(item.clip))
                .accessibilityIdentifier("reviewDrillPlayButton")
                if playing || pausedHere, let current = replay.currentClip {
                    ProgressView(value: current.progress).frame(maxWidth: 180)
                    Text(ReviewReplayTime.format(current.position)).font(.caption).monospacedDigit()
                }
                Spacer()
                Button(revealed ? "Hide Notes" : "Reveal Notes") {
                    revealedKey = revealed ? nil : item.id
                }
                .accessibilityIdentifier("reviewDrillRevealButton")
                .disabled(replay.annotationDraft != nil)
            }

            if revealed {
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.clip.title).font(.headline)
                    if !item.clip.notes.isEmpty {
                        Text(item.clip.notes).textSelection(.enabled)
                    }
                    if let history = item.schedule?.history, !history.isEmpty {
                        Text("Recent ratings: " + history.suffix(5).map { $0.rating.rawValue }.joined(separator: ", "))
                            .font(.caption).foregroundColor(.secondary)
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
            HStack(spacing: 8) {
                ForEach(ReviewRecallRating.allCases) { rating in
                    Button {
                        if replay.rateFocusedDrill(item.id, rating: rating) {
                            revealedKey = nil
                        }
                    } label: {
                        VStack(spacing: 2) {
                            Text(rating.rawValue).fontWeight(.semibold)
                            Text(preview(item, rating: rating)).font(.caption)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .disabled(!revealed || replay.annotationDraft != nil)
                    .accessibilityIdentifier("reviewDrillRate\(rating.rawValue)")
                }
            }
            if !revealed {
                Text("Reveal the notes to rate your recall.")
                    .font(.caption).foregroundColor(.secondary)
            }

            HStack {
                Button("Skip for Now") {
                    if replay.skipFocusedDrill(item.id) { revealedKey = nil }
                }
                .disabled(remaining < 2 || replay.annotationDraft != nil)
                Button("Remove from Drill") {
                    if replay.skipFocusedDrill(item.id, remove: true) { revealedKey = nil }
                }
                .disabled(replay.annotationDraft != nil)
                Spacer()
                Button("Suspend Clip") {
                    if replay.skipFocusedDrill(item.id, suspend: true) { revealedKey = nil }
                }
                .disabled(replay.annotationDraft != nil)
            }
        }
        .padding(14)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(8)
        .disabled(!replay.canEdit)
    }

    private func preview(_ item: ReviewRecallItem, rating: ReviewRecallRating) -> String {
        let date = replay.now
        guard let next = try? (item.schedule ?? ReviewRecallSchedule()).rated(rating, at: date),
              let due = next.dueAt else { return "" }
        return ReviewRecallSchedule.describe(seconds: due.timeIntervalSince(date))
    }

    private func summary(_ drill: ReviewDrillSession) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Focused Drill Complete", systemImage: "checkmark.circle")
                .font(.title3.bold())
            Text("\(drill.answers.count) ratings, \(drill.rememberedCount) remembered, \(drill.removed.count) removed or suspended.")
                .foregroundColor(.secondary)
            ForEach(drill.initialKeys, id: \.self) { key in
                if let item = replay.saved.drillItem(for: key, defaultSpeed: replay.defaultSpeed) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(item.clip.title).fontWeight(.medium)
                                ReviewCueBadge(state: replay.saved, key: key, showMissing: drill.finalMissedKeys.contains(key))
                            }
                            Text(item.status(at: replay.now)).font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Text(answerText(drill, key: key)).font(.caption)
                    }
                    if drill.finalMissedKeys.contains(key) || replay.annotationDraft?.key == key {
                        ReviewAnnotationPanel(replay: replay, item: item, compact: true)
                    }
                    Divider()
                }
            }
            if !drill.finalMissedKeys.isEmpty {
                Text("\(drill.finalMissedKeys.count) clips were still difficult on their last attempt.")
                    .font(.caption).foregroundColor(.orange)
            }
            let plan = replay.focusedDrillPlan(playlistID: drill.playlistID.flatMap { id in
                replay.saved.playlists.contains(where: { $0.id == id }) ? id : nil
            })
            Button("Start Another Focused Drill") {
                let selected = drill.playlistID.flatMap { id in
                    replay.saved.playlists.contains(where: { $0.id == id }) ? id : nil
                }
                if replay.startFocusedDrill(playlistID: selected) {
                    revealedKey = nil
                }
            }
            .disabled(plan.items.isEmpty || !replay.canEdit || replay.annotationDraft != nil)
        }
        .padding(14)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(8)
    }

    private func answerText(_ drill: ReviewDrillSession, key: ReviewRecallKey) -> String {
        let ratings = drill.answers.filter { $0.key == key }.map { $0.rating.rawValue }
        if drill.removed.contains(key) {
            return (ratings + ["Removed or suspended"]).joined(separator: ", ")
        }
        return ratings.joined(separator: ", ")
    }
}
