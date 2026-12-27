import SwiftUI
import AudioPlayerCore

struct ShadowingRestoredCoachingCard: Equatable {
    var key: ShadowingReviewKey
    var turn: SpeakerTurn
    var note: ShadowingCoachingNote?
}

@MainActor
extension SpeakerShadowingModel {
    func coachingRecovery(search: String = "") throws -> ShadowingCoachingRecoveryResult {
        let report = try learningReport()
        return report.coachingImpact.coachingRecovery(
            preferences: coachingImpactPreferences,
            search: search,
            includeTranscript: !dailyReview.settings.hideTranscript,
            dismissals: storage.saved.review.coachingRecoveryDismissals ?? []
        )
    }

    @discardableResult
    func saveCoachingRecoveryPreferences(_ recovery: ShadowingCoachingRecoveryPreferences) -> Bool {
        var preferences = coachingImpactPreferences
        preferences.recovery = recovery == ShadowingCoachingRecoveryPreferences() ? nil : recovery
        return saveCoachingImpactPreferences(preferences)
    }

    @discardableResult
    func restoreCoachingRecovery(_ requests: [ShadowingCoachingRecoveryRequest]) -> Bool {
        guard canUseDailyReview(), let player else { return false }
        do {
            guard !requests.isEmpty else {
                throw SpeakerMapError.invalid("Choose at least one coaching note to restore")
            }
            let current = try coachingRecovery()
            for request in requests {
                guard let fresh = current.suggestions.first(where: { $0.id == request.id }),
                      fresh.hasSameComparison(as: request.suggestion),
                      fresh.candidates.contains(request.previous) else {
                    throw SpeakerMapError.invalid("Coaching suggestions changed. Review the current comparison before restoring")
                }
                guard player.speakerMap.saved.turns.first(where: { $0.id == request.id.cardID }) == request.suggestion.entry.card.turn else {
                    throw SpeakerMapError.invalid("A turn changed or was removed in Speaker Map. Update the practice deck before restoring coaching notes")
                }
            }
        } catch {
            storage.errorText = error.localizedDescription
            return false
        }
        let date = now()
        let message = requests.count == 1 ? "Restored coaching note" : "Restored \(requests.count) coaching notes"
        let success = storage.change(message, recordUndo: false) { state in
            try state.restoreCoachingRecovery(requests, at: date)
        }
        if success {
            for request in requests {
                updateCoachingNoteUndoHistory(for: request.id)
            }
        }
        return success
    }

    @discardableResult
    func dismissCoachingRecovery(_ suggestion: ShadowingCoachingRecoverySuggestion) -> Bool {
        guard canUseDailyReview() else { return false }
        do {
            let current = try coachingRecovery()
            guard current.suggestions.contains(where: { $0.hasSameComparison(as: suggestion) }) else {
                throw SpeakerMapError.invalid("Coaching suggestions changed. Review the current comparison before hiding it")
            }
        } catch {
            storage.errorText = error.localizedDescription
            return false
        }
        return storage.change(nil, recordUndo: false) { state in
            try state.dismissCoachingRecovery(suggestion)
        }
    }

    @discardableResult
    func showDismissedCoachingRecovery(_ keys: [ShadowingReviewKey]) -> Bool {
        guard canUseDailyReview() else { return false }
        let selected = Set(keys)
        return storage.change(nil, recordUndo: false) { state in
            state.review.coachingRecoveryDismissals?.removeAll { selected.contains($0.key) }
            if state.review.coachingRecoveryDismissals?.isEmpty == true {
                state.review.coachingRecoveryDismissals = nil
            }
        }
    }

    @discardableResult
    func exportCoachingRecovery(
        to url: URL,
        search: String,
        choices: [ShadowingReviewKey: UUID] = [:]
    ) -> Bool {
        guard canUseDailyReview(), let player else { return false }
        do {
            let result = try coachingRecovery(search: search)
            let requests = result.suggestions.compactMap { $0.request(choices[$0.id]) }
            guard !requests.isEmpty else {
                throw SpeakerMapError.invalid("No better previous coaching notes match the current filters")
            }
            return storage.export(
                result.markdown(requests: requests, includeTranscript: !dailyReview.settings.hideTranscript),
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
    func startRestoredCoachingPractice(_ restored: [ShadowingRestoredCoachingCard]) -> Bool {
        guard canUseDailyReview() else { return false }
        if let session = dailyReview.session, !session.isFinished {
            storage.errorText = "Resume or end the saved review session before starting coaching practice"
            return false
        }
        do {
            let report = try learningReport()
            let settings = dailyReview.settings
            try settings.validate()
            var items: [ShadowingReviewItem] = []
            var seen = Set<UUID>()
            var elapsed: TimeInterval = 0
            let budget = Double(settings.sessionMinutes) * 60
            for saved in restored {
                guard let card = report.coachingImpact.cards.first(where: { $0.id == saved.key }),
                      card.entry.problem == nil,
                      card.entry.card.turn == saved.turn,
                      card.note == saved.note,
                      !sourceChanged(card.entry.card),
                      !seen.contains(saved.key.cardID),
                      items.count < 50 else { continue }
                let time = settings.estimatedTime(for: saved.turn)
                if !items.isEmpty && elapsed + time > budget { continue }
                var item = ShadowingReviewItem(key: saved.key, turn: saved.turn, isNew: card.entry.isNew)
                item.expectedProgress = ShadowingProgress(card.entry.card)
                items.append(item)
                seen.insert(saved.key.cardID)
                elapsed += time
            }
            guard !items.isEmpty else {
                throw SpeakerMapError.invalid("None of the restored coaching cards are available for practice")
            }
            let title = "Restored Coaching Notes"
            var session = ShadowingReviewSession(items: items, startedAt: now(), settings: settings)
            session.focusedTitle = title
            session.focusedID = UUID()
            session.focusedBaseTitle = title
            session.focusedRound = 1
            session.focusedResults = []
            let savedSession = session
            let saved = storage.change("Started practice with restored coaching notes", recordUndo: false) { state in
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

struct ShadowingCoachingRecoveryView: View {
    @ObservedObject var shadowing: SpeakerShadowingModel
    let impact: ShadowingCoachingImpactReport
    let preferences: ShadowingCoachingImpactPreferences

    @State private var search = ""
    @State private var choices: [ShadowingReviewKey: UUID] = [:]
    @State private var selected: [ShadowingReviewKey: ShadowingCoachingRecoveryRequest] = [:]
    @State private var expanded: Set<ShadowingReviewKey> = []
    @State private var restored: [ShadowingRestoredCoachingCard] = []
    @State private var error: String?
    @State private var confirmation: [ShadowingCoachingRecoveryRequest] = []
    @State private var confirmsRestore = false
    @State private var showsDismissed = false

    private var options: ShadowingCoachingRecoveryPreferences {
        preferences.recovery ?? ShadowingCoachingRecoveryPreferences()
    }

    private var blocked: Bool {
        shadowing.storage.loadFailed || shadowing.sourceFailed
    }

    private var unfinished: Bool {
        shadowing.dailyReview.session.map { !$0.isFinished } ?? false
    }

    private var result: ShadowingCoachingRecoveryResult {
        impact.coachingRecovery(
            preferences: preferences,
            search: search,
            includeTranscript: !shadowing.dailyReview.settings.hideTranscript,
            dismissals: shadowing.storage.saved.review.coachingRecoveryDismissals ?? []
        )
    }

    var body: some View {
        let current = result
        if impact.hasCoachingRevisionHistory || !restored.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Better Previous Coaching Notes (\(current.suggestions.count))")
                        .font(.subheadline.bold())
                    Spacer()
                    Button("Export Suggestions…") {
                        if let url = SpeakerToolExportPanel.choose(name: "Better Previous Coaching Notes") {
                            if shadowing.exportCoachingRecovery(to: url, search: search, choices: choices) {
                                error = nil
                            } else {
                                error = shadowing.storage.errorText ?? "Could not export coaching suggestions"
                            }
                        }
                    }
                    .disabled(blocked || current.suggestions.isEmpty)
                }
                Text("These cards had a higher success rate with an earlier coaching note. This list follows the Focus filter above and compares only versions written for the current speaker turn.")
                    .font(.caption).foregroundColor(.secondary)
                filters
                if let error {
                    HStack(alignment: .top) {
                        Text(error).foregroundColor(.red)
                        Spacer()
                        Button("Dismiss") { self.error = nil }
                    }
                    .font(.callout)
                }
                if !restored.isEmpty {
                    restoredControls
                }
                if current.waitingForPractice > 0 {
                    Text("Cards needing more practice before comparison: \(current.waitingForPractice). Each version needs at least \(options.minimumAttempts) \(options.minimumAttempts == 1 ? "attempt" : "attempts").")
                        .font(.caption).foregroundColor(.secondary)
                }
                if current.suggestions.isEmpty {
                    Text("No better previous coaching notes match these filters.")
                        .foregroundColor(.secondary)
                } else {
                    batchControls(current.suggestions)
                    ForEach(current.suggestions) { suggestion in
                        row(suggestion)
                    }
                }
                if !current.dismissed.isEmpty {
                    DisclosureGroup("Hidden suggestions (\(current.dismissed.count))", isExpanded: $showsDismissed) {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(current.dismissed) { suggestion in
                                HStack {
                                    Text("\(suggestion.speaker) — \(suggestion.episode) \(SpeakerMapTime.format(suggestion.entry.card.turn.start)) — \(suggestion.entry.deckName)")
                                        .font(.caption)
                                    Spacer()
                                    Button("Show Again") {
                                        if shadowing.showDismissedCoachingRecovery([suggestion.id]) {
                                            error = nil
                                        } else {
                                            error = shadowing.storage.errorText ?? "Could not show this suggestion"
                                        }
                                    }
                                    .disabled(blocked)
                                }
                            }
                        }
                        .padding(.top, 6)
                    }
                }
            }
            .padding(10)
            .background(Color.orange.opacity(0.04))
            .cornerRadius(8)
            .confirmationDialog("Restore the selected coaching notes?", isPresented: $confirmsRestore) {
                Button("Restore Selected Notes") {
                    restore(confirmation)
                    confirmation = []
                }
                Button("Cancel", role: .cancel) {
                    confirmation = []
                }
            } message: {
                Text("\(confirmation.count) coaching notes will be restored together. Current notes will remain in each card's revision history.")
            }
            .onChange(of: search) { _ in
                selected = [:]
                choices = [:]
            }
            .onChange(of: preferences) { _ in selected = [:] }
        }
    }

    private func binding<Value>(
        _ keyPath: WritableKeyPath<ShadowingCoachingRecoveryPreferences, Value>
    ) -> Binding<Value> {
        Binding(
            get: { (shadowing.coachingImpactPreferences.recovery ?? ShadowingCoachingRecoveryPreferences())[keyPath: keyPath] },
            set: { value in
                var next = shadowing.coachingImpactPreferences.recovery ?? ShadowingCoachingRecoveryPreferences()
                next[keyPath: keyPath] = value
                saveOptions(next)
            }
        )
    }

    private func saveOptions(_ next: ShadowingCoachingRecoveryPreferences) {
        if shadowing.saveCoachingRecoveryPreferences(next) {
            error = nil
            selected = [:]
            choices = [:]
        } else {
            error = shadowing.storage.errorText ?? "Could not save comparison filters"
        }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Search speakers, decks, or coaching notes", text: $search)
                .textFieldStyle(.roundedBorder)
            HStack {
                Picker("Notes", selection: binding(\.scope)) {
                    ForEach(ShadowingCoachingRecoveryScope.allCases) { scope in
                        Text(scope.title).tag(scope)
                    }
                }
                Picker("Sort by", selection: binding(\.sort)) {
                    ForEach(ShadowingCoachingRecoverySort.allCases) { sort in
                        Text(sort.title).tag(sort)
                    }
                }
            }
            HStack {
                Stepper(
                    "Minimum attempts: \(options.minimumAttempts)",
                    value: binding(\.minimumAttempts),
                    in: 1...20
                )
                Picker("Minimum drop", selection: binding(\.minimumDrop)) {
                    Text("Any drop").tag(0)
                    Text("10 points").tag(10)
                    Text("25 points").tag(25)
                    Text("50 points").tag(50)
                    Text("75 points").tag(75)
                }
                if options != ShadowingCoachingRecoveryPreferences() || !search.isEmpty {
                    Button("Reset Comparison") {
                        search = ""
                        saveOptions(ShadowingCoachingRecoveryPreferences())
                    }
                }
            }
        }
        .disabled(blocked)
    }

    private func available(_ suggestion: ShadowingCoachingRecoverySuggestion) -> Bool {
        !blocked && !shadowing.sourceChanged(suggestion.entry.card)
    }

    private func selectedRequests(_ suggestions: [ShadowingCoachingRecoverySuggestion]) -> [ShadowingCoachingRecoveryRequest] {
        suggestions.compactMap { selected[$0.id] }
    }

    private func batchControls(_ suggestions: [ShadowingCoachingRecoverySuggestion]) -> some View {
        let requests = selectedRequests(suggestions)
        return HStack {
            Button("Select All Shown") {
                for suggestion in suggestions where available(suggestion) {
                    if let request = suggestion.request(choices[suggestion.id]) {
                        selected[suggestion.id] = request
                    }
                }
            }
            .disabled(blocked || !suggestions.contains(where: { available($0) }))
            if !requests.isEmpty {
                Button("Clear Selection") { selected = [:] }
            }
            Spacer()
            Button("Restore Selected (\(requests.count))…") {
                confirmation = requests
                confirmsRestore = true
            }
            .disabled(blocked || requests.isEmpty || requests.contains(where: { !available($0.suggestion) }))
        }
    }

    private func row(_ suggestion: ShadowingCoachingRecoverySuggestion) -> some View {
        let chosen = suggestion.candidate(choices[suggestion.id])
        let turn = suggestion.entry.card.turn
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Toggle("Select card for restoring", isOn: Binding(
                    get: { selected[suggestion.id] != nil },
                    set: { include in
                        if include {
                            selected[suggestion.id] = suggestion.request(choices[suggestion.id])
                        } else {
                            selected.removeValue(forKey: suggestion.id)
                        }
                    }
                ))
                .labelsHidden()
                .disabled(!available(suggestion))
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(suggestion.speaker) — \(suggestion.episode) \(SpeakerMapTime.format(turn.start)) — \(suggestion.entry.deckName)")
                        .font(.caption).foregroundColor(.secondary)
                    Text(shadowing.dailyReview.settings.hideTranscript
                         ? "Transcript hidden until practice"
                         : (turn.text.isEmpty ? "(No transcript)" : turn.text))
                }
                Spacer()
                if let chosen {
                    Text(suggestion.dropDescription(for: chosen))
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.orange)
                }
            }
            if let chosen {
                HStack(alignment: .top, spacing: 10) {
                    comparisonColumn(
                        title: suggestion.isDeleted ? "Without a coaching note" : "Current note",
                        note: suggestion.entry.card.coachingNote,
                        score: suggestion.currentScore
                    )
                    comparisonColumn(
                        title: "Version \(chosen.number)",
                        note: chosen.note,
                        score: chosen.score
                    )
                }
                HStack {
                    if suggestion.candidates.count > 1 {
                        Picker("Previous version", selection: Binding(
                            get: { chosen.revision?.id },
                            set: { value in
                                choices[suggestion.id] = value
                                if selected[suggestion.id] != nil {
                                    selected[suggestion.id] = suggestion.request(value)
                                }
                            }
                        )) {
                            ForEach(suggestion.candidates) { version in
                                Text("Version \(version.number): \(version.score.description)")
                                    .tag(version.revision?.id)
                            }
                        }
                        .frame(maxWidth: 300)
                    }
                    Button(expanded.contains(suggestion.id) ? "Hide Practice Details" : "Practice Details") {
                        if expanded.contains(suggestion.id) {
                            expanded.remove(suggestion.id)
                        } else {
                            expanded.insert(suggestion.id)
                        }
                    }
                    .buttonStyle(.link)
                    Spacer()
                    Button("Keep Current") {
                        if shadowing.dismissCoachingRecovery(suggestion) {
                            selected.removeValue(forKey: suggestion.id)
                            error = nil
                        } else {
                            error = shadowing.storage.errorText ?? "Could not hide this suggestion"
                        }
                    }
                    .disabled(blocked)
                    .help("Hide this suggestion until the coaching note changes or you show it again")
                    Button("Restore Version \(chosen.number)") {
                        if let request = suggestion.request(choices[suggestion.id]) {
                            restore([request])
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!available(suggestion))
                }
                if expanded.contains(suggestion.id) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Current comparison since \(suggestion.changedAt.formatted(date: .abbreviated, time: .shortened))")
                        if let revision = chosen.revision {
                            Text("Version \(chosen.number) was used from \(chosen.note.updatedAt.formatted(date: .abbreviated, time: .shortened)) to \(revision.endedAt.formatted(date: .abbreviated, time: .shortened)).")
                        }
                        Text("Restoring starts a new practice period and keeps your practice progress. The current note remains in revision history.")
                        if chosen.ignoredAttempts > 0 {
                            Text("Ignored \(chosen.ignoredAttempts) attempts for the previous version because the speaker turn was different.")
                        }
                    }
                    .font(.caption).foregroundColor(.secondary)
                }
            }
            if shadowing.sourceChanged(suggestion.entry.card) {
                Text("This turn changed or was removed in Speaker Map. Update the practice deck before restoring.")
                    .font(.caption).foregroundColor(.orange)
            } else if let problem = suggestion.entry.problem {
                Text(problem).font(.caption).foregroundColor(.orange)
            }
            if let request = selected[suggestion.id], !request.suggestion.hasSameComparison(as: suggestion) {
                Text("This comparison changed after you selected the card. Clear the selection and select it again.")
                    .font(.caption).foregroundColor(.orange)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(8)
    }

    private func comparisonColumn(
        title: String,
        note: ShadowingCoachingNote?,
        score: ShadowingCoachingScore
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(note.map { "\(title) — \($0.focus.title)" } ?? title)
                .font(.caption.weight(.semibold))
            Text(note?.text ?? "The coaching note was deleted.")
                .font(.callout)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Success: \(score.description)")
                .font(.caption)
            ProgressView(value: score.rate ?? 0)
                .accessibilityLabel("\(title) success rate")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(6)
    }

    private var restoredControls: some View {
        HStack {
            Text(restored.count == 1
                 ? "Restored 1 coaching note."
                 : "Restored \(restored.count) coaching notes.")
                .foregroundColor(.green)
            Spacer()
            Button("Practice Restored Cards") {
                if shadowing.startRestoredCoachingPractice(restored) {
                    restored = []
                    error = nil
                } else {
                    error = shadowing.storage.errorText ?? shadowing.storage.statusText ?? "Could not start practice"
                }
            }
            .disabled(blocked || unfinished)
            Button("Dismiss") { restored = [] }
        }
        .font(.callout)
    }

    private func restore(_ requests: [ShadowingCoachingRecoveryRequest]) {
        if shadowing.restoreCoachingRecovery(requests) {
            var next = restored.filter { saved in
                !requests.contains(where: { $0.id == saved.key })
            }
            for request in requests {
                if let card = shadowing.storage.saved.reviewCard(request.id) {
                    next.append(ShadowingRestoredCoachingCard(key: request.id, turn: card.turn, note: card.coachingNote))
                }
                selected.removeValue(forKey: request.id)
                choices.removeValue(forKey: request.id)
                expanded.remove(request.id)
            }
            restored = next
            error = nil
        } else {
            error = shadowing.storage.errorText ?? "Could not restore coaching notes"
        }
    }
}
