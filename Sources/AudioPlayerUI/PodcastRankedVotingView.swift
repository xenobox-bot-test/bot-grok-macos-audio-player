import SwiftUI
import AudioPlayerCore

public typealias PodcastRankedVotingModel = AudioProjectModel<PodcastRankedVotingProject>

struct PodcastRankedVotingView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastRankedVotingModel
    let close: () -> Void

    @State private var candidateDraft: RankedCandidateDraft?
    @State private var deletionDraft: RankedCandidateDraft?
    @State private var ballotDraft: RankedBallotDraft?
    @State private var confirmClear = false

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Ranked Voting",
            introduction: "Let listeners rank segments of an episode and find a winner through rounds of ranked voting.",
            close: close,
            make: { try PodcastRankedVotingProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
            }
            Divider()
            controls(project)
            Divider()
            candidateList(project)
            Divider()
            ballotList(project)
            Divider()
            roundList(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project,
                canExportText: project.hasEntries,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $candidateDraft) { value in
            RankedCandidateEditor(draft: value, model: model, close: { candidateDraft = nil })
        }
        .sheet(item: $ballotDraft) { value in
            RankedBallotEditor(draft: value, model: model, close: { ballotDraft = nil })
        }
        .confirmationDialog("Delete this candidate?", isPresented: Binding<Bool>(
            get: { deletionDraft != nil },
            set: { if !$0 { deletionDraft = nil } }
        ), presenting: deletionDraft) { value in
            Button("Delete Candidate and Its Ballots", role: .destructive) {
                _ = model.edit(value.projectID) { try $0.removeCandidate(value.candidate.id, removeBallots: true) }
                deletionDraft = nil
            }
            Button("Cancel", role: .cancel) { deletionDraft = nil }
        } message: { _ in
            Text("Every ballot that ranks this candidate will also be deleted.")
        }
        .confirmationDialog("Clear all ballots?", isPresented: $confirmClear) {
            Button("Clear Ballots", role: .destructive) {
                if let id = model.state.selectedID {
                    _ = model.edit(id) { try $0.clearBallots() }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func controls(_ project: PodcastRankedVotingProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(project.closed ? "Voting closed" : "Voting open").font(.headline)
                Text("\(project.ballots.count) ballots").foregroundColor(.secondary)
                Spacer()
                if project.closed {
                    Button("Reopen Voting") {
                        _ = model.edit(project.id) { try $0.reopenVoting() }
                    }
                } else {
                    Button("Close Voting") {
                        _ = model.edit(project.id) { try $0.closeVoting() }
                    }
                    .disabled(project.candidates.count < 2 || project.ballots.isEmpty)
                }
            }
            Toggle("Allow listeners to rank only some candidates", isOn: Binding<Bool>(
                get: { project.allowPartialBallots },
                set: { allowed in
                    _ = model.edit(project.id) { try $0.setPartialBallots(allowed) }
                }
            ))
            .disabled(project.closed)
            if project.closed {
                if let winner = project.winner, let value = project.candidate(winner) {
                    Label("Winner: \(value.title)", systemImage: "trophy.fill")
                        .foregroundColor(.green)
                } else {
                    Text("No candidate won this vote.").foregroundColor(.orange)
                }
            }
        }
    }

    private func candidateList(_ project: PodcastRankedVotingProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Candidate Segments").font(.headline)
                Spacer()
                Button("Add Candidate") {
                    let start = min(project.position, max(0, project.audio.end - 0.1))
                    candidateDraft = RankedCandidateDraft(
                        projectID: project.id,
                        candidate: PodcastRankedCandidate(start: start, end: min(project.audio.end, start + 5))
                    )
                }
                .disabled(project.closed || project.candidates.count >= 20)
            }
            if project.candidates.isEmpty {
                Text("Add at least two segments for listeners to rank.").foregroundColor(.secondary)
            }
            ForEach(project.candidates) { value in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(value.title).font(.headline)
                        Text("\(AudioToolText.format(value.start)) to \(AudioToolText.format(value.end))")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Play") {
                        if model.edit(project.id, undo: false, { try $0.select(value.id) }) {
                            _ = model.play(project.id)
                        }
                    }
                    .disabled(project.closed && project.winner != nil && project.winner != value.id)
                    if !project.closed {
                        Button("Edit…") {
                            candidateDraft = RankedCandidateDraft(projectID: project.id, candidate: value)
                        }
                        Button("Delete", role: .destructive) {
                            deletionDraft = RankedCandidateDraft(projectID: project.id, candidate: value)
                        }
                    }
                }
                .padding(8)
                .background(Color.secondary.opacity(0.08))
                .cornerRadius(6)
            }
        }
    }

    private func ballotList(_ project: PodcastRankedVotingProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Ballots").font(.headline)
                Spacer()
                Button("Add Ballot") {
                    ballotDraft = RankedBallotDraft(
                        projectID: project.id,
                        ballot: PodcastRankedBallot(voter: "", choices: []),
                        editing: false
                    )
                }
                .disabled(project.closed || project.candidates.count < 2 || project.ballots.count >= 500)
                Button("Clear Ballots", role: .destructive) { confirmClear = true }
                    .disabled(project.closed || project.ballots.isEmpty)
            }
            if project.ballots.isEmpty {
                Text("Record each listener's choices in order of preference.").foregroundColor(.secondary)
            }
            ForEach(project.ballots) { ballot in
                HStack {
                    Text(ballot.voter).font(.headline)
                    Spacer()
                    Text(ballot.choices.compactMap { project.candidate($0)?.title }.joined(separator: " → "))
                        .foregroundColor(.secondary)
                    if !project.closed {
                        Button("Edit…") {
                            ballotDraft = RankedBallotDraft(projectID: project.id, ballot: ballot, editing: true)
                        }
                        Button("Delete", role: .destructive) {
                            _ = model.edit(project.id) { try $0.removeBallot(ballot.id) }
                        }
                    }
                }
            }
        }
    }

    private func roundList(_ project: PodcastRankedVotingProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(project.closed ? "Final Results" : "Current Results").font(.headline)
            Text("If no candidate has a majority, the candidate with the fewest votes is eliminated and its ballots move to the next choice. Ties eliminate the candidate added later.")
                .font(.caption).foregroundColor(.secondary)
            ForEach(project.rounds) { round in
                VStack(alignment: .leading, spacing: 5) {
                    Text("Round \(round.number)").font(.headline)
                    ForEach(round.tallies) { tally in
                        HStack {
                            Text(project.candidate(tally.candidateID)?.title ?? "Missing candidate")
                            Spacer()
                            Text("\(tally.votes) votes").monospacedDigit()
                        }
                    }
                    Text("\(round.exhausted) ballots with no remaining choice")
                        .font(.caption).foregroundColor(.secondary)
                    if let eliminated = round.eliminated {
                        Text("Eliminated: \(project.candidate(eliminated)?.title ?? "Missing candidate")")
                            .foregroundColor(.orange)
                    }
                    if let winner = round.winner {
                        Text("Majority: \(project.candidate(winner)?.title ?? "Missing candidate")")
                            .foregroundColor(.green)
                    }
                }
                .padding(10)
                .background(Color.secondary.opacity(0.08))
                .cornerRadius(6)
            }
        }
    }
}

private struct RankedCandidateDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let candidate: PodcastRankedCandidate
}

private struct RankedCandidateEditor: View {
    let draft: RankedCandidateDraft
    @ObservedObject var model: PodcastRankedVotingModel
    let close: () -> Void
    @State private var candidateValue: PodcastRankedCandidate
    @State private var startText: String
    @State private var endText: String
    @State private var failureText: String?

    init(draft: RankedCandidateDraft, model: PodcastRankedVotingModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _candidateValue = State(initialValue: draft.candidate)
        _startText = State(initialValue: String(draft.candidate.start))
        _endText = State(initialValue: String(draft.candidate.end))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Candidate Segment").font(.title2).bold()
            TextField("Title", text: $candidateValue.title)
            HStack {
                TextField("Start", text: $startText)
                Text("to")
                TextField("End", text: $endText)
            }
            if let failureText { Text(failureText).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    do {
                        var value = candidateValue
                        value.start = try AudioToolText.parse(startText)
                        value.end = try AudioToolText.parse(endText)
                        let saved = value
                        if model.edit(draft.projectID, { try $0.saveCandidate(saved) }) {
                            close()
                        } else {
                            failureText = model.errorText ?? "Could not save the candidate"
                        }
                    } catch {
                        failureText = error.localizedDescription
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 480)
    }
}

private struct RankedBallotDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let ballot: PodcastRankedBallot
    let editing: Bool
}

private struct RankedBallotEditor: View {
    let draft: RankedBallotDraft
    @ObservedObject var model: PodcastRankedVotingModel
    let close: () -> Void
    @State private var voterName: String
    @State private var rankedChoices: [UUID]
    @State private var failureText: String?

    init(draft: RankedBallotDraft, model: PodcastRankedVotingModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _voterName = State(initialValue: draft.ballot.voter)
        _rankedChoices = State(initialValue: draft.ballot.choices)
    }

    private var candidates: [PodcastRankedCandidate] {
        model.project(draft.projectID)?.candidates ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ranked Ballot").font(.title2).bold()
            TextField("Listener name", text: $voterName)
                .disabled(draft.editing)
            Text("Choose candidates in order of preference.").foregroundColor(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(rankedChoices, id: \.self) { id in
                        HStack {
                            Text("\((rankedChoices.firstIndex(of: id) ?? 0) + 1).")
                                .monospacedDigit()
                            Text(candidates.first(where: { $0.id == id })?.title ?? "Missing candidate")
                            Spacer()
                            Button {
                                move(id, by: -1)
                            } label: {
                                Image(systemName: "arrow.up")
                            }
                            .disabled(rankedChoices.first == id)
                            Button {
                                move(id, by: 1)
                            } label: {
                                Image(systemName: "arrow.down")
                            }
                            .disabled(rankedChoices.last == id)
                            Button("Remove") {
                                rankedChoices.removeAll { $0 == id }
                            }
                        }
                    }
                    Divider()
                    ForEach(candidates.filter { !rankedChoices.contains($0.id) }) { value in
                        HStack {
                            Text(value.title)
                            Spacer()
                            Button("Add to Ranking") { rankedChoices.append(value.id) }
                        }
                    }
                }
            }
            .frame(minHeight: 180, maxHeight: 360)
            if let failureText { Text(failureText).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save Ballot") { saveBallot() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(rankedChoices.isEmpty)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 520)
    }

    private func move(_ id: UUID, by offset: Int) {
        guard let index = rankedChoices.firstIndex(of: id),
              rankedChoices.indices.contains(index + offset) else { return }
        rankedChoices.swapAt(index, index + offset)
    }

    private func saveBallot() {
        let voter = voterName
        let choices = rankedChoices
        if !draft.editing {
            let cleaned = AudioToolText.clean(voter).lowercased()
            if model.project(draft.projectID)?.ballots.contains(where: { $0.voter.lowercased() == cleaned }) == true {
                failureText = "This listener already has a ballot. Edit the existing ballot instead"
                return
            }
        }
        if model.edit(draft.projectID, { try $0.saveBallot(voter: voter, choices: choices) }) {
            close()
        } else {
            failureText = model.errorText ?? "Could not save the ballot"
        }
    }
}
