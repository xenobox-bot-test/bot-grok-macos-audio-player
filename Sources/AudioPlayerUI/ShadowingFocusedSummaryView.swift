import SwiftUI
import AudioPlayerCore

struct ShadowingFocusedSummaryView: View {
    @ObservedObject var shadowing: SpeakerShadowingModel
    let identifier: String
    @State private var query = ShadowingCoachingQuery()

    private var blocked: Bool {
        shadowing.storage.loadFailed || shadowing.sourceFailed
    }

    private var unfinished: Bool {
        shadowing.dailyReview.session.map { !$0.isFinished } ?? false
    }

    var body: some View {
        switch Result(catching: { try shadowing.focusedSummary(identifier) }) {
        case .success(let summary):
            content(summary)
        case .failure(let error):
            Text(error.localizedDescription)
                .foregroundColor(.red)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func content(_ summary: ShadowingFocusedSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(summary.endedEarly ? "Focused Practice Summary — Finished Early" : "Focused Practice Summary")
                        .font(.title3.bold())
                    Text("\(summary.title), round \(summary.round), started \(summary.startedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                if query.isActive {
                    Button("Export Shown Cards…") {
                        if let url = SpeakerToolExportPanel.choose(name: "Filtered Focused Practice Summary") {
                            _ = shadowing.exportFilteredFocusedSummary(identifier, query: query, to: url)
                        }
                    }
                    .disabled(blocked || summary.filteredCards(
                        query,
                        tracks: shadowing.tracks,
                        includeTranscript: !shadowing.dailyReview.settings.hideTranscript
                    ).isEmpty)
                }
                Button("Export Summary…") {
                    if let url = SpeakerToolExportPanel.choose(name: "Focused Practice Summary") {
                        _ = shadowing.exportFocusedSummary(identifier, to: url)
                    }
                }
                .disabled(blocked)
            }

            HStack(spacing: 24) {
                metric("Improved", summary.cards(.improved).count, .green)
                metric("Still difficult", summary.cards(.difficult).count, .orange)
                metric("Skipped or not practiced", summary.cards(.unpracticed).count, .secondary)
                metric("Rated attempts", summary.attempts, .primary)
                Spacer()
            }

            if summary.reconstructed {
                Text("This earlier session was saved before detailed summaries were available. Its results come from the remaining review history.")
                    .font(.caption).foregroundColor(.secondary)
            }

            followUp(summary)

            let shown = summary.filteredCards(
                query,
                tracks: shadowing.tracks,
                includeTranscript: !shadowing.dailyReview.settings.hideTranscript
            )
            if !summary.cards.isEmpty {
                ShadowingCoachingFilterView(
                    query: $query,
                    shown: shown.count,
                    total: summary.cards.count,
                    hidesTranscript: shadowing.dailyReview.settings.hideTranscript
                )
                if query.isActive {
                    HStack {
                        if shown.isEmpty {
                            Text("No cards match these filters.").foregroundColor(.secondary)
                        }
                        Spacer()
                        Button("Use Only Shown Cards for Follow-up") {
                            _ = shadowing.selectFilteredFollowUpCards(identifier, query: query)
                        }
                        .disabled(blocked || !shown.contains(where: { $0.canPracticeAgain }))
                    }
                }
            }

            ForEach(ShadowingFocusedOutcome.allCases) { outcome in
                let cards = shown.filter { $0.outcome == outcome }
                if !cards.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(outcome.title) (\(cards.count))").font(.headline)
                        ForEach(cards) { card in
                            row(card, summary: summary)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func followUp(_ summary: ShadowingFocusedSummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch Result(catching: { try summary.followUpPlan(settings: shadowing.dailyReview.settings) }) {
            case .success(let plan):
                HStack {
                    Stepper("Repetitions: \(summary.repetitions)", value: Binding(
                        get: { summary.repetitions },
                        set: { _ = shadowing.setFocusedFollowUpRepetitions($0, summary: identifier) }
                    ), in: 1...5)
                    .frame(maxWidth: 220)
                    .disabled(blocked)
                    Spacer()
                    Button("Practice Remaining Cards (\(plan.items.count))") {
                        _ = shadowing.startFocusedFollowUp(identifier)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(blocked || unfinished || plan.items.isEmpty)
                }
                if !plan.items.isEmpty {
                    Text("Next practice: about \(max(1, Int(ceil(plan.estimatedTime / 60)))) min. Forgotten cards come first. Improved cards stay on their review schedule.")
                        .font(.caption).foregroundColor(.secondary)
                } else if !summary.cards.isEmpty && summary.cards(.improved).count == summary.cards.count {
                    Text("Every card in this session ended with Good or Easy. Continue with your scheduled reviews.")
                        .font(.caption).foregroundColor(.secondary)
                } else {
                    Text("No cards are selected and available for another practice now.")
                        .font(.caption).foregroundColor(.secondary)
                }
                if !plan.deferred.isEmpty {
                    Text("\(plan.deferred.count) selected cards exceed this session's time or card limit and will stay on their review schedule.")
                        .font(.caption).foregroundColor(.orange)
                }
                if unfinished {
                    Text("Resume or end your current review session before starting another practice.")
                        .font(.caption).foregroundColor(.orange)
                }
            case .failure(let error):
                Text(error.localizedDescription).foregroundColor(.red)
            }
        }
        .padding(10)
        .background(Color.accentColor.opacity(0.06))
        .cornerRadius(8)
    }

    private func row(_ card: ShadowingFocusedCardSummary, summary: ShadowingFocusedSummary) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if card.outcome != .improved {
                Toggle("Practice again", isOn: Binding(
                    get: { card.canPracticeAgain && !summary.excluded.contains(card.id) },
                    set: { _ = shadowing.setFocusedFollowUpCard(card.id, included: $0, summary: identifier) }
                ))
                .labelsHidden()
                .disabled(blocked || !card.canPracticeAgain)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
                    .accessibilityLabel("Improved")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("\(card.turn.speaker) — \(shadowing.title(for: card.turn.trackID)) \(SpeakerMapTime.format(card.turn.start))")
                    .font(.caption).foregroundColor(.secondary)
                Text(shadowing.dailyReview.settings.hideTranscript
                     ? "Transcript hidden until practice"
                     : (card.turn.text.isEmpty ? "(No transcript)" : card.turn.text))
                Text(card.ratingDescription)
                    .font(.caption).foregroundColor(.secondary)
                if card.before == .again, card.ratings.last == .hard {
                    Text("Better than before, but still rated Hard.")
                        .font(.caption).foregroundColor(.orange)
                }
                if let problem = card.problem ?? card.followUpBlocked {
                    Text(problem).font(.caption).foregroundColor(.orange)
                } else if card.changedSinceSession {
                    Text("This card changed after the session. Current rating: \(card.current?.lastRating?.title ?? "Not practiced").")
                        .font(.caption).foregroundColor(.secondary)
                }
                if card.current != nil && (card.outcome != .improved || card.coachingNote != nil) {
                    ShadowingCoachingNoteView(
                        shadowing: shadowing,
                        key: card.key,
                        turn: card.turn,
                        allowsCreation: card.outcome != .improved
                    )
                }
                if card.problem == nil, let due = card.current?.dueAt {
                    Text("Next scheduled review: \(due.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            Spacer()
        }
        .padding(10)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(8)
    }

    private func metric(_ title: String, _ value: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(value)").font(.title3.bold()).foregroundColor(color)
            Text(title).font(.caption).foregroundColor(.secondary)
        }
    }
}

struct ShadowingFocusedHistoryView: View {
    @ObservedObject var shadowing: SpeakerShadowingModel
    @State private var expanded = false
    @State private var selected: String?
    @State private var deleting: String?

    var body: some View {
        let current = shadowing.dailyReview.session
        let archive = shadowing.dailyReview.focusedArchive ?? []
        VStack(alignment: .leading, spacing: 10) {
            if let current, current.isFinished, current.focusedTitle != nil {
                DisclosureGroup("Latest Focused Practice Summary") {
                    ShadowingFocusedSummaryView(shadowing: shadowing, identifier: current.focusedIdentifier)
                        .padding(.top, 8)
                }
            }
            if !archive.isEmpty {
                DisclosureGroup("Previous Focused Practice Sessions (\(archive.count))", isExpanded: $expanded) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(archive, id: \.focusedIdentifier) { session in
                            HStack {
                                Button {
                                    if selected == session.focusedIdentifier {
                                        selected = nil
                                    } else {
                                        selected = session.focusedIdentifier
                                    }
                                } label: {
                                    HStack {
                                        Image(systemName: selected == session.focusedIdentifier ? "chevron.down" : "chevron.right")
                                        Text(session.focusedTitle ?? "Focused practice")
                                        Spacer()
                                        Text(session.startedAt.formatted(date: .abbreviated, time: .shortened))
                                            .foregroundColor(.secondary)
                                    }
                                }
                                .buttonStyle(.plain)
                                Button("Remove") { deleting = session.focusedIdentifier }
                                    .disabled(shadowing.storage.loadFailed)
                            }
                            if selected == session.focusedIdentifier {
                                ShadowingFocusedSummaryView(shadowing: shadowing, identifier: session.focusedIdentifier)
                                    .padding(.vertical, 6)
                            }
                        }
                        Text("The 10 most recent previous sessions are kept. Removing a summary does not change card progress.")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    .padding(.top, 8)
                }
            }
        }
        .confirmationDialog("Remove this saved summary?", isPresented: Binding(
            get: { deleting != nil },
            set: { if !$0 { deleting = nil } }
        )) {
            Button("Remove Summary", role: .destructive) {
                if let deleting {
                    if shadowing.deleteFocusedSummary(deleting), selected == deleting {
                        selected = nil
                    }
                }
                deleting = nil
            }
        } message: {
            Text("Card progress and review history will be kept.")
        }
    }
}
