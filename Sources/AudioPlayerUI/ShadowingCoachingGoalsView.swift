import SwiftUI
import AudioPlayerCore

@MainActor
extension SpeakerShadowingModel {
    var coachingGoalState: ShadowingCoachingGoalState {
        storage.saved.review.coachingGoals ?? ShadowingCoachingGoalState()
    }

    func coachingGoalReport(_ goal: ShadowingCoachingGoal, periodsAgo: Int = 0) throws -> ShadowingCoachingGoalReport {
        guard player != nil else {
            throw SpeakerMapError.invalid("Open Speaker Shadowing Practice before viewing coaching goals")
        }
        guard !storage.loadFailed, !sourceFailed else {
            throw SpeakerMapError.invalid("Recover saved data before viewing coaching goals")
        }
        guard let current = coachingGoalState.goals.first(where: { $0.id == goal.id }), current == goal else {
            throw SpeakerMapError.invalid("This coaching goal changed or was deleted")
        }
        return try ShadowingCoachingGoalAnalyzer.report(
            goal: current,
            state: storage.saved,
            at: now(),
            calendar: reviewCalendar,
            periodsAgo: periodsAgo
        )
    }

    @discardableResult
    func saveCoachingGoal(_ goal: ShadowingCoachingGoal, expected: ShadowingCoachingGoal? = nil) -> Bool {
        guard canUseDailyReview() else { return false }
        return storage.change("Saved coaching goal", recordUndo: false) { state in
            var goals = state.review.coachingGoals ?? ShadowingCoachingGoalState()
            try goals.save(goal, expected: expected)
            state.review.coachingGoals = goals
        }
    }

    @discardableResult
    func setCoachingGoalPaused(_ goal: ShadowingCoachingGoal, paused: Bool) -> Bool {
        var next = goal
        next.paused = paused
        return saveCoachingGoal(next, expected: goal)
    }

    @discardableResult
    func deleteCoachingGoal(_ goal: ShadowingCoachingGoal) -> Bool {
        guard canUseDailyReview() else { return false }
        return storage.change("Deleted coaching goal", recordUndo: false) { state in
            var goals = state.review.coachingGoals ?? ShadowingCoachingGoalState()
            try goals.remove(goal)
            state.review.coachingGoals = goals
        }
    }

    @discardableResult
    func saveCoachingGoalReport(_ goal: ShadowingCoachingGoal, periodsAgo: Int) -> Bool {
        guard canUseDailyReview() else { return false }
        do {
            let report = try coachingGoalReport(goal, periodsAgo: periodsAgo)
            let calendar = reviewCalendar
            let date = now()
            return storage.change("Saved coaching goal report", recordUndo: false) { state in
                var goals = state.review.coachingGoals ?? ShadowingCoachingGoalState()
                try goals.saveReport(report, calendar: calendar, at: date)
                state.review.coachingGoals = goals
            }
        } catch {
            storage.errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func deleteSavedCoachingGoalReport(_ id: UUID) -> Bool {
        guard canUseDailyReview() else { return false }
        return storage.change("Deleted saved coaching goal report", recordUndo: false) { state in
            guard state.review.coachingGoals?.savedReports.contains(where: { $0.id == id }) == true else {
                throw SpeakerMapError.invalid("This saved coaching goal report no longer exists")
            }
            state.review.coachingGoals?.savedReports.removeAll { $0.id == id }
        }
    }

    @discardableResult
    func exportCoachingGoalReport(to url: URL, goal: ShadowingCoachingGoal, periodsAgo: Int) -> Bool {
        guard canUseDailyReview(), let player else { return false }
        do {
            let report = try coachingGoalReport(goal, periodsAgo: periodsAgo)
            return storage.export(
                report.markdown(calendar: reviewCalendar),
                to: url,
                tracks: tracks,
                speakerMap: player.speakerMap
            )
        } catch {
            storage.errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func exportSavedCoachingGoalReport(to url: URL, id: UUID) -> Bool {
        guard canUseDailyReview(), let player else { return false }
        guard let saved = coachingGoalState.savedReports.first(where: { $0.id == id }) else {
            storage.errorText = "This saved coaching goal report no longer exists"
            return false
        }
        return storage.export(saved.markdown, to: url, tracks: tracks, speakerMap: player.speakerMap)
    }

    @discardableResult
    func startCoachingGoalPractice(_ goal: ShadowingCoachingGoal) -> Bool {
        guard canUseDailyReview() else { return false }
        if let session = dailyReview.session, !session.isFinished {
            storage.errorText = "Resume or end the saved review session before starting coaching practice"
            return false
        }
        do {
            let report = try coachingGoalReport(goal)
            guard !goal.paused else {
                throw SpeakerMapError.invalid("Resume this coaching goal before starting practice")
            }
            let impact = try learningReport().coachingImpact
            let settings = dailyReview.settings
            try settings.validate()
            let candidates = impact.cards.filter { card in
                card.entry.problem == nil && !card.noteIsOutdated && !sourceChanged(card.entry.card)
                    && (goal.focus == nil || card.note.focus == goal.focus)
            }.sorted { lhs, rhs in
                func priority(_ card: ShadowingCoachingImpactCard) -> Int {
                    switch card.entry.card.lastRating {
                    case .again: return 0
                    case .hard: return 1
                    case .none: return 2
                    case .good: return 3
                    case .easy: return 4
                    }
                }
                let left = priority(lhs)
                let right = priority(rhs)
                if left != right { return left < right }
                return lhs.id.id < rhs.id.id
            }
            let today = report.days.first { reviewCalendar.isDate($0.date, inSameDayAs: now()) }
            let dailyRemaining = max(0, goal.dailyMinimum - (today?.score.attempts ?? 0))
            let needed = max(dailyRemaining, report.suggestedDailyAttempts)
            let limit = min(50, needed > 0 ? needed : 10)
            var items: [ShadowingReviewItem] = []
            var seen = Set<UUID>()
            var elapsed: TimeInterval = 0
            let budget = Double(settings.sessionMinutes) * 60
            for card in candidates {
                guard items.count < limit else { break }
                guard !seen.contains(card.id.cardID) else { continue }
                let time = settings.estimatedTime(for: card.entry.card.turn)
                if !items.isEmpty && elapsed + time > budget { continue }
                var item = ShadowingReviewItem(key: card.id, turn: card.entry.card.turn, isNew: card.entry.isNew)
                item.expectedProgress = ShadowingProgress(card.entry.card)
                items.append(item)
                seen.insert(card.id.cardID)
                elapsed += time
            }
            guard !items.isEmpty else {
                throw SpeakerMapError.invalid("No available cards have coaching notes for this goal. Add a coaching note or choose another focus")
            }
            let title = "Coaching Goal: " + goal.name
            var session = ShadowingReviewSession(items: items, startedAt: now(), settings: settings)
            session.focusedTitle = title
            session.focusedID = UUID()
            session.focusedBaseTitle = title
            session.focusedRound = 1
            session.focusedResults = []
            let savedSession = session
            let saved = storage.change("Started coaching goal practice", recordUndo: false) { state in
                state.archiveCurrentFocusedSession()
                state.review.session = savedSession
                state.review.lastUndo = nil
            }
            guard saved else { return false }
            stop()
            return playReviewSession()
        } catch {
            storage.errorText = error.localizedDescription
            return false
        }
    }
}

struct ShadowingCoachingGoalDraft: Identifiable {
    var id: UUID { goal.id }
    var goal: ShadowingCoachingGoal
    var original: ShadowingCoachingGoal?
}

struct ShadowingCoachingGoalsView: View {
    @ObservedObject var shadowing: SpeakerShadowingModel
    @State private var expanded = false
    @State private var draft: ShadowingCoachingGoalDraft?
    @State private var selectedID: UUID?
    @State private var periodsAgo = 0
    @State private var error: String?
    @State private var deleting: ShadowingCoachingGoal?
    @State private var confirmsDelete = false
    @State private var viewedReport: UUID?

    private var state: ShadowingCoachingGoalState { shadowing.coachingGoalState }
    private var blocked: Bool { shadowing.storage.loadFailed || shadowing.sourceFailed }
    private var selected: ShadowingCoachingGoal? {
        state.goals.first(where: { $0.id == selectedID }) ?? state.goals.first
    }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 10) {
                if let error {
                    HStack {
                        Text(error).foregroundColor(.red)
                        Spacer()
                        Button("Dismiss") { self.error = nil }
                    }
                }
                HStack {
                    if !state.goals.isEmpty {
                        Picker("Goal", selection: Binding<UUID?>(
                            get: { selected?.id },
                            set: { selectedID = $0; periodsAgo = 0 }
                        )) {
                            ForEach(state.goals) { goal in
                                Text(goal.name + (goal.paused ? " (Paused)" : "")).tag(Optional(goal.id))
                            }
                        }
                    }
                    Spacer()
                    Button("New Goal…") {
                        draft = ShadowingCoachingGoalDraft(goal: ShadowingCoachingGoal(), original: nil)
                    }
                    .disabled(blocked || state.goals.count >= 20)
                }
                if let goal = selected {
                    goalContent(goal)
                } else {
                    Text("Create a weekly or monthly goal for practicing cards with coaching notes.")
                        .foregroundColor(.secondary)
                }
                if !state.savedReports.isEmpty {
                    savedReports
                }
            }
            .padding(.top, 8)
        } label: {
            Text("Coaching Goals and Streaks (\(state.goals.filter { !$0.paused }.count) active)")
                .font(.subheadline.bold())
        }
        .padding(10)
        .background(Color.green.opacity(0.04))
        .cornerRadius(8)
        .sheet(item: $draft) { value in
            ShadowingCoachingGoalEditor(shadowing: shadowing, draft: value) { saved in
                selectedID = saved
                periodsAgo = 0
                draft = nil
            }
        }
        .confirmationDialog("Delete this coaching goal?", isPresented: $confirmsDelete) {
            Button("Delete Goal", role: .destructive) {
                if let deleting {
                    perform { shadowing.deleteCoachingGoal(deleting) }
                }
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: {
            Text("Saved reports for this goal will remain available.")
        }
    }

    private func perform(_ action: () -> Bool) {
        if action() {
            error = nil
        } else {
            error = shadowing.storage.errorText ?? "Could not update coaching goals"
        }
    }

    @ViewBuilder
    private func goalContent(_ goal: ShadowingCoachingGoal) -> some View {
        let calculated = Result { try shadowing.coachingGoalReport(goal, periodsAgo: periodsAgo) }
        HStack {
            Button("Edit Goal…") {
                draft = ShadowingCoachingGoalDraft(goal: goal, original: goal)
            }
            Button(goal.paused ? "Resume Goal" : "Pause Goal") {
                perform { shadowing.setCoachingGoalPaused(goal, paused: !goal.paused) }
            }
            Button("Delete Goal…") {
                deleting = goal
                confirmsDelete = true
            }
            Spacer()
            Button("Previous Period") { periodsAgo += 1 }
                .disabled(periodsAgo >= 24)
            Button("Next Period") { periodsAgo -= 1 }
                .disabled(periodsAgo == 0)
        }
        .disabled(blocked)

        switch calculated {
        case .success(let report):
            reportContent(report)
        case .failure(let failure):
            Text(failure.localizedDescription).foregroundColor(.red)
        }
    }

    @ViewBuilder
    private func reportContent(_ report: ShadowingCoachingGoalReport) -> some View {
        let goal = report.goal
        let unfinished = shadowing.dailyReview.session.map { !$0.isFinished } ?? false
        Text("\(goal.period.title): \(report.periodText(calendar: shadowing.reviewCalendar)) — \(goal.focus?.title ?? "All coaching focuses")")
            .font(.subheadline)
        ProgressView(value: report.progress)
        HStack(alignment: .top, spacing: 20) {
            metric("Practice attempts", "\(report.score.attempts) / \(goal.targetAttempts)")
            metric("Successful attempts", "\(report.score.successes) / \(goal.targetSuccesses)")
            metric("Practice days", "\(report.practiceDays) / \(goal.targetDays)")
            metric("Current streak", "\(report.currentStreak) days")
            metric("Longest streak", "\(report.longestStreak) days")
        }
        Text("Success rate: \(report.score.description). Previous period: \(report.previousScore.description).")
            .font(.caption)
        if report.isComplete {
            Text("You completed this goal for the selected period.").foregroundColor(.green)
        } else if goal.paused {
            Text("This goal is paused. Coaching practice still counts toward its report.").foregroundColor(.secondary)
        } else if periodsAgo == 0 {
            Text("Suggested practice per remaining day: \(report.suggestedDailyAttempts) attempts. Practice days still needed: \(report.remainingPracticeDays).")
                .font(.caption).foregroundColor(.secondary)
        } else {
            Text("This period ended before the goal was completed.")
                .font(.caption).foregroundColor(.secondary)
        }
        if report.unknownFocusAttempts > 0 {
            Text("\(report.unknownFocusAttempts) coached attempts are not included because their coaching focus is no longer in the revision history.")
                .font(.caption).foregroundColor(.orange)
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 90))], alignment: .leading, spacing: 6) {
            ForEach(report.days) { day in
                VStack(alignment: .leading, spacing: 2) {
                    Text(ShadowingCoachingGoalReport.dayText(day.date, calendar: shadowing.reviewCalendar))
                        .font(.caption2)
                    Text(day.future ? "Upcoming" : "\(day.score.attempts) attempts")
                        .font(.caption)
                    if day.rest {
                        Text("Rest day").font(.caption2).foregroundColor(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(5)
                .background(day.qualified ? Color.green.opacity(0.15) : Color.secondary.opacity(0.06))
                .cornerRadius(5)
            }
        }
        HStack {
            Button("Practice for This Goal") {
                perform { shadowing.startCoachingGoalPractice(goal) }
            }
            .disabled(blocked || goal.paused || unfinished || periodsAgo != 0)
            Spacer()
            Button("Save Report") {
                perform { shadowing.saveCoachingGoalReport(goal, periodsAgo: periodsAgo) }
            }
            .disabled(blocked)
            Button("Export Report…") {
                if let url = SpeakerToolExportPanel.choose(name: "Coaching Goal Report") {
                    perform { shadowing.exportCoachingGoalReport(to: url, goal: goal, periodsAgo: periodsAgo) }
                }
            }
            .disabled(blocked)
        }
        if unfinished {
            Text("Resume or end the saved review session before starting another practice.")
                .font(.caption).foregroundColor(.secondary)
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundColor(.secondary)
            Text(value).font(.headline)
        }
    }

    private var savedReports: some View {
        DisclosureGroup("Saved goal reports (\(state.savedReports.count))") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(state.savedReports) { saved in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("\(saved.title) — \(ShadowingCoachingGoalReport.dayText(saved.periodStart, calendar: shadowing.reviewCalendar))")
                            Spacer()
                            Button(viewedReport == saved.id ? "Hide" : "View") {
                                viewedReport = viewedReport == saved.id ? nil : saved.id
                            }
                            Button("Export…") {
                                if let url = SpeakerToolExportPanel.choose(name: "Saved Coaching Goal Report") {
                                    perform { shadowing.exportSavedCoachingGoalReport(to: url, id: saved.id) }
                                }
                            }
                            Button("Delete") {
                                perform { shadowing.deleteSavedCoachingGoalReport(saved.id) }
                            }
                        }
                        .disabled(blocked)
                        if viewedReport == saved.id {
                            Text(saved.markdown)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            .padding(.top, 6)
        }
    }
}

struct ShadowingCoachingGoalEditor: View {
    @ObservedObject var shadowing: SpeakerShadowingModel
    let draft: ShadowingCoachingGoalDraft
    let onSave: (UUID) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var goal: ShadowingCoachingGoal
    @State private var error: String?

    init(
        shadowing: SpeakerShadowingModel,
        draft: ShadowingCoachingGoalDraft,
        onSave: @escaping (UUID) -> Void
    ) {
        self.shadowing = shadowing
        self.draft = draft
        self.onSave = onSave
        _goal = State(initialValue: draft.goal)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                Text(draft.original == nil ? "New Coaching Goal" : "Edit Coaching Goal").font(.headline)
                TextField("Goal name", text: $goal.name)
                    .textFieldStyle(.roundedBorder)
                Picker("Period", selection: $goal.period) {
                    ForEach(ShadowingCoachingGoalPeriod.allCases) { period in
                        Text(period.title).tag(period)
                    }
                }
                .pickerStyle(.segmented)
                Picker("Focus", selection: $goal.focus) {
                    Text("All coaching focuses").tag(ShadowingCoachingFocus?.none)
                    ForEach(ShadowingCoachingFocus.allCases) { focus in
                        Text(focus.title).tag(Optional(focus))
                    }
                }
            }
            Group {
                Stepper("Practice attempts: \(goal.targetAttempts)", value: $goal.targetAttempts, in: 1...2000)
                Stepper("Successful attempts: \(goal.targetSuccesses)", value: $goal.targetSuccesses, in: 0...2000)
                Stepper("Practice days: \(goal.targetDays)", value: $goal.targetDays, in: 1...31)
                Stepper("Attempts needed for a practice day: \(goal.dailyMinimum)", value: $goal.dailyMinimum, in: 1...100)
            }
            Text("Rest days preserve your streak without adding to it.")
                .font(.caption).foregroundColor(.secondary)
            HStack {
                ForEach(1...7, id: \.self) { weekday in
                    Toggle(shadowing.reviewCalendar.shortWeekdaySymbols[weekday - 1], isOn: Binding(
                        get: { goal.restWeekdays.contains(weekday) },
                        set: { rest in
                            goal.restWeekdays.removeAll { $0 == weekday }
                            if rest { goal.restWeekdays.append(weekday) }
                            goal.restWeekdays.sort()
                        }
                    ))
                    .toggleStyle(.checkbox)
                }
            }
            if let error {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save Goal") {
                    if shadowing.saveCoachingGoal(goal, expected: draft.original) {
                        onSave(goal.id)
                    } else {
                        error = shadowing.storage.errorText ?? "Could not save this coaching goal"
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(shadowing.storage.loadFailed || shadowing.sourceFailed)
            }
        }
        .padding(20)
        .frame(minWidth: 480)
    }
}
