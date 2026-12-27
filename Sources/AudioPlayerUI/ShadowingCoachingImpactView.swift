import SwiftUI
import AudioPlayerCore

@MainActor
public extension SpeakerShadowingModel {
    var coachingImpactPreferences: ShadowingCoachingImpactPreferences {
        storage.saved.review.coachingImpact ?? ShadowingCoachingImpactPreferences()
    }

    @discardableResult
    func saveCoachingImpactPreferences(_ preferences: ShadowingCoachingImpactPreferences) -> Bool {
        guard canUseDailyReview() else { return false }
        return storage.change(nil, recordUndo: false) { state in
            try preferences.validate()
            state.review.coachingImpact = preferences
        }
    }

    @discardableResult
    func startCoachingImpactPractice(
        preferences: ShadowingCoachingImpactPreferences,
        omitted: Set<ShadowingReviewKey> = [],
        only: ShadowingReviewKey? = nil,
        expected: ShadowingCoachingImpactPlan? = nil
    ) -> Bool {
        guard canUseDailyReview() else { return false }
        if let session = dailyReview.session, !session.isFinished {
            storage.errorText = "Resume or end the saved review session before starting coaching practice"
            return false
        }
        do {
            let report = try learningReport()
            guard report.coachingPreferences == preferences else {
                throw SpeakerMapError.invalid("Coaching Impact filters changed. Review the current cards and start again")
            }
            let settings = dailyReview.settings
            let plan = try report.coachingImpact.plan(
                preferences: preferences,
                settings: settings,
                omitted: omitted,
                only: only
            )
            if let expected, expected.cards != plan.cards {
                throw SpeakerMapError.invalid("The cards for coaching practice changed. Review the current cards and start again")
            }
            guard !plan.items.isEmpty else {
                throw SpeakerMapError.invalid("There are no available cards for this coaching practice. Choose another filter or include more cards")
            }
            let title = preferences.focus.map { "Coaching Impact: \($0.title)" } ?? "Coaching Impact"
            var session = ShadowingReviewSession(items: plan.items, startedAt: now(), settings: settings)
            session.focusedTitle = title
            session.focusedID = UUID()
            session.focusedBaseTitle = title
            session.focusedRound = 1
            session.focusedResults = []
            let savedSession = session
            let saved = storage.change("Started coaching practice", recordUndo: false) { state in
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

    @discardableResult
    func exportCoachingImpact(to url: URL) -> Bool {
        guard canUseDailyReview(), let player else { return false }
        do {
            let report = try learningReport()
            let content = report.coachingImpact.markdown(
                preferences: report.coachingPreferences,
                calendar: reviewCalendar,
                includeTranscript: !dailyReview.settings.hideTranscript
            )
            let impact = report.coachingImpact
            let preferences = report.coachingPreferences
            let hasDeleted = preferences.showsRevisions && !impact.visibleDeletedRevisionCards(preferences).isEmpty
            guard !impact.visibleCards(preferences).isEmpty || hasDeleted else {
                throw SpeakerMapError.invalid("No coached cards match the current filters")
            }
            return storage.export(
                "# Speaker Shadowing Coaching Impact\n\n" + content,
                to: url,
                tracks: tracks,
                speakerMap: player.speakerMap
            )
        } catch {
            storage.errorText = error.localizedDescription
            return false
        }
    }
}

struct ShadowingCoachingImpactView: View {
    @ObservedObject var shadowing: SpeakerShadowingModel
    let report: ShadowingLearningReport
    @State private var omitted = Set<ShadowingReviewKey>()
    @State private var error: String?

    private var preferences: ShadowingCoachingImpactPreferences { report.coachingPreferences }
    private var impact: ShadowingCoachingImpactReport { report.coachingImpact }

    private var hasCustomFilters: Bool {
        var defaults = ShadowingCoachingImpactPreferences()
        defaults.includeRevisions = preferences.includeRevisions
        defaults.recovery = preferences.recovery
        return preferences != defaults
    }

    private var blocked: Bool {
        shadowing.storage.loadFailed || shadowing.sourceFailed
    }

    private var unfinished: Bool {
        shadowing.dailyReview.session.map { !$0.isFinished } ?? false
    }

    var body: some View {
        let planResult = Result {
            try impact.plan(preferences: preferences, settings: shadowing.dailyReview.settings, omitted: omitted)
        }
        let shown = impact.visibleCards(preferences)
        let deleted = impact.visibleDeletedRevisionCards(preferences)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Coaching Impact").font(.headline)
                Spacer()
                Button("Export Coaching Impact…") {
                    error = nil
                    if let url = SpeakerToolExportPanel.choose(name: "Speaker Shadowing Coaching Impact") {
                        if !shadowing.exportCoachingImpact(to: url) {
                            error = shadowing.storage.errorText ?? "Could not export coaching impact"
                        }
                    }
                }
                .disabled(blocked || (shown.isEmpty && (!preferences.showsRevisions || deleted.isEmpty)))
            }
            Text("Compare practice before and after your coaching notes using all retained history. Success means a Good or Easy rating. The period selected above does not change this comparison.")
                .font(.caption).foregroundColor(.secondary)
            if let error {
                HStack(alignment: .top) {
                    Text(error).foregroundColor(.red)
                    Spacer()
                    Button("Dismiss") { self.error = nil }
                }
                .font(.callout)
            }
            if !impact.cards.isEmpty || !impact.deletedRevisionCards.isEmpty {
                Toggle("Include revision history in Markdown reports", isOn: Binding(
                    get: { shadowing.coachingImpactPreferences.showsRevisions },
                    set: { include in
                        var next = shadowing.coachingImpactPreferences
                        next.includeRevisions = include ? nil : false
                        update(next)
                    }
                ))
                .disabled(blocked)
            }
            ShadowingCoachingRecoveryView(shadowing: shadowing, impact: impact, preferences: preferences)
            Group {
                ShadowingRestorationResultsView(shadowing: shadowing, impact: impact)
                ShadowingCoachingGoalsView(shadowing: shadowing)
            }
            if impact.cards.isEmpty {
                Text(impact.excludedCards > 0
                     ? "Coaching notes are only on suspended cards or in excluded decks."
                     : "Add a coaching note to a shadowing card to see whether practice improves after the note.")
                    .foregroundColor(.secondary)
                if hasCustomFilters {
                    Button("Reset Coaching Filters") { resetFilters() }
                        .disabled(blocked)
                }
            } else {
                filters
                counts
                focusBreakdown
                practiceControls(planResult)
                if shown.isEmpty {
                    Text("No coached cards match these filters.")
                        .foregroundColor(.secondary)
                }
                ForEach(shown) { card in
                    row(card, plan: try? planResult.get())
                }
                Text("A card is improved when its latest rating is Good or Easy and its success rate is higher than before, or when it succeeds without earlier practice. If its success rate is unchanged, it is maintained. A latest rating of Again or Hard, or a lower success rate, means it is still difficult.")
                    .font(.caption).foregroundColor(.secondary)
            }
            if !deleted.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Deleted coaching notes").font(.subheadline.bold())
                    Text("Restore a deleted note to use it again in practice.")
                        .font(.caption).foregroundColor(.secondary)
                    ForEach(deleted) { card in
                        VStack(alignment: .leading, spacing: 6) {
                            Text("\(card.speaker) — \(card.episode) \(SpeakerMapTime.format(card.entry.card.turn.start)) — \(card.entry.deckName)")
                                .font(.caption).foregroundColor(.secondary)
                            Text(shadowing.dailyReview.settings.hideTranscript
                                 ? "Transcript hidden until practice"
                                 : (card.entry.card.turn.text.isEmpty ? "(No transcript)" : card.entry.card.turn.text))
                            if let problem = card.entry.problem {
                                Text(problem).font(.caption).foregroundColor(.orange)
                            }
                            ShadowingCoachingRevisionsView(
                                shadowing: shadowing,
                                entry: card.entry,
                                comparison: card.comparison
                            )
                        }
                        .padding(10)
                        .background(Color.secondary.opacity(0.06))
                        .cornerRadius(8)
                    }
                }
            }
            if impact.excludedCards > 0 && !impact.cards.isEmpty {
                Text("\(impact.excludedCards) coached cards are suspended or in excluded decks and are not shown.")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<ShadowingCoachingImpactPreferences, Value>) -> Binding<Value> {
        Binding(
            get: { shadowing.coachingImpactPreferences[keyPath: keyPath] },
            set: { value in
                var next = shadowing.coachingImpactPreferences
                next[keyPath: keyPath] = value
                update(next)
            }
        )
    }

    private func update(_ next: ShadowingCoachingImpactPreferences) {
        guard next != shadowing.coachingImpactPreferences else { return }
        if shadowing.saveCoachingImpactPreferences(next) {
            error = nil
            omitted = []
        } else {
            error = shadowing.storage.errorText ?? "Could not save Coaching Impact filters"
        }
    }

    private func resetFilters() {
        var next = ShadowingCoachingImpactPreferences()
        next.includeRevisions = shadowing.coachingImpactPreferences.includeRevisions
        next.recovery = shadowing.coachingImpactPreferences.recovery
        update(next)
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("Compare with", selection: binding(\.basis)) {
                    ForEach(ShadowingCoachingBasis.allCases) { basis in
                        Text(basis.title).tag(basis)
                    }
                }
                .frame(maxWidth: 340)
                Spacer()
                if hasCustomFilters {
                    Button("Reset Coaching Filters") { resetFilters() }
                }
            }
            HStack {
                Picker("Focus", selection: binding(\.focus)) {
                    Text("All focus areas").tag(Optional<ShadowingCoachingFocus>.none)
                    ForEach(ShadowingCoachingFocus.allCases) { focus in
                        Text(focus.title).tag(Optional(focus))
                    }
                }
                .frame(maxWidth: 260)
                Picker("Show", selection: binding(\.filter)) {
                    ForEach(ShadowingCoachingImpactFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .frame(maxWidth: 300)
                Spacer()
            }
        }
        .disabled(blocked)
    }

    private var counts: some View {
        HStack(spacing: 12) {
            ForEach(ShadowingCoachingOutcome.allCases) { outcome in
                Button {
                    var next = preferences
                    let target = filter(for: outcome)
                    next.filter = preferences.filter == target ? .all : target
                    update(next)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(impact.count(outcome, focus: preferences.focus))")
                            .font(.title3.bold())
                            .foregroundColor(color(outcome))
                        Text(outcome.title).font(.caption)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(color(outcome).opacity(preferences.filter == filter(for: outcome) ? 0.18 : 0.06))
                    .cornerRadius(8)
                }
                .buttonStyle(.plain)
                .disabled(blocked)
                .accessibilityLabel("\(outcome.title): \(impact.count(outcome, focus: preferences.focus)) cards")
            }
        }
    }

    private var focusBreakdown: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Success by coaching focus").font(.subheadline.bold())
            ForEach(impact.focuses) { group in
                HStack(spacing: 10) {
                    Button(group.focus.title) {
                        var next = preferences
                        next.focus = preferences.focus == group.focus ? nil : group.focus
                        update(next)
                    }
                    .buttonStyle(.link)
                    .frame(width: 140, alignment: .leading)
                    .disabled(blocked)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Before: \(group.before.description) → After: \(group.after.description)")
                        Text("\(group.cards) cards, \(group.improved) improved, \(ShadowingCoachingScore.changeDescription(before: group.before, after: group.after))")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    ProgressView(value: group.after.rate ?? 0)
                        .frame(width: 100)
                        .accessibilityLabel("\(group.focus.title) success after coaching")
                }
                .padding(6)
                .background(preferences.focus == group.focus ? Color.accentColor.opacity(0.08) : Color.clear)
                .cornerRadius(6)
            }
        }
    }

    private func practiceControls(_ result: Result<ShadowingCoachingImpactPlan, Error>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Stepper("Up to \(preferences.limit) cards", value: binding(\.limit), in: 1...50)
                    .frame(maxWidth: 220)
                    .disabled(blocked)
                if !omitted.isEmpty {
                    Button("Include All") { omitted = [] }
                }
                Spacer()
                Button(preferences.filter == .maintained ? "Practice Maintained Cards" : "Practice Cards Not Yet Improved") {
                    if case .success(let plan) = result {
                        start(plan, only: nil)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(blocked || unfinished || ((try? result.get().items.isEmpty) ?? true))
            }
            switch result {
            case .success(let plan):
                Text("Next coaching session: \(plan.items.count) cards, about \(plan.items.isEmpty ? 0 : max(1, Int(ceil(plan.estimatedTime / 60)))) min")
                    .font(.subheadline)
                if plan.unavailable > 0 {
                    Text("\(plan.unavailable) selected cards are unavailable and will be skipped.")
                        .font(.caption).foregroundColor(.orange)
                }
            case .failure(let failure):
                Text(failure.localizedDescription).foregroundColor(.red)
            }
            if unfinished {
                HStack {
                    Text("Resume or end your saved session before starting coaching practice.")
                        .font(.caption).foregroundColor(.orange)
                    Button("Resume Saved Session") {
                        if !shadowing.resumeDailyReview() {
                            error = shadowing.storage.errorText ?? "Could not resume the saved session"
                        }
                    }
                    .disabled(blocked)
                }
            }
        }
    }

    private func row(_ card: ShadowingCoachingImpactCard, plan: ShadowingCoachingImpactPlan?) -> some View {
        let turn = card.entry.card.turn
        let selectable = preferences.filter.canPractice(card.outcome) && card.entry.problem == nil
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                if preferences.filter.canPractice(card.outcome) {
                    Toggle("Include card in coaching practice", isOn: Binding(
                        get: { !omitted.contains(card.id) },
                        set: { include in
                            if include {
                                omitted.remove(card.id)
                            } else {
                                omitted.insert(card.id)
                            }
                        }
                    ))
                    .labelsHidden()
                    .disabled(!selectable || blocked)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("\(card.speaker) — \(card.episode) \(SpeakerMapTime.format(turn.start)) — \(card.entry.deckName)")
                            .font(.caption).foregroundColor(.secondary)
                        Spacer()
                        Text(card.outcome.title)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(color(card.outcome))
                    }
                    Text(shadowing.dailyReview.settings.hideTranscript
                         ? "Transcript hidden until practice"
                         : (turn.text.isEmpty ? "(No transcript)" : turn.text))
                    Text("Before: \(card.before.description) → After: \(card.after.description) — \(card.changeDescription)")
                        .font(.caption)
                    if let latest = card.after.lastRating {
                        Text("Latest rating since note: \(latest.title)")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    if card.ignoredAttempts > 0 {
                        Text("Ignored \(card.ignoredAttempts) attempts recorded for a different version of this speaker turn.")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    if let problem = card.entry.problem {
                        Text(problem).font(.caption).foregroundColor(.orange)
                    }
                }
            }
            DisclosureGroup("Coaching note — \(card.note.focus.title)") {
                ShadowingCoachingNoteView(shadowing: shadowing, key: card.id, turn: turn, allowsCreation: false)
                    .padding(.top, 4)
            }
            .font(.callout)
            ShadowingCoachingRevisionsView(
                shadowing: shadowing,
                entry: card.entry,
                comparison: card.revisions
            )
            HStack {
                if plan?.items.contains(where: { $0.key == card.id }) == true {
                    Text("In next coaching session").font(.caption).foregroundColor(.accentColor)
                }
                Spacer()
                if card.outcome != .improved {
                    Button("Practice This Card") {
                        do {
                            let single = try impact.plan(
                                preferences: preferences,
                                settings: shadowing.dailyReview.settings,
                                only: card.id
                            )
                            start(single, only: card.id)
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                    .disabled(blocked || unfinished || card.entry.problem != nil)
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(8)
    }

    private func start(_ plan: ShadowingCoachingImpactPlan, only: ShadowingReviewKey?) {
        error = nil
        let started = shadowing.startCoachingImpactPractice(
            preferences: preferences,
            omitted: omitted,
            only: only,
            expected: plan
        )
        if !started {
            error = shadowing.storage.errorText
                ?? shadowing.storage.statusText
                ?? "Could not start coaching practice"
        }
    }

    private func filter(for outcome: ShadowingCoachingOutcome) -> ShadowingCoachingImpactFilter {
        switch outcome {
        case .improved: return .improved
        case .maintained: return .maintained
        case .stillDifficult: return .stillDifficult
        case .notPracticed: return .notPracticed
        }
    }

    private func color(_ outcome: ShadowingCoachingOutcome) -> Color {
        switch outcome {
        case .improved: return .green
        case .maintained: return .accentColor
        case .stillDifficult: return .orange
        case .notPracticed: return .secondary
        }
    }
}
