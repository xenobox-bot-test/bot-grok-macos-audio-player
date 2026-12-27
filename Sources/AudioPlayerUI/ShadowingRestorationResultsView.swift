import SwiftUI
import AudioPlayerCore

@MainActor
extension SpeakerShadowingModel {
    var restorationPreferences: ShadowingRestorationPreferences {
        storage.saved.review.restorationPreferences ?? ShadowingRestorationPreferences()
    }

    func restorationResults() throws -> ShadowingRestorationReport {
        try learningReport().coachingImpact.restorationResults(preferences: restorationPreferences)
    }

    @discardableResult
    func saveRestorationFilters(_ filters: ShadowingRestorationPreferences) -> Bool {
        guard canUseDailyReview() else { return false }
        var next = restorationPreferences
        next.filter = filters.filter
        next.focus = filters.focus
        next.minimumAttempts = filters.minimumAttempts
        let saved = next
        return storage.change(nil, recordUndo: false) { state in
            try saved.validate()
            state.review.restorationPreferences = saved
        }
    }

    @discardableResult
    func setRestorationKept(_ result: ShadowingRestorationResult, kept: Bool) -> Bool {
        guard canUseDailyReview() else { return false }
        do {
            let report = try restorationResults()
            guard let fresh = report.results.first(where: { $0.id == result.id }),
                  fresh == result, fresh.isCurrent else {
                throw SpeakerMapError.invalid("This restored coaching note or its practice changed. Review the current result")
            }
            if kept && !fresh.outcome.isIneffective {
                throw SpeakerMapError.invalid("Only restorations that did not help can be marked as kept")
            }
            var next = restorationPreferences
            let valid = Set(report.current.map { $0.id })
            next.decisions.removeAll { !valid.contains($0.id) || $0.id == fresh.id }
            if kept {
                next.decisions.append(ShadowingRestorationDecision(
                    id: fresh.id,
                    attempts: fresh.restored.score.attempts,
                    successes: fresh.restored.score.successes
                ))
            }
            let saved = next
            return storage.change(kept ? "Kept restored coaching note" : "Returned restored coaching note to review", recordUndo: false) { state in
                try saved.validate()
                state.review.restorationPreferences = saved
            }
        } catch {
            storage.errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func replaceRestoredCoachingNotes(_ replacements: [ShadowingRestorationReplacement]) -> Bool {
        guard canUseDailyReview(), let player else { return false }
        do {
            guard !replacements.isEmpty else {
                throw SpeakerMapError.invalid("Choose at least one restored coaching note to replace")
            }
            let report = try restorationResults()
            for replacement in replacements {
                guard let fresh = report.results.first(where: { $0.id == replacement.result.id }),
                      fresh == replacement.result else {
                    throw SpeakerMapError.invalid("Restored coaching results changed. Review them before replacing a note")
                }
                guard player.speakerMap.saved.turns.first(where: { $0.id == fresh.key.cardID }) == fresh.entry.card.turn else {
                    throw SpeakerMapError.invalid("A turn changed or was removed in Speaker Map. Update the practice deck before replacing coaching notes")
                }
            }
        } catch {
            storage.errorText = error.localizedDescription
            return false
        }
        let date = now()
        let message = replacements.count == 1
            ? "Replaced restored coaching note"
            : "Replaced \(replacements.count) restored coaching notes"
        let success = storage.change(message, recordUndo: false) { state in
            try state.replaceRestoredCoachingNotes(replacements, at: date)
        }
        if success {
            for replacement in replacements {
                updateCoachingNoteUndoHistory(for: replacement.result.key)
            }
        }
        return success
    }

    @discardableResult
    func exportRestorationResults(to url: URL, search: String) -> Bool {
        guard canUseDailyReview(), let player else { return false }
        do {
            let report = try restorationResults()
            let content = try report.markdown(
                preferences: restorationPreferences,
                search: search,
                includeTranscript: !dailyReview.settings.hideTranscript
            )
            return storage.export(content, to: url, tracks: tracks, speakerMap: player.speakerMap)
        } catch {
            storage.errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func startRestorationPractice(_ results: [ShadowingRestorationResult]) -> Bool {
        guard canUseDailyReview() else { return false }
        do {
            let report = try restorationResults()
            var cards: [ShadowingRestoredCoachingCard] = []
            for result in results {
                guard let fresh = report.results.first(where: { $0.id == result.id }),
                      fresh == result, fresh.isCurrent else {
                    throw SpeakerMapError.invalid("Restored coaching results changed. Review them before starting practice")
                }
                if fresh.outcome != .outdated {
                    cards.append(ShadowingRestoredCoachingCard(
                        key: fresh.key,
                        turn: fresh.entry.card.turn,
                        note: fresh.restored.note
                    ))
                }
            }
            guard !cards.isEmpty else {
                throw SpeakerMapError.invalid("None of the shown restored coaching cards are available for practice")
            }
            return startRestoredCoachingPractice(cards)
        } catch {
            storage.errorText = error.localizedDescription
            return false
        }
    }
}

struct ShadowingRestorationResultsView: View {
    @ObservedObject var shadowing: SpeakerShadowingModel
    let impact: ShadowingCoachingImpactReport

    @State private var expanded = true
    @State private var search = ""
    @State private var choices: [String: UUID] = [:]
    @State private var selected: [String: ShadowingRestorationReplacement] = [:]
    @State private var confirmation: [ShadowingRestorationReplacement] = []
    @State private var confirmsReplacement = false
    @State private var error: String?

    private var preferences: ShadowingRestorationPreferences { shadowing.restorationPreferences }
    private var blocked: Bool { shadowing.storage.loadFailed || shadowing.sourceFailed }
    private var unfinished: Bool {
        shadowing.dailyReview.session.map { !$0.isFinished } ?? false
    }

    var body: some View {
        if impact.hasRestoredCoachingNotes {
            let calculated = Result { try impact.restorationResults(preferences: preferences) }
            DisclosureGroup(isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 10) {
                    filters
                    if let error {
                        HStack(alignment: .top) {
                            Text(error).foregroundColor(.red)
                            Spacer()
                            Button("Dismiss") { self.error = nil }
                        }
                    }
                    switch calculated {
                    case .success(let report):
                        content(report)
                    case .failure(let failure):
                        Text(failure.localizedDescription).foregroundColor(.red)
                    }
                }
                .padding(.top, 8)
            } label: {
                Text("Results After Restoring Coaching Notes").font(.subheadline.bold())
            }
            .padding(10)
            .background(Color.blue.opacity(0.04))
            .cornerRadius(8)
            .confirmationDialog("Replace the restored coaching notes?", isPresented: $confirmsReplacement) {
                Button("Replace Notes") {
                    perform {
                        let success = shadowing.replaceRestoredCoachingNotes(confirmation)
                        if success {
                            selected = [:]
                            choices = [:]
                        }
                        confirmation = []
                        return success
                    }
                }
                Button("Cancel", role: .cancel) { confirmation = [] }
            } message: {
                Text("\(confirmation.count) coaching notes will be replaced. The notes used now will remain in revision history.")
            }
            .onChange(of: search) { _ in clearSelection() }
            .onChange(of: preferences) { _ in clearSelection() }
        }
    }

    private func clearSelection() {
        selected = [:]
        choices = [:]
    }

    private func perform(_ action: () -> Bool) {
        if action() {
            error = nil
        } else {
            error = shadowing.storage.errorText ?? "Could not complete this action for restored coaching notes"
        }
    }

    private func binding<Value>(
        _ keyPath: WritableKeyPath<ShadowingRestorationPreferences, Value>
    ) -> Binding<Value> {
        Binding(
            get: { shadowing.restorationPreferences[keyPath: keyPath] },
            set: { value in
                var next = shadowing.restorationPreferences
                next[keyPath: keyPath] = value
                perform { shadowing.saveRestorationFilters(next) }
            }
        )
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Compare practice immediately before each restoration with practice using the restored note. Keeping a note lasts until that card receives more practice.")
                .font(.caption).foregroundColor(.secondary)
            TextField("Search restored coaching notes", text: $search)
                .textFieldStyle(.roundedBorder)
            HStack {
                Picker("Show", selection: binding(\.filter)) {
                    ForEach(ShadowingRestorationFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                Picker("Focus", selection: binding(\.focus)) {
                    Text("All focuses").tag(ShadowingCoachingFocus?.none)
                    ForEach(ShadowingCoachingFocus.allCases) { focus in
                        Text(focus.title).tag(Optional(focus))
                    }
                }
            }
            HStack {
                Stepper(
                    "Minimum attempts after restoring: \(preferences.minimumAttempts)",
                    value: binding(\.minimumAttempts),
                    in: 1...20
                )
                Button("Reset Filters") {
                    search = ""
                    perform { shadowing.saveRestorationFilters(ShadowingRestorationPreferences()) }
                }
            }
        }
        .disabled(blocked)
    }

    private func available(_ result: ShadowingRestorationResult) -> Bool {
        !blocked && result.entry.problem == nil && !shadowing.sourceChanged(result.entry.card)
    }

    private func replacement(_ result: ShadowingRestorationResult) -> ShadowingRestorationReplacement? {
        guard result.canReplace, available(result),
              let revision = result.alternative(choices[result.id])?.revision else { return nil }
        return ShadowingRestorationReplacement(result: result, revision: revision)
    }

    @ViewBuilder
    private func content(_ report: ShadowingRestorationReport) -> some View {
        let shown = report.visible(
            preferences: preferences,
            search: search,
            includeTranscript: !shadowing.dailyReview.settings.hideTranscript
        )
        let current = report.current
        let ineffective = current.filter { $0.outcome.isIneffective && !$0.kept }.count
        let improved = current.filter {
            $0.outcome == .improved || $0.outcome == .successfulWithoutBaseline
        }.count
        let waiting = current.filter { $0.outcome == .waiting }.count
        let replacements = shown.compactMap { selected[$0.id] }
        let practicable = shown.filter {
            $0.isCurrent && $0.outcome != .outdated && available($0)
        }

        Text("Current restored notes: \(current.count). Improved or successful: \(improved). Did not help: \(ineffective). Needs more practice: \(waiting).")
            .font(.caption)
        HStack {
            Button("Practice Shown Cards") {
                perform { shadowing.startRestorationPractice(practicable) }
            }
            .disabled(blocked || unfinished || practicable.isEmpty)
            Button("Select Shown for Replacement") {
                for result in shown where !result.kept {
                    if let value = replacement(result) {
                        selected[result.id] = value
                    }
                }
            }
            .disabled(blocked || !shown.contains { !$0.kept && replacement($0) != nil })
            if !selected.isEmpty {
                Button("Clear Selection") { selected = [:] }
            }
            Spacer()
            Button("Export Results…") {
                if let url = SpeakerToolExportPanel.choose(name: "Restored Coaching Results") {
                    perform { shadowing.exportRestorationResults(to: url, search: search) }
                }
            }
            .disabled(blocked || shown.isEmpty)
        }
        if unfinished {
            Text("Resume or end the saved review session before starting another practice.")
                .font(.caption).foregroundColor(.secondary)
        }
        if !replacements.isEmpty {
            Button("Replace Selected (\(replacements.count))…") {
                confirmation = replacements
                confirmsReplacement = true
            }
            .disabled(blocked)
        }
        if shown.isEmpty {
            Text("No restored coaching notes match these filters.")
                .foregroundColor(.secondary)
        }
        ForEach(shown) { result in
            row(result)
        }
    }

    private func row(_ result: ShadowingRestorationResult) -> some View {
        let turn = result.entry.card.turn
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                Text("\(result.speaker) — \(result.episode) \(SpeakerMapTime.format(turn.start)) — \(result.entry.deckName)")
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                Text(result.outcome.title)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(result.outcome.isIneffective ? .orange : .secondary)
            }
            Text(shadowing.dailyReview.settings.hideTranscript
                 ? "Transcript hidden until practice"
                 : (turn.text.isEmpty ? "(No transcript)" : turn.text))
            Text("Restored from version \(result.restored.note.restoredFrom ?? 0) (\(result.restored.note.focus.title)): \(result.restored.note.text)")
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading) {
                    Text(result.beforeTitle).font(.caption)
                    Text(result.before.description)
                }
                VStack(alignment: .leading) {
                    Text("After restoring").font(.caption)
                    Text(result.restored.score.description)
                }
                Text(result.changeDescription).font(.caption)
            }
            if let problem = result.entry.problem {
                Text(problem).font(.caption).foregroundColor(.red)
            }
            if result.isCurrent && result.outcome.isIneffective {
                replacementControls(result)
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(6)
    }

    @ViewBuilder
    private func replacementControls(_ result: ShadowingRestorationResult) -> some View {
        if result.alternatives.isEmpty {
            Text("No other previous coaching version is available for this speaker turn.")
                .font(.caption).foregroundColor(.secondary)
        } else {
            HStack {
                Toggle("Select for replacement", isOn: Binding(
                    get: { selected[result.id] != nil },
                    set: { include in
                        if include {
                            selected[result.id] = replacement(result)
                        } else {
                            selected.removeValue(forKey: result.id)
                        }
                    }
                ))
                Picker("Alternative", selection: Binding<UUID?>(
                    get: { result.alternative(choices[result.id])?.revision?.id },
                    set: { value in
                        choices[result.id] = value
                        selected.removeValue(forKey: result.id)
                    }
                )) {
                    ForEach(result.alternatives) { alternative in
                        Text("Version \(alternative.number): \(alternative.score.description)")
                            .tag(alternative.revision?.id)
                    }
                }
                Button("Replace…") {
                    if let value = replacement(result) {
                        confirmation = [value]
                        confirmsReplacement = true
                    } else {
                        error = "The selected alternative is no longer available"
                    }
                }
            }
            .disabled(!available(result))
            if let chosen = result.alternative(choices[result.id]) {
                Text("\(chosen.note.focus.title): \(chosen.note.text)")
                    .font(.caption)
            } else {
                Text("The selected alternative is no longer available. Choose another version.")
                    .font(.caption).foregroundColor(.red)
                Button("Use Best Alternative") { choices.removeValue(forKey: result.id) }
            }
        }
        Button(result.kept ? "Review Again" : "Keep This Restored Note") {
            perform { shadowing.setRestorationKept(result, kept: !result.kept) }
        }
        .disabled(blocked)
    }
}
