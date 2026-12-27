import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

private enum MonthlyReviewTab: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case episodes = "Episodes"
    case patterns = "Blockers and Themes"
    case planning = "Next Month"
    case trends = "Trends"

    var id: String { rawValue }
}

public struct MonthlyActionReviewView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var reviews: MonthlyActionReviewModel
    @ObservedObject private var weekly: WeeklyActionReviewModel
    @ObservedObject private var actions: PodcastActionModel
    private let initialMonth: ReviewMonth?
    private let onClose: () -> Void

    @State private var tab: MonthlyReviewTab = .overview
    @State private var confirmsRecovery = false
    @State private var confirmsFinalize = false
    @State private var replayMonth: ReviewMonth?
    @State private var replayMessage: String?

    public init(model: PlayerViewModel, initialMonth: ReviewMonth? = nil, onClose: @escaping () -> Void) {
        self.model = model
        self.reviews = model.monthlyActionReview
        self.weekly = model.weeklyActionReview
        self.actions = model.podcastActions
        self.initialMonth = initialMonth
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let error = reviews.errorText {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                    Spacer()
                    if reviews.loadFailed {
                        Button("Retry") { reviews.reload() }
                        Button("Recover") { confirmsRecovery = true }
                    } else {
                        Button("Dismiss") { reviews.dismissError() }
                    }
                }
            }
            if actions.loadFailed {
                Label("Saved action items could not be read. Open Podcast Action Items to recover them.", systemImage: "exclamationmark.triangle")
                    .foregroundColor(.orange)
            }
            if weekly.loadFailed {
                Label("Saved weekly reviews could not be read. Open Weekly Action Review to recover them.", systemImage: "exclamationmark.triangle")
                    .foregroundColor(.orange)
            }
            Divider()
            if reviews.draft != nil {
                ScrollView {
                    MonthlyActionReviewEditor(reviews: reviews, model: model)
                        .padding(8)
                }
            } else {
                HStack(alignment: .top, spacing: 0) {
                    sidebar.frame(width: 225)
                    Divider()
                    ScrollView {
                        content
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                    }
                }
            }
            if let replayMessage {
                Text(replayMessage).font(.caption).foregroundColor(.secondary)
            }
            if let status = reviews.statusText {
                Text(status).font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(18)
        .frame(minWidth: 940, idealWidth: 1080, minHeight: 640, idealHeight: 740)
        .onAppear {
            reviews.open(player: model, month: initialMonth)
            actions.open(player: model)
        }
        .interactiveDismissDisabled(reviews.draft != nil)
        .confirmationDialog("Recover the saved monthly reviews?", isPresented: $confirmsRecovery) {
            Button("Recover", role: .destructive) { _ = reviews.recover() }
        } message: {
            Text("The previous backup will be restored if available. Unreadable data will be kept in a separate backup file.")
        }
        .confirmationDialog("Finalize this monthly review?", isPresented: $confirmsFinalize) {
            Button("Finalize Review") { _ = reviews.finalize() }
        } message: {
            Text("This saves the month's actions, weekly reviews, episode impact and patterns. You can reopen it later to make changes.")
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Label("Monthly Action Review", systemImage: "calendar").font(.title2.bold())
                Text("See what made a difference this month and choose your focus for the next one")
                    .font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            if model.currentTrack != nil {
                Button {
                    _ = model.togglePlayPause()
                } label: {
                    Label(model.isPlaying ? "Pause Audio" : "Play Audio", systemImage: model.isPlaying ? "pause.fill" : "play.fill")
                }
            }
            Button {
                replayMonth = reviews.selectedMonth
            } label: {
                Label("Review Replay", systemImage: "play.square.stack")
            }
            .disabled(reviews.draft != nil || reviews.loadFailed)
            .accessibilityIdentifier("monthlyOpenReviewReplayButton")
            .sheet(item: $replayMonth) { month in
                ReviewReplayView(model: model, initialSource: .month(month)) { replayMonth = nil }
            }
            Button("Undo") { _ = reviews.undo() }
                .disabled(reviews.undoStack.isEmpty || !reviews.canEdit)
                .help("Undo changes to monthly reviews")
            Button("Done", action: onClose)
                .keyboardShortcut(.cancelAction)
                .disabled(reviews.draft != nil)
        }
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Find Episodes").font(.headline)
                TextField("Search episodes and reflections", text: $reviews.search)
                    .accessibilityIdentifier("monthlyReviewSearch")
                    .onChange(of: reviews.search) { _ in tab = .episodes }
                Picker("Show", selection: $reviews.episodeFilter) {
                    ForEach(MonthlyEpisodeFilter.allCases) { value in
                        Text(value.rawValue).tag(value)
                    }
                }
                .onChange(of: reviews.episodeFilter) { _ in tab = .episodes }

                Divider()
                Text("Saved Reviews").font(.headline)
                if reviews.saved.reviews.isEmpty {
                    Text("Your saved monthly reviews will appear here")
                        .font(.caption).foregroundColor(.secondary)
                }
                ForEach(reviews.saved.reviews) { saved in
                    Button {
                        _ = reviews.select(saved.month)
                    } label: {
                        HStack {
                            Image(systemName: saved.isFinalized ? "checkmark.seal.fill" : "square.and.pencil")
                            Text(saved.month.title)
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                    .fontWeight(saved.month == reviews.selectedMonth ? .bold : .regular)
                }
                Divider()
                Button {
                    export()
                } label: {
                    Label("Export Markdown", systemImage: "square.and.arrow.up")
                }
                .disabled(reviews.loadFailed || (!reviews.review.isFinalized && (actions.loadFailed || weekly.loadFailed)))
            }
            .padding(.trailing, 12)
        }
    }

    private var content: some View {
        let data = reviews.snapshot
        return VStack(alignment: .leading, spacing: 16) {
            navigation
            metrics(data)
            Picker("View", selection: $tab) {
                ForEach(MonthlyReviewTab.allCases) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            switch tab {
            case .overview: overview(data)
            case .episodes: episodeContent(data)
            case .patterns: patternContent(data)
            case .planning: planningContent(data)
            case .trends: trendContent
            }
        }
    }

    private var navigation: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button {
                    _ = reviews.select(reviews.selectedMonth.offset(by: -1))
                } label: {
                    Image(systemName: "chevron.left")
                }
                .help("Previous month")
                .disabled(!reviews.selectedMonth.offset(by: -1).isValid)
                Text(reviews.selectedMonth.title).font(.title3.bold())
                Button {
                    _ = reviews.select(reviews.selectedMonth.offset(by: 1))
                } label: {
                    Image(systemName: "chevron.right")
                }
                .help("Next month")
                .disabled(reviews.selectedMonth >= reviews.currentMonth)
                Button("This Month") { _ = reviews.select(reviews.currentMonth) }
                    .disabled(reviews.selectedMonth == reviews.currentMonth)
                Spacer()
                if reviews.review.isFinalized {
                    Label("Finalized", systemImage: "checkmark.seal.fill").foregroundColor(.green)
                    Button("Reopen") { _ = reviews.reopen() }
                        .disabled(!reviews.canEdit)
                } else {
                    Button("Finalize Review") { confirmsFinalize = true }
                        .disabled(!reviews.canEditMonth || actions.loadFailed || weekly.loadFailed)
                }
            }
            if reviews.hasChangedSinceFinalizing {
                Text("Actions or weekly reviews have changed since this month was finalized. The saved snapshot is shown here.")
                    .font(.caption).foregroundColor(.orange)
            }
        }
    }

    private func metrics(_ data: MonthlyReviewSnapshot) -> some View {
        HStack(spacing: 10) {
            metric("Completed", "\(data.completed.count)")
            metric("Carried Over", "\(data.carriedOver.count)")
            metric("Completion Rate", "\(Int((data.completionRate * 100).rounded()))%")
            metric("Average Impact", impactText(data.averageImpact))
            metric("Active Days", "\(data.activeDays)")
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundColor(.secondary)
            Text(value).font(.title3.bold()).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(6)
    }

    @ViewBuilder
    private func overview(_ data: MonthlyReviewSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Monthly Reflection").font(.headline)
                Spacer()
                Button(reviews.review.reflection.isEmpty && reviews.review.lessons.isEmpty ? "Write Reflection" : "Edit Reflection") {
                    _ = reviews.beginSummary()
                }
                .disabled(!reviews.canEditMonth)
            }
            if reviews.review.reflection.isEmpty && reviews.review.lessons.isEmpty {
                Text("Write what changed this month and what you learned from the episodes you heard.")
                    .foregroundColor(.secondary)
            }
            if !reviews.review.reflection.isEmpty {
                Text(reviews.review.reflection).textSelection(.enabled)
            }
            if !reviews.review.lessons.isEmpty {
                Text("Lessons Learned").font(.caption.bold()).foregroundColor(.secondary)
                Text(reviews.review.lessons).textSelection(.enabled)
            }
        }
        .modifier(MonthlyReviewCard())

        if data.incoming.target != nil || !data.incoming.focus.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Goals Set Last Month").font(.headline)
                if let target = data.incoming.target {
                    ProgressView(value: Double(min(data.completed.count, target)), total: Double(max(1, target)))
                    Text("\(data.completed.count) of \(target) actions completed")
                        .font(.caption).foregroundColor(.secondary)
                }
                ForEach(data.incoming.focus) { focus in
                    HStack {
                        Toggle(isOn: Binding(
                            get: { reviews.isAchieved(focus) },
                            set: { _ in _ = reviews.toggleIncomingFocus(focus.id) }
                        )) {
                            Text(focus.title)
                        }
                        .toggleStyle(.checkbox)
                        .disabled(!reviews.canEditMonth)
                        Spacer()
                        if let source = focus.source { playButton(source) }
                    }
                }
                if data.incoming.focus.contains(where: { !reviews.isAchieved($0) }) {
                    Button("Continue Unfinished Focus Next Month") {
                        _ = reviews.continueUnfinishedFocus()
                    }
                    .disabled(!reviews.canEditMonth)
                }
            }
            .modifier(MonthlyReviewCard())
        }

        VStack(alignment: .leading, spacing: 8) {
            Text("Daily Completions").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(Array(data.dailyCompletions.enumerated()), id: \.offset) { index, count in
                    VStack(spacing: 1) {
                        Text("\(index + 1)").font(.caption2)
                        Text(count == 0 ? " " : "\(count) done")
                            .font(.system(size: 9))
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .background(count == 0 ? Color.secondary.opacity(0.05) : Color.green.opacity(min(0.65, 0.18 + Double(count) * 0.12)))
                    .cornerRadius(4)
                    .help("\(index + 1): \(count) completed")
                }
            }
        }
        .modifier(MonthlyReviewCard())

        VStack(alignment: .leading, spacing: 8) {
            Text("Weekly Reviews").font(.headline)
            Text("Notes from a week that crosses two months appear in both months. Completed actions count only in the month they were finished.")
                .font(.caption).foregroundColor(.secondary)
            ForEach(data.weeks) { week in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Image(systemName: week.finalized ? "checkmark.seal.fill" : (week.hasReview ? "square.and.pencil" : "circle"))
                        Text(week.week.title).font(.subheadline.bold())
                        if week.crossesBoundary {
                            Text("Spans two months").font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Text("\(week.completed) completed").font(.caption)
                    }
                    if week.hasReview {
                        Text("Full week: \(week.weeklyCompleted) of \(week.goal) goal; \(week.reflectionCount) episode reflections")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    weeklyNote("Wins", week.wins)
                    weeklyNote("Challenges", week.challenges)
                    weeklyNote("Next focus", week.nextFocus)
                }
                .padding(.vertical, 4)
                Divider()
            }
        }
        .modifier(MonthlyReviewCard())
    }

    @ViewBuilder
    private func weeklyNote(_ title: String, _ value: String) -> some View {
        if !value.isEmpty {
            Text("\(title): \(value)")
                .font(.callout)
                .textSelection(.enabled)
        }
    }

    @ViewBuilder
    private func episodeContent(_ data: MonthlyReviewSnapshot) -> some View {
        let episodes = reviews.visibleEpisodes
        if episodes.isEmpty {
            Text(data.episodes.isEmpty ?
                 "No podcast actions or episode reflections for this month." :
                 "No episodes match your search and filter.")
                .foregroundColor(.secondary)
        } else {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(episodes) { episode in
                    episodeCard(episode, data: data)
                }
            }
        }
    }

    private func episodeCard(_ episode: MonthlyEpisode, data: MonthlyReviewSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(episode.source.episodeTitle).font(.headline)
                    Text(episode.source.show).font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Text(impactText(episode.averageImpact)).font(.headline)
            }
            Text("\(episode.completed) completed, \(episode.carriedOver) carried over")
                .font(.caption).foregroundColor(.secondary)
            ForEach(data.completed.filter { $0.source.trackID == episode.id }) { entry in
                actionRow(entry, completed: true)
            }
            ForEach(data.carriedOver.filter { $0.source.trackID == episode.id }) { entry in
                actionRow(entry, completed: false)
            }
            ForEach(episode.reflections) { value in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("\(value.week.start.text): \(value.reflection.outcome.rawValue), \(value.reflection.impact)/5")
                            .font(.caption.bold())
                        Spacer()
                        playButton(value.reflection.source)
                    }
                    Text(value.reflection.reflection).textSelection(.enabled)
                    if !value.reflection.nextStep.isEmpty {
                        Text("Next step: \(value.reflection.nextStep)")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondary.opacity(0.05))
                .cornerRadius(5)
            }
            HStack {
                playButton(episode.source)
                Spacer()
                Button("Add to Review Replay") {
                    if model.reviewReplay.addEpisode(episode, month: reviews.selectedMonth, player: model) {
                        replayMessage = "Added \(episode.source.episodeTitle) to \(model.reviewReplay.playlist?.title ?? "Review Replay")"
                    } else {
                        replayMessage = model.reviewReplay.errorText
                    }
                }
                .disabled(!model.reviewReplay.canEdit)
                Button("Focus on This Next Month") { _ = reviews.addEpisodeFocus(episode.id) }
                    .disabled(!reviews.canEditMonth)
            }
        }
        .modifier(MonthlyReviewCard())
    }

    private func actionRow(_ entry: WeeklyReviewEntry, completed: Bool) -> some View {
        HStack {
            Image(systemName: completed ? "checkmark.circle.fill" : "circle")
                .foregroundColor(completed ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                if !entry.completionNote.isEmpty {
                    Text(entry.completionNote).font(.caption).foregroundColor(.secondary)
                }
            }
            Spacer()
            playButton(entry.source)
        }
    }

    @ViewBuilder
    private func patternContent(_ data: MonthlyReviewSnapshot) -> some View {
        Text("Blockers").font(.headline)
        if data.blockers.isEmpty {
            Text("Challenges from weekly reviews and blocked episode reflections will appear here.")
                .foregroundColor(.secondary)
        }
        ForEach(data.blockers) { pattern in
            patternCard(pattern, blocker: true)
        }
        Text("Themes").font(.headline).padding(.top, 8)
        if data.themes.isEmpty {
            Text("Repeated topics from your weekly notes, reflections and action tags will appear here.")
                .foregroundColor(.secondary)
        }
        ForEach(data.themes) { pattern in
            patternCard(pattern, blocker: false)
        }
    }

    private func patternCard(_ pattern: MonthlyPattern, blocker: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(pattern.label).font(.headline)
                if pattern.isRecurring {
                    Label("Recurring", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption)
                        .foregroundColor(blocker ? .orange : .accentColor)
                }
                Spacer()
                Text("\(pattern.occurrences) \(pattern.occurrences == 1 ? "mention" : "mentions"), \(pattern.weeks.count) \(pattern.weeks.count == 1 ? "week" : "weeks")")
                    .font(.caption).foregroundColor(.secondary)
            }
            ForEach(Array(pattern.examples.enumerated()), id: \.offset) { _, example in
                if PodcastGlossaryText.key(example) != PodcastGlossaryText.key(pattern.label) {
                    Text(example).font(.callout).textSelection(.enabled)
                }
            }
            ForEach(Array(pattern.sources.prefix(3).enumerated()), id: \.offset) { _, source in
                HStack {
                    Text(source.episodeTitle).font(.caption).foregroundColor(.secondary)
                    Spacer()
                    playButton(source)
                }
            }
            HStack {
                Spacer()
                Button(blocker ? "Plan to Address Next Month" : "Continue Next Month") {
                    _ = reviews.addPatternFocus(pattern, blocker: blocker)
                }
                .disabled(!reviews.canEditMonth)
            }
        }
        .modifier(MonthlyReviewCard())
    }

    @ViewBuilder
    private func planningContent(_ data: MonthlyReviewSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Plan for \(reviews.selectedMonth.offset(by: 1).title)").font(.headline)
                Spacer()
                Button("Edit Goal") { _ = reviews.beginSummary() }
                    .disabled(!reviews.canEditMonth)
                Button("Add Focus Item") { _ = reviews.beginFocus() }
                    .disabled(!reviews.canEditMonth || reviews.review.focus.count >= 20)
            }
            Text("Completion goal: \(reviews.review.nextTarget) actions")
            if reviews.review.focus.isEmpty {
                Text("Add focus items here, or choose them from episodes, blockers and carried-over actions.")
                    .foregroundColor(.secondary)
            }
            ForEach(Array(reviews.review.focus.enumerated()), id: \.element.id) { index, focus in
                focusRow(focus, index: index)
            }
        }
        .modifier(MonthlyReviewCard())

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Carried-Over Actions").font(.headline)
                Spacer()
                Button("Select All Open") {
                    reviews.selection = Set(reviews.openCarryOver.map(\.id))
                }
                .disabled(!reviews.canEditMonth || reviews.openCarryOver.isEmpty)
            }
            if data.carriedOver.isEmpty {
                Text("No actions were left unfinished at the end of this month.")
                    .foregroundColor(.secondary)
            }
            let open = Set(reviews.openCarryOver.map(\.id))
            ForEach(data.carriedOver) { entry in
                HStack {
                    Toggle(isOn: Binding(
                        get: { reviews.selection.contains(entry.id) },
                        set: { selected in
                            if selected {
                                reviews.selection.insert(entry.id)
                            } else {
                                reviews.selection.remove(entry.id)
                            }
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.title)
                            Text("\(entry.priority.rawValue), \(entry.source.episodeTitle)\(open.contains(entry.id) ? "" : ", no longer open")")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                    .toggleStyle(.checkbox)
                    .disabled(!reviews.canEditMonth || !open.contains(entry.id))
                    Spacer()
                    playButton(entry.source)
                    if open.contains(entry.id) {
                        Button("Mark Completed Now") { _ = reviews.completeAction(entry.id) }
                            .disabled(!reviews.canEditMonth || !actions.canEdit)
                    }
                }
            }
            if !data.carriedOver.isEmpty {
                HStack {
                    Spacer()
                    Button("Add Selected to Focus") {
                        _ = reviews.carryForward(reviews.selection, reschedule: false)
                    }
                    .disabled(reviews.selection.isEmpty || !reviews.canEditMonth)
                    Button("Add to Focus and Schedule") {
                        _ = reviews.carryForward(reviews.selection, reschedule: true)
                    }
                    .disabled(reviews.selection.isEmpty || !reviews.canEditMonth || !actions.canEdit)
                }
            }
        }
        .modifier(MonthlyReviewCard())
    }

    private func focusRow(_ focus: MonthlyFocus, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("\(index + 1).").foregroundColor(.secondary)
                Text(focus.title).font(.subheadline.bold())
                Spacer()
                Button {
                    _ = reviews.moveFocus(focus.id, by: -1)
                } label: {
                    Image(systemName: "arrow.up")
                }
                .help("Move up")
                .disabled(!reviews.canEditMonth || index == 0)
                Button {
                    _ = reviews.moveFocus(focus.id, by: 1)
                } label: {
                    Image(systemName: "arrow.down")
                }
                .help("Move down")
                .disabled(!reviews.canEditMonth || index >= reviews.review.focus.count - 1)
                Button("Edit") { _ = reviews.beginFocus(focus) }
                    .disabled(!reviews.canEditMonth)
                Button("Remove") { _ = reviews.removeFocus(focus.id) }
                    .disabled(!reviews.canEditMonth)
            }
            if !focus.notes.isEmpty {
                Text(focus.notes).font(.callout).foregroundColor(.secondary)
            }
            HStack {
                if let source = focus.source {
                    Text(source.episodeTitle).font(.caption).foregroundColor(.secondary)
                    playButton(source)
                }
                Spacer()
                if let linked = focus.linkedActionID,
                   let action = actions.saved.items.first(where: { $0.id == linked }) {
                    Label("Action: \(action.status.rawValue)", systemImage: "checklist")
                        .font(.caption)
                } else if focus.source != nil {
                    Button("Create Action") { _ = reviews.createAction(for: focus.id) }
                        .disabled(!reviews.canEditMonth || !actions.canEdit)
                }
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(5)
    }

    private var trendContent: some View {
        let trends = reviews.trends
        let maximum = max(1, trends.map { max($0.completed, $0.carriedOver, $0.target ?? 0) }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Six-Month Trend").font(.headline)
            if trends.count >= 2 {
                comparison(current: trends[trends.count - 1], previous: trends[trends.count - 2])
            }
            HStack(spacing: 16) {
                Label("Completed", systemImage: "square.fill").foregroundColor(.green)
                Label("Carried over", systemImage: "square.fill").foregroundColor(.orange)
            }
            .font(.caption)
            ForEach(trends) { trend in
                Button {
                    _ = reviews.select(trend.month)
                } label: {
                    HStack(spacing: 12) {
                        Text(trend.month.title)
                            .font(.caption)
                            .frame(width: 110, alignment: .leading)
                        VStack(alignment: .leading, spacing: 4) {
                            trendBar(trend.completed, maximum: maximum, color: .green)
                            trendBar(trend.carriedOver, maximum: maximum, color: .orange)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(trend.completed) completed, \(trend.carriedOver) carried over")
                            Text("Impact: \(impactText(trend.averageImpact)), \(trend.activeDays) active days")
                        }
                        .font(.caption)
                        .frame(width: 210, alignment: .leading)
                        Image(systemName: trend.finalized ? "checkmark.seal.fill" : "circle")
                            .foregroundColor(trend.finalized ? .green : .secondary)
                    }
                    .padding(8)
                    .contentShape(Rectangle())
                    .background(trend.month == reviews.selectedMonth ? Color.accentColor.opacity(0.1) : Color.clear)
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func comparison(current: MonthlyReviewTrend, previous: MonthlyReviewTrend) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Compared with \(previous.month.title)").font(.subheadline.bold())
            Text("Completed: \(signed(current.completed - previous.completed))    Carried over: \(signed(current.carriedOver - previous.carriedOver))    Active days: \(signed(current.activeDays - previous.activeDays))")
            Text("Completion rate: \(signed(Int((current.completionRate * 100).rounded()) - Int((previous.completionRate * 100).rounded()))) percentage points")
            if let now = current.averageImpact, let before = previous.averageImpact {
                Text("Average impact: \(String(format: "%+.1f", now - before))")
            }
        }
        .font(.callout)
        .modifier(MonthlyReviewCard())
    }

    private func trendBar(_ count: Int, maximum: Int, color: Color) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.1))
                Capsule().fill(color)
                    .frame(width: geometry.size.width * CGFloat(count) / CGFloat(maximum))
            }
        }
        .frame(height: 8)
    }

    private func playButton(_ source: PodcastGlossarySource) -> some View {
        Button {
            _ = reviews.play(source)
        } label: {
            Label(PodcastGlossaryText.timestamp(source.timestamp), systemImage: "play.circle")
        }
        .disabled(!reviews.isAvailable(source))
        .help("Play \(source.episodeTitle) at \(PodcastGlossaryText.timestamp(source.timestamp))")
    }

    private func signed(_ value: Int) -> String {
        value > 0 ? "+\(value)" : "\(value)"
    }

    private func impactText(_ value: Double?) -> String {
        guard let value else { return "Not rated" }
        return String(format: "%.1f/5", value)
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = "Monthly Action Review \(reviews.selectedMonth.id).md"
        if panel.runModal() == .OK, let url = panel.url {
            _ = reviews.export(to: url)
        }
    }
}

private struct MonthlyReviewCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.04))
            .cornerRadius(6)
    }
}

private struct MonthlyActionReviewEditor: View {
    @ObservedObject var reviews: MonthlyActionReviewModel
    @ObservedObject var model: PlayerViewModel

    private var summary: Binding<MonthlyActionReview> {
        Binding(
            get: {
                if case .summary(let value) = reviews.draft { return value }
                return reviews.review
            },
            set: { reviews.draft = .summary($0) }
        )
    }

    private var focus: Binding<MonthlyFocus> {
        Binding(
            get: {
                if case .focus(let value, _) = reviews.draft { return value }
                return MonthlyFocus()
            },
            set: { value in
                if case .focus(_, let timestamp) = reviews.draft {
                    reviews.draft = .focus(value, timestamp: timestamp)
                }
            }
        )
    }

    private var timestamp: Binding<String> {
        Binding(
            get: {
                if case .focus(_, let value) = reviews.draft { return value }
                return ""
            },
            set: { value in
                if case .focus(let focus, _) = reviews.draft {
                    reviews.draft = .focus(focus, timestamp: value)
                }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(reviews.selectedMonth.title).font(.caption).foregroundColor(.secondary)
            switch reviews.draft {
            case .summary:
                Text("Monthly Reflection").font(.title3.bold())
                textEditor("What changed this month?", text: summary.reflection)
                textEditor("What did you learn?", text: summary.lessons)
                Stepper(value: summary.nextTarget, in: 1...1_000) {
                    Text("Goal for \(reviews.selectedMonth.offset(by: 1).title): \(summary.wrappedValue.nextTarget) actions")
                }
            case .focus(let value, _):
                Text("Focus for \(reviews.selectedMonth.offset(by: 1).title)").font(.title3.bold())
                TextField("Focus item", text: focus.title)
                    .textFieldStyle(.roundedBorder)
                Picker("Episode", selection: Binding<UUID?>(
                    get: { focus.wrappedValue.source?.trackID },
                    set: { id in
                        if id != focus.wrappedValue.source?.trackID {
                            _ = reviews.chooseFocusEpisode(id)
                        }
                    }
                )) {
                    Text("No episode").tag(UUID?.none)
                    if let source = value.source, !reviews.tracks.contains(where: { $0.id == source.trackID }) {
                        Text(source.episodeTitle).tag(Optional(source.trackID))
                    }
                    ForEach(reviews.tracks) { track in
                        Text(track.title).tag(Optional(track.id))
                    }
                }
                if value.source != nil {
                    HStack {
                        Text("Timestamp")
                        TextField("1:30", text: timestamp)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 120)
                        Button("Use Current Playback Moment") {
                            _ = reviews.chooseFocusEpisode(value.source?.trackID, useCurrentMoment: true)
                        }
                        .disabled(model.currentTrack?.id != value.source?.trackID)
                    }
                }
                textEditor("Notes", text: focus.notes)
            case .none:
                EmptyView()
            }
            HStack {
                Spacer()
                Button("Cancel") { reviews.cancelDraft() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { _ = reviews.saveDraft() }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func textEditor(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            TextEditor(text: text)
                .frame(minHeight: 100)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
        }
    }
}
