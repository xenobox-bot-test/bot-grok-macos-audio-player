import SwiftUI
import AudioPlayerCore

struct ShadowingDailyReviewView: View {
    @ObservedObject var shadowing: SpeakerShadowingModel
    @State private var tab: ShadowingReviewTab = .today
    @State private var selectedDay = 0
    @State private var showsSettings = false
    @State private var draft = ShadowingReviewSettings()
    @State private var balanceDays = 3
    @State private var confirmsEnd = false
    @State private var confirmsBalance = false
    @State private var hiddenFocusedSummary: String?

    private var blocked: Bool {
        shadowing.storage.loadFailed || shadowing.sourceFailed
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Picker("Daily review", selection: $tab) {
                        ForEach(ShadowingReviewTab.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 520)
                    Spacer()
                    Button("Undo Last Review Change") { _ = shadowing.undoDailyReview() }
                        .disabled(shadowing.storage.loadFailed || shadowing.dailyReview.lastUndo == nil)
                    Menu("More") {
                        Button("Daily Review Settings…") {
                            draft = shadowing.dailyReview.settings
                            shadowing.storage.dismissError()
                            showsSettings = true
                        }
                        .disabled(shadowing.storage.loadFailed)
                        Button("Export Review Schedule…") {
                            if let url = SpeakerToolExportPanel.choose(name: "Speaker Shadowing Review Schedule") {
                                _ = shadowing.exportReviewSchedule(to: url)
                            }
                        }
                        .disabled(blocked)
                    }
                    .fixedSize()
                }
                summary
                if let item = shadowing.activeReviewItem, let card = shadowing.activeReviewCard {
                    activePractice(item, card: card)
                } else {
                    sessionControls
                    switch tab {
                    case .today:
                        if let session = shadowing.dailyReview.session, session.isFinished,
                           session.focusedTitle != nil, hiddenFocusedSummary != session.focusedIdentifier {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Spacer()
                                    Button("Show Today's Reviews") {
                                        hiddenFocusedSummary = session.focusedIdentifier
                                    }
                                }
                                ScrollView {
                                    ShadowingFocusedSummaryView(shadowing: shadowing, identifier: session.focusedIdentifier)
                                        .padding(.vertical, 4)
                                }
                            }
                        } else {
                            if let session = shadowing.dailyReview.session, session.isFinished, session.focusedTitle != nil {
                                HStack {
                                    Spacer()
                                    Button("Show Focused Practice Summary") {
                                        hiddenFocusedSummary = nil
                                    }
                                }
                            }
                            today
                        }
                    case .schedule:
                        schedule
                    case .history:
                        history
                    case .learning:
                        ShadowingLearningView(shadowing: shadowing)
                    }
                }
            }
        }
        .sheet(isPresented: $showsSettings) { settingsEditor }
        .confirmationDialog("End this review session?", isPresented: $confirmsEnd) {
            Button("End Session", role: .destructive) { _ = shadowing.endDailyReview() }
        } message: {
            Text("Saved ratings will be kept. Cards you have not reviewed will remain on your schedule. Focused practice results can be found in Learning Progress.")
        }
        .confirmationDialog("Spread overdue reviews over \(balanceDays) days?", isPresented: $confirmsBalance) {
            Button("Spread Reviews") { _ = shadowing.balanceOverdueReviews(over: balanceDays) }
        } message: {
            Text("Some overdue cards will move to later days. You can undo this change.")
        }
    }

    private var summary: some View {
        let date = shadowing.now()
        return summaryContent(shadowing.dailyReview.records(on: date, calendar: shadowing.reviewCalendar))
    }

    private func summaryContent(_ records: [ShadowingReviewRecord]) -> some View {
        let successful = records.filter { $0.rating != .again }.count
        let plan = shadowing.reviewPlan
        return HStack(spacing: 24) {
            metric("Due reviews", value: "\(plan.dueCount)")
            metric("New cards", value: "\(plan.newCount)")
            metric("Reviewed today", value: "\(records.count)")
            metric("Remembered today", value: records.isEmpty ? "—" : "\(Int((Double(successful) / Double(records.count) * 100).rounded()))%")
            metric("Practice streak", value: "\(shadowing.reviewStreak) days")
            Spacer()
        }
        .padding(12)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(8)
    }

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value).font(.title3.bold())
            Text(title).font(.caption).foregroundColor(.secondary)
        }
    }

    @ViewBuilder
    private var sessionControls: some View {
        if let session = shadowing.dailyReview.session {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.isFinished ? "Review session finished" : "Review session paused")
                        .font(.headline)
                    if let title = session.focusedTitle {
                        Text("Focused practice: \(title)").font(.caption)
                    }
                    Text("\(session.reviewed) reviewed, \(session.skipped) skipped, \(session.postponed) rescheduled, \(session.remaining) remaining")
                        .font(.caption).foregroundColor(.secondary)
                    ProgressView(value: Double(session.position), total: Double(max(1, session.items.count)))
                        .frame(maxWidth: 360)
                    if !session.isFinished && !shadowing.reviewCalendar.isDate(session.startedAt, inSameDayAs: shadowing.now()) {
                        Text("This session started on an earlier day. Changed or unavailable cards will be skipped when you resume.")
                            .font(.caption).foregroundColor(.orange)
                    }
                }
                Spacer()
                if session.isFinished {
                    Button("Dismiss") { _ = shadowing.endDailyReview() }
                        .disabled(shadowing.storage.loadFailed)
                } else {
                    Button("End Session…") { confirmsEnd = true }
                        .disabled(shadowing.storage.loadFailed)
                    if session.focusedTitle != nil {
                        Button("Finish and Show Summary") {
                            if shadowing.finishFocusedPracticeEarly() {
                                hiddenFocusedSummary = nil
                                tab = .today
                            }
                        }
                        .disabled(blocked)
                    }
                    Button("Resume Review") { _ = shadowing.resumeDailyReview() }
                        .buttonStyle(.borderedProminent)
                        .disabled(blocked)
                }
            }
            .padding(12)
            .background(Color.accentColor.opacity(0.08))
            .cornerRadius(8)
        }
    }

    private var today: some View {
        let plan = shadowing.reviewPlan
        let date = shadowing.now()
        let review = shadowing.dailyReview
        let unfinished = review.session.map { !$0.isFinished } ?? false
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Next session: \(plan.items.count) cards, about \(minutes(plan.estimatedTime))")
                        .font(.headline)
                    Text("Remaining daily allowance: \(review.remainingReviews(at: date, calendar: shadowing.reviewCalendar)) reviews and \(review.remainingNewCards(at: date, calendar: shadowing.reviewCalendar)) new cards")
                        .font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Button("Start Today's Review") { _ = shadowing.startDailyReview() }
                    .buttonStyle(.borderedProminent)
                    .disabled(blocked || unfinished || plan.items.isEmpty)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if shadowing.storage.saved.decks.isEmpty {
                        empty("Create a practice deck in Speaker Shadowing Practice to start daily reviews.")
                    } else if plan.items.isEmpty {
                        empty("No cards are available for a new session right now. Check the next seven days or adjust your daily review settings.")
                    }
                    ForEach(plan.items) { item in
                        if let card = shadowing.storage.saved.reviewCard(item.key) {
                            entryRow(ShadowingReviewEntry(
                                key: item.key,
                                deckName: deckName(item.key.deckID),
                                card: card,
                                problem: nil
                            ), hideText: review.settings.hideTranscript)
                        }
                    }
                    if !plan.unavailable.isEmpty {
                        DisclosureGroup("\(plan.unavailable.count) unavailable cards") {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(plan.unavailable) { entry in
                                    entryRow(entry, hideText: false)
                                }
                            }
                            .padding(.top, 6)
                        }
                    }
                }
            }
        }
    }

    private var schedule: some View {
        let forecast = shadowing.reviewForecast
        let index = min(max(0, selectedDay), max(0, forecast.count - 1))
        let fresh = shadowing.reviewNewCards
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ForEach(Array(forecast.enumerated()), id: \.element.id) { day in
                    Button {
                        selectedDay = day.offset
                    } label: {
                        VStack(spacing: 4) {
                            Text(day.offset == 0 ? "Today" : day.element.date.formatted(.dateTime.weekday(.abbreviated).day()))
                                .font(.caption)
                            Text("\(day.element.entries.count)").font(.title3.bold())
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(index == day.offset ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.06))
                        .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack {
                Stepper("Spread overdue reviews over \(balanceDays) days", value: $balanceDays, in: 2...14)
                    .frame(maxWidth: 360)
                Button("Spread Overdue Reviews…") { confirmsBalance = true }
                    .disabled(blocked || overdueCount(forecast) == 0)
                Spacer()
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if forecast.indices.contains(index) {
                        if forecast[index].entries.isEmpty {
                            empty("No previously practiced cards are scheduled for this day.")
                        }
                        ForEach(forecast[index].entries) { entry in
                            entryRow(entry, hideText: false)
                        }
                    }
                    if !fresh.isEmpty {
                        DisclosureGroup("\(fresh.count) new cards") {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(fresh) { entry in
                                    entryRow(entry, hideText: false)
                                }
                            }
                            .padding(.top, 6)
                        }
                    }
                }
            }
        }
    }

    private var history: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                if shadowing.dailyReview.history.isEmpty {
                    empty("Your completed reviews will appear here.")
                }
                ForEach(Array(shadowing.dailyReview.history.reversed())) { record in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(record.deckName).font(.headline)
                            Text(record.rating.title)
                                .foregroundColor(record.rating == .again ? .orange : .accentColor)
                            if record.focused == true {
                                Text("Focused practice").font(.caption).foregroundColor(.secondary)
                            }
                            if record.retry {
                                Text("Retry").font(.caption).foregroundColor(.secondary)
                            } else if record.isNew {
                                Text("New card").font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            Text(record.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundColor(.secondary)
                        }
                        Text(record.text.isEmpty ? "(No transcript)" : record.text)
                        if let next = record.nextDue {
                            Text("Next review: \(next.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Color.secondary.opacity(0.06))
                    .cornerRadius(8)
                }
            }
        }
    }

    private func activePractice(_ item: ShadowingReviewItem, card: ShadowingCard) -> some View {
        let session = shadowing.dailyReview.session
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(deckName(item.key.deckID)).font(.headline)
                    if let title = session?.focusedTitle {
                        Text("Focused practice: \(title)").foregroundColor(.accentColor)
                    }
                    if item.retry {
                        Text("Retry").foregroundColor(.orange)
                    } else if item.isNew {
                        Text("New card").foregroundColor(.accentColor)
                    }
                    Spacer()
                    if let session {
                        Text("Card \(session.position + 1) of \(session.items.count)")
                            .foregroundColor(.secondary)
                    }
                }
                if let session {
                    ProgressView(value: Double(session.position), total: Double(max(1, session.items.count)))
                }
                Text("\(card.turn.speaker) — \(shadowing.title(for: card.turn.trackID))")
                    .foregroundColor(.secondary)
                HStack {
                    if shadowing.speaking {
                        Label("Your turn — \(Int(ceil(shadowing.remainingSpeakingTime))) seconds", systemImage: "mic.fill")
                    } else if shadowing.awaitingRating {
                        Label("How well did you remember this turn?", systemImage: "checkmark.circle")
                    } else {
                        Label("Listen and repeat", systemImage: "ear")
                    }
                    Spacer()
                    Text("Repetition \(shadowing.repetition) of \(session?.settings.repetitions ?? 1)")
                        .foregroundColor(.secondary)
                }
                .font(.headline)
                if shadowing.showsTranscript {
                    Text(card.turn.text.isEmpty ? "This turn has no transcript. Repeat what you hear." : card.turn.text)
                        .font(.title2)
                        .textSelection(.enabled)
                } else {
                    Button("Reveal Transcript") { shadowing.revealTranscript() }
                }
                if !card.note.isEmpty {
                    Text(card.note).foregroundColor(.secondary)
                }
                ShadowingCoachingNoteView(shadowing: shadowing, key: item.key, turn: card.turn)
                    .id(item.id)
                HStack {
                    Button("Listen Again") { shadowing.listenAgain() }
                    if shadowing.speaking {
                        Button(shadowing.countdownPaused ? "Resume Countdown" : "Pause Countdown") {
                            shadowing.toggleCountdown()
                        }
                        Button("Finished Speaking") { shadowing.finishSpeaking() }
                    }
                    Spacer()
                    Button("Skip") { _ = shadowing.skipDailyReview() }
                    Menu("Postpone") {
                        Button("Tomorrow") { _ = shadowing.rescheduleReview(item.key, inDays: 1) }
                        Button("In 3 Days") { _ = shadowing.rescheduleReview(item.key, inDays: 3) }
                        Button("In 7 Days") { _ = shadowing.rescheduleReview(item.key, inDays: 7) }
                    }
                    .fixedSize()
                    Button("Pause and Save Session") { shadowing.stop() }
                    if session?.focusedTitle != nil {
                        Button("Finish and Show Summary") {
                            if shadowing.finishFocusedPracticeEarly() {
                                hiddenFocusedSummary = nil
                                tab = .today
                            }
                        }
                        .disabled(blocked)
                    }
                }
                Divider()
                HStack(spacing: 12) {
                    ForEach(ShadowingRating.allCases) { rating in
                        Button {
                            _ = shadowing.rateDailyReview(rating)
                        } label: {
                            VStack(spacing: 3) {
                                Text(rating.title).font(.headline)
                                Text(ShadowingReviewPlanner.intervalDescription(rating, card: card, at: shadowing.now()))
                                    .font(.caption)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                        }
                        .disabled(blocked)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color.accentColor.opacity(0.08))
            .cornerRadius(10)
        }
    }

    private func entryRow(_ entry: ShadowingReviewEntry, hideText: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(entry.deckName) — \(shadowing.title(for: entry.card.turn.trackID)) \(SpeakerMapTime.format(entry.card.turn.start))")
                    .font(.caption).foregroundColor(.secondary)
                Text(hideText ? "Transcript hidden until practice" : (entry.card.turn.text.isEmpty ? "(No transcript)" : entry.card.turn.text))
                if entry.isNew {
                    Text("New card").font(.caption).foregroundColor(.accentColor)
                } else if let due = entry.card.dueAt {
                    Text(due <= shadowing.now() ? "Due now" : "Due \(due.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption).foregroundColor(.secondary)
                }
                if let coaching = entry.card.coachingNote {
                    Text("Coaching note (\(coaching.focus.title)): \(coaching.text)")
                        .font(.caption).foregroundColor(.secondary)
                        .lineLimit(3)
                }
                if let problem = entry.problem {
                    Text(problem).font(.caption).foregroundColor(.orange)
                }
            }
            Spacer()
            Menu("Reschedule") {
                Button("Today") { _ = shadowing.rescheduleReview(entry.key, inDays: 0) }
                Divider()
                Button("Tomorrow") { _ = shadowing.rescheduleReview(entry.key, inDays: 1) }
                Button("In 3 Days") { _ = shadowing.rescheduleReview(entry.key, inDays: 3) }
                Button("In 7 Days") { _ = shadowing.rescheduleReview(entry.key, inDays: 7) }
                Button("In 14 Days") { _ = shadowing.rescheduleReview(entry.key, inDays: 14) }
            }
            .fixedSize()
            .disabled(blocked)
        }
        .padding(10)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(8)
    }

    private var settingsEditor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Daily Review Settings").font(.headline)
            Stepper("Daily reviews: \(draft.dailyReviews)", value: $draft.dailyReviews, in: 1...200)
            Stepper("New cards per day: \(draft.dailyNewCards)", value: $draft.dailyNewCards, in: 0...50)
            Stepper("Session length: \(draft.sessionMinutes) minutes", value: $draft.sessionMinutes, in: 1...120)
            Stepper("Repetitions: \(draft.repetitions)", value: $draft.repetitions, in: 1...5)
            Toggle("Hide transcripts before practice", isOn: $draft.hideTranscript)
            Toggle("Repeat forgotten cards at the end of the session", isOn: $draft.retryForgottenCards)
            Divider()
            Text("Included practice decks").font(.subheadline.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(shadowing.storage.saved.decks) { deck in
                        Toggle(deck.name, isOn: Binding(
                            get: { !draft.excludedDeckIDs.contains(deck.id) },
                            set: { included in
                                draft.excludedDeckIDs.removeAll { $0 == deck.id }
                                if !included { draft.excludedDeckIDs.append(deck.id) }
                            }
                        ))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 140)
            Text("Limits apply to new sessions. Listening and speaking settings apply to the next session you start.")
                .font(.caption).foregroundColor(.secondary)
            if let error = shadowing.storage.errorText {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") {
                    showsSettings = false
                    shadowing.storage.dismissError()
                }
                Button("Save") {
                    if shadowing.updateReviewSettings(draft) { showsSettings = false }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    private func deckName(_ id: UUID) -> String {
        shadowing.storage.saved.decks.first(where: { $0.id == id })?.name ?? "Removed practice deck"
    }

    private func overdueCount(_ forecast: [ShadowingForecastDay]) -> Int {
        let today = shadowing.reviewCalendar.startOfDay(for: shadowing.now())
        return forecast.first?.entries.filter {
            $0.problem == nil && ($0.card.dueAt ?? today) < today
        }.count ?? 0
    }

    private func minutes(_ seconds: TimeInterval) -> String {
        if seconds <= 0 { return "0 minutes" }
        let value = max(1, Int(ceil(seconds / 60)))
        return value == 1 ? "1 minute" : "\(value) minutes"
    }

    private func empty(_ text: String) -> some View {
        Text(text)
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity, minHeight: 100)
    }
}
