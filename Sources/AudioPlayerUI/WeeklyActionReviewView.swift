import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

private enum WeeklyReviewTab: String, CaseIterable, Identifiable {
    case episodes = "Episodes"
    case carryOver = "Carry Over"
    case trends = "Trends"
    var id: String { rawValue }
}

public struct WeeklyActionReviewView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var reviews: WeeklyActionReviewModel
    @ObservedObject private var actions: PodcastActionModel
    private let onClose: () -> Void

    @State private var tab: WeeklyReviewTab = .episodes
    @State private var chosenTrack: UUID?
    @State private var confirmsRecovery = false
    @State private var confirmsFinalize = false
    @State private var monthlyDestination: ReviewMonth?
    @State private var replayWeek: ReviewWeek?

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.reviews = model.weeklyActionReview
        self.actions = model.podcastActions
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
            Divider()
            if reviews.draft != nil {
                ScrollView {
                    WeeklyActionReviewEditor(reviews: reviews)
                        .padding(8)
                }
            } else {
                HStack(alignment: .top, spacing: 0) {
                    sidebar.frame(width: 245)
                    Divider()
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            weekNavigation
                            overview
                            summary
                            Picker("View", selection: $tab) {
                                ForEach(WeeklyReviewTab.allCases) { value in
                                    Text(value.rawValue).tag(value)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            switch tab {
                            case .episodes: episodeContent
                            case .carryOver: carryOverContent
                            case .trends: trendContent
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                    }
                }
            }
            if let status = reviews.statusText {
                Text(status).font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(18)
        .frame(minWidth: 940, idealWidth: 1080, minHeight: 640, idealHeight: 740)
        .onAppear {
            reviews.open(player: model)
            actions.open(player: model)
            if chosenTrack == nil {
                chosenTrack = model.currentTrack?.id ?? reviews.tracks.first?.id
            }
        }
        .interactiveDismissDisabled(reviews.draft != nil)
        .confirmationDialog("Recover the saved weekly reviews?", isPresented: $confirmsRecovery) {
            Button("Recover", role: .destructive) { _ = reviews.recover() }
        } message: {
            Text("The previous backup will be restored if available. Unreadable data will be kept in a separate backup file.")
        }
        .confirmationDialog("Finalize this weekly review?", isPresented: $confirmsFinalize) {
            Button("Finalize Review") { _ = reviews.finalize() }
        } message: {
            Text("This saves a snapshot of completed and carried-over actions. You can reopen the review later to make changes.")
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Label("Weekly Action Review", systemImage: "calendar.badge.checkmark").font(.title2.bold())
                Text("Reflect on what you put into practice and plan what to carry into next week")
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
                let today = PodcastActionDay(reviews.now)
                let week = reviews.selectedWeek
                let day = week.contains(today) ? today : week.end
                monthlyDestination = ReviewMonth(day)
            } label: {
                Label("Monthly Review", systemImage: "calendar")
            }
            .disabled(reviews.draft != nil)
            .accessibilityIdentifier("weeklyOpenMonthlyReviewButton")
            .sheet(item: $monthlyDestination) { month in
                MonthlyActionReviewView(model: model, initialMonth: month) { monthlyDestination = nil }
            }
            Button {
                replayWeek = reviews.selectedWeek
            } label: {
                Label("Review Replay", systemImage: "play.square.stack")
            }
            .disabled(reviews.draft != nil || reviews.loadFailed)
            .accessibilityIdentifier("weeklyOpenReviewReplayButton")
            .sheet(item: $replayWeek) { week in
                ReviewReplayView(model: model, initialSource: .week(week)) { replayWeek = nil }
            }
            Button("Undo") { _ = reviews.undo() }
                .disabled(reviews.undoStack.isEmpty || !reviews.canEdit)
                .help("Undo changes to weekly reviews")
            Button("Done", action: onClose)
                .keyboardShortcut(.cancelAction)
                .disabled(reviews.draft != nil)
        }
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Reflect on an Episode").font(.headline)
                Picker("Episode", selection: $chosenTrack) {
                    Text("Choose an episode").tag(UUID?.none)
                    ForEach(reviews.tracks) { track in
                        Text(track.title).tag(Optional(track.id))
                    }
                }
                Button("Write Episode Reflection") {
                    if let chosenTrack { _ = reviews.beginEpisode(trackID: chosenTrack) }
                }
                .disabled(chosenTrack == nil || !reviews.canEditWeek)
                Button {
                    if let current = model.currentTrack {
                        _ = reviews.beginEpisode(trackID: current.id, useCurrentMoment: true)
                    }
                } label: {
                    Label("Reflect at Current Moment", systemImage: "waveform")
                }
                .disabled(model.currentTrack == nil || !reviews.canEditWeek)

                Divider()
                Text("Find Reflections").font(.headline)
                TextField("Search episodes and reflections", text: $reviews.search)
                    .accessibilityIdentifier("weeklyReviewSearch")
                Picker("Show", selection: $reviews.episodeFilter) {
                    ForEach(WeeklyReviewEpisodeFilter.allCases) { value in
                        Text(value.rawValue).tag(value)
                    }
                }

                Divider()
                Text("Saved Reviews").font(.headline)
                if reviews.saved.reviews.isEmpty {
                    Text("Your saved weekly reviews will appear here")
                        .font(.caption).foregroundColor(.secondary)
                }
                ForEach(reviews.saved.reviews) { saved in
                    Button {
                        _ = reviews.select(saved.week)
                    } label: {
                        HStack {
                            Image(systemName: saved.isFinalized ? "checkmark.seal.fill" : "square.and.pencil")
                            Text(saved.week.start.text)
                            Spacer()
                            Text("\(saved.reflections.count)")
                                .foregroundColor(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .fontWeight(saved.week == reviews.selectedWeek ? .bold : .regular)
                }

                Divider()
                Button {
                    export()
                } label: {
                    Label("Export Markdown", systemImage: "square.and.arrow.up")
                }
                .disabled(reviews.loadFailed || actions.loadFailed)
            }
            .padding(.trailing, 12)
        }
    }

    private var weekNavigation: some View {
        HStack {
            Button {
                _ = reviews.select(reviews.selectedWeek.offset(by: -1))
            } label: {
                Image(systemName: "chevron.left")
            }
            .help("Previous week")
            .accessibilityLabel("Previous week")
            .disabled(!reviews.selectedWeek.offset(by: -1).isValid)

            Text(reviews.selectedWeek.title).font(.title3.bold())

            Button {
                _ = reviews.select(reviews.selectedWeek.offset(by: 1))
            } label: {
                Image(systemName: "chevron.right")
            }
            .help("Next week")
            .accessibilityLabel("Next week")
            .disabled(reviews.selectedWeek >= reviews.currentWeek)

            Button("This Week") { _ = reviews.select(reviews.currentWeek) }
                .disabled(reviews.selectedWeek == reviews.currentWeek)
            Spacer()
            if reviews.review.isFinalized {
                Label("Finalized", systemImage: "checkmark.seal.fill").foregroundColor(.green)
                Button("Reopen") { _ = reviews.reopen() }
                    .disabled(!reviews.canEdit)
            } else {
                Button("Finalize Review") { confirmsFinalize = true }
                    .disabled(!reviews.canEditWeek || actions.loadFailed)
            }
        }
    }

    private var overview: some View {
        let data = reviews.snapshot
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                metric("Completed", value: "\(data.completed.count)")
                metric("Carried Over", value: "\(data.carriedOver.count)")
                metric("Completion Rate", value: data.total == 0 ? "No actions" : "\(Int((data.completionRate * 100).rounded()))%")
                metric("Average Impact", value: impactText(reviews.review.averageImpact))
            }
            ProgressView(value: Double(min(data.completed.count, reviews.review.goal)), total: Double(reviews.review.goal)) {
                Text("Weekly goal: \(data.completed.count) of \(reviews.review.goal) completed actions")
                    .font(.caption)
            }
            HStack(spacing: 16) {
                Label("\(reviews.completionStreak)-week completion streak", systemImage: "flame")
                Label("\(reviews.reviewStreak)-week review streak", systemImage: "checkmark.seal")
            }
            .font(.caption)
            .foregroundColor(.secondary)
            if reviews.hasChangedSinceFinalizing {
                Text("Action items have changed since this review was finalized. This view shows the saved snapshot; reopen the review to use the latest actions.")
                    .font(.caption).foregroundColor(.orange)
            }
        }
    }

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundColor(.secondary)
            Text(value).font(.title3.bold())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(6)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Weekly Reflection").font(.headline)
                Spacer()
                Button("Edit Weekly Notes and Goal") { _ = reviews.beginSummary() }
                    .disabled(!reviews.canEditWeek)
            }
            let previous = reviews.saved.review(for: reviews.selectedWeek.offset(by: -1))
            if !previous.nextFocus.isEmpty {
                HStack(alignment: .top) {
                    Text("Focus set last week: \(previous.nextFocus)")
                        .foregroundColor(.secondary)
                    Spacer()
                    if reviews.review.nextFocus.isEmpty && reviews.canEditWeek {
                        Button("Continue This Focus") { _ = reviews.usePreviousFocus() }
                    }
                }
            }
            note("Wins", reviews.review.wins)
            note("Challenges", reviews.review.challenges)
            note("Focus for next week", reviews.review.nextFocus)
            if reviews.review.wins.isEmpty && reviews.review.challenges.isEmpty && reviews.review.nextFocus.isEmpty {
                Text("Record what worked, what got in the way and what you want to focus on next.")
                    .foregroundColor(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.04))
        .cornerRadius(6)
    }

    @ViewBuilder
    private func note(_ title: String, _ value: String) -> some View {
        if !value.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption.bold()).foregroundColor(.secondary)
                Text(value).textSelection(.enabled)
            }
        }
    }

    @ViewBuilder
    private var episodeContent: some View {
        let episodes = reviews.visibleEpisodes
        if episodes.isEmpty {
            Text(reviews.episodes.isEmpty ?
                 "No podcast actions for this week. You can still write a reflection on any episode." :
                 "No episodes match your search and filter.")
                .foregroundColor(.secondary)
        } else {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(episodes) { episode in
                    episodeCard(episode)
                }
            }
        }
    }

    private func episodeCard(_ episode: WeeklyReviewEpisode) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(episode.source.episodeTitle).font(.headline)
                    Text(episode.source.show).font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Button(episode.reflection == nil ? "Add Reflection" : "Edit Reflection") {
                    _ = reviews.beginEpisode(source: episode.source)
                }
                .disabled(!reviews.canEditWeek)
            }
            ForEach(episode.completed) { entry in
                actionRow(entry)
            }
            ForEach(episode.carriedOver) { entry in
                actionRow(entry)
            }
            if let reflection = episode.reflection {
                Divider()
                HStack {
                    Text(reflection.outcome.rawValue).font(.subheadline.bold())
                    Spacer()
                    Text("Impact \(reflection.impact)/5").foregroundColor(.secondary)
                }
                Text(reflection.reflection).textSelection(.enabled)
                if !reflection.nextStep.isEmpty {
                    Text("Next step: \(reflection.nextStep)")
                }
                HStack {
                    playButton(reflection.source, title: "Play Reflection Moment")
                    Spacer()
                    if !reflection.nextStep.isEmpty {
                        let created = reflection.followUpActionID.map { id in
                            actions.saved.items.contains(where: { $0.id == id })
                        } ?? false
                        Button(created ? "Follow-Up Action Created" : "Create Follow-Up Action") {
                            _ = reviews.createFollowUp(for: episode.id)
                        }
                        .disabled(created || !reviews.canEditWeek || !actions.canEdit)
                    }
                    Button("Delete Reflection", role: .destructive) {
                        _ = reviews.deleteReflection(episode.id)
                    }
                    .disabled(!reviews.canEditWeek)
                }
            }
        }
        .padding(12)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(8)
    }

    private func actionRow(_ entry: WeeklyReviewEntry) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: entry.completedAt == nil ? "arrow.turn.up.right" : "checkmark.circle.fill")
                .foregroundColor(entry.completedAt == nil ? .orange : .green)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title)
                if !entry.completionNote.isEmpty {
                    Text(entry.completionNote).font(.caption).foregroundColor(.secondary)
                }
                if entry.completedAt == nil {
                    Text(carriedDescription(entry)).font(.caption).foregroundColor(.secondary)
                }
            }
            Spacer()
            playButton(entry.source, title: PodcastGlossaryText.timestamp(entry.source.timestamp))
        }
    }

    private func carriedDescription(_ entry: WeeklyReviewEntry) -> String {
        var parts = ["Carried over", entry.priority.rawValue]
        if let due = entry.due { parts.append("Due \(due.text)") }
        if reviews.review.plannedCarryOver.contains(entry.id) {
            parts.append("Planned for next week")
        }
        if let current = actions.saved.items.first(where: { $0.id == entry.id }) {
            if !current.status.isOpen {
                parts.append("Now \(current.status.rawValue.lowercased())")
            } else if current.due != entry.due, let due = current.due {
                parts.append("Rescheduled to \(due.text)")
            }
        } else {
            parts.append("Action deleted")
        }
        return parts.joined(separator: ", ")
    }

    private func playButton(_ source: PodcastGlossarySource, title: String) -> some View {
        Button {
            _ = reviews.play(source)
        } label: {
            Label(title, systemImage: "play.circle")
        }
        .disabled(!reviews.isAvailable(source))
        .help(reviews.isAvailable(source) ? "Play the original episode moment" : "This episode moment is no longer available")
    }

    @ViewBuilder
    private var carryOverContent: some View {
        let entries = reviews.snapshot.carriedOver
        if entries.isEmpty {
            Text("No unfinished actions carried over from this week.").foregroundColor(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Button("Select All Open Actions") {
                        reviews.selection = Set(reviews.openCarryOver.map(\.id))
                    }
                    Button("Clear Selection") { reviews.selection = [] }
                        .disabled(reviews.selection.isEmpty)
                    Spacer()
                }
                .disabled(!reviews.canEditWeek)
                HStack {
                    Button("Plan Selected for Next Week") {
                        _ = reviews.carryForward(reviews.selection, reschedule: false)
                    }
                    .disabled(reviews.selection.isEmpty || !reviews.canEditWeek)
                    Button("Reschedule Selected") {
                        _ = reviews.carryForward(reviews.selection, reschedule: true)
                    }
                    .disabled(reviews.selection.isEmpty || !reviews.canEditWeek || !actions.canEdit)
                    .help("Set due dates to the start of the following week, or today if that day has passed")
                }
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .top) {
                            Toggle(isOn: Binding<Bool>(
                                get: { reviews.selection.contains(entry.id) },
                                set: { selected in
                                    if selected { reviews.selection.insert(entry.id) }
                                    else { reviews.selection.remove(entry.id) }
                                }
                            )) {
                                Text("Select \(entry.title)")
                            }
                            .toggleStyle(.checkbox)
                            .labelsHidden()
                            .disabled(!reviews.canEditWeek || !reviews.openCarryOver.contains(where: { $0.id == entry.id }))
                            actionRow(entry)
                        }
                        HStack {
                            Spacer()
                            if reviews.review.plannedCarryOver.contains(entry.id) {
                                Button("Remove from Plan") { _ = reviews.removeFromPlan(entry.id) }
                                    .disabled(!reviews.canEditWeek)
                            }
                            if reviews.openCarryOver.contains(where: { $0.id == entry.id }) {
                                Button("Mark Completed Now") { _ = reviews.completeAction(entry.id) }
                                    .disabled(!reviews.canEditWeek || !actions.canEdit)
                            }
                        }
                    }
                    .padding(10)
                    .background(Color.secondary.opacity(0.06))
                    .cornerRadius(6)
                }
            }
        }
    }

    private var trendContent: some View {
        let trends = reviews.trends
        let maximum = max(1, trends.map { max($0.completed, $0.carriedOver, $0.goal) }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Eight-Week Trend").font(.headline)
                Spacer()
                Text("Longest completion streak: \(reviews.saved.longestCompletionStreak(actions: reviews.actionItems)) weeks")
                    .font(.caption).foregroundColor(.secondary)
            }
            HStack(spacing: 16) {
                Label("Completed", systemImage: "square.fill").foregroundColor(.green)
                Label("Carried over", systemImage: "square.fill").foregroundColor(.orange)
            }
            .font(.caption)
            ForEach(trends) { trend in
                Button {
                    _ = reviews.select(trend.week)
                } label: {
                    HStack(alignment: .center, spacing: 12) {
                        Text(trend.week.start.text)
                            .font(.caption.monospacedDigit())
                            .frame(width: 82, alignment: .leading)
                        VStack(alignment: .leading, spacing: 4) {
                            trendBar(trend.completed, maximum: maximum, color: .green)
                            trendBar(trend.carriedOver, maximum: maximum, color: .orange)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(trend.completed) completed / goal \(trend.goal)")
                            Text("\(trend.carriedOver) carried over")
                            Text("Impact: \(impactText(trend.averageImpact))")
                        }
                        .font(.caption)
                        .frame(width: 160, alignment: .leading)
                        Image(systemName: trend.finalized ? "checkmark.seal.fill" : "circle")
                            .foregroundColor(trend.finalized ? .green : .secondary)
                    }
                    .padding(8)
                    .contentShape(Rectangle())
                    .background(trend.week == reviews.selectedWeek ? Color.accentColor.opacity(0.1) : Color.clear)
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
            }
        }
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

    private func impactText(_ value: Double?) -> String {
        guard let value else { return "Not rated" }
        return String(format: "%.1f/5", value)
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = "Weekly Action Review \(reviews.selectedWeek.start.text).md"
        if panel.runModal() == .OK, let url = panel.url {
            _ = reviews.export(to: url)
        }
    }
}

private struct WeeklyActionReviewEditor: View {
    @ObservedObject var reviews: WeeklyActionReviewModel

    private var summary: Binding<WeeklyActionReview> {
        Binding(
            get: {
                if case .summary(let value) = reviews.draft { return value }
                return reviews.review
            },
            set: { reviews.draft = .summary($0) }
        )
    }

    private func episodeBinding(_ fallback: WeeklyEpisodeReflection) -> Binding<WeeklyEpisodeReflection> {
        Binding(
            get: {
                if case .episode(let value) = reviews.draft { return value }
                return fallback
            },
            set: { reviews.draft = .episode($0) }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(reviews.selectedWeek.title).font(.caption).foregroundColor(.secondary)
            switch reviews.draft {
            case .summary:
                Text("Weekly Reflection").font(.title3.bold())
                Stepper(value: summary.goal, in: 1...100) {
                    Text("Weekly completion goal: \(summary.wrappedValue.goal) actions")
                }
                textEditor("What worked well?", text: summary.wins)
                textEditor("What got in the way?", text: summary.challenges)
                textEditor("What will you focus on next week?", text: summary.nextFocus)
            case .episode(let reflection):
                episodeEditor(episodeBinding(reflection))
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

    private func episodeEditor(_ binding: Binding<WeeklyEpisodeReflection>) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(binding.wrappedValue.source.episodeTitle).font(.title3.bold())
            HStack {
                Button {
                    _ = reviews.play(binding.wrappedValue.source)
                } label: {
                    Label("Play at \(PodcastGlossaryText.timestamp(binding.wrappedValue.source.timestamp))", systemImage: "play.circle")
                }
                .disabled(!reviews.isAvailable(binding.wrappedValue.source))
                Button("Use Current Playback Moment") { _ = reviews.useCurrentPlaybackMoment() }
            }
            Picker("Outcome", selection: binding.outcome) {
                ForEach(WeeklyReviewOutcome.allCases) { outcome in
                    Text(outcome.rawValue).tag(outcome)
                }
            }
            Picker("Impact", selection: binding.impact) {
                ForEach(1...5, id: \.self) { value in
                    Text("\(value)").tag(value)
                }
            }
            .pickerStyle(.segmented)
            Text("Rate the impact from 1 (very little) to 5 (major change)")
                .font(.caption).foregroundColor(.secondary)
            textEditor("What happened when you applied this episode's ideas?", text: binding.reflection)
            Text("Next step").font(.headline)
            TextField("Optional action to take next", text: binding.nextStep)
                .textFieldStyle(.roundedBorder)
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
