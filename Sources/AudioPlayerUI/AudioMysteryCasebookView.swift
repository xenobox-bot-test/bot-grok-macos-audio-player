import SwiftUI
import AudioPlayerCore

public typealias AudioMysteryModel = AudioProjectModel<AudioMysteryProject>

private struct MysteryClueDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let clue: MysteryClue
}

private struct MysterySuspectDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let suspect: MysterySuspect
}

struct AudioMysteryCasebookView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: AudioMysteryModel
    let close: () -> Void

    @State private var clueDraft: MysteryClueDraft?
    @State private var suspectDraft: MysterySuspectDraft?
    @State private var accused: UUID?
    @State private var reasoning = ""
    @State private var confirmReopen = false
    @State private var deletingSuspect: UUID?

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Audio Mystery Casebook",
            introduction: "Investigate a mystery episode by collecting clues, checking suspects' alibis, finding contradictions, and making an accusation supported by verified evidence.",
            close: close,
            make: { try AudioMysteryProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                controls(project)
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
            }
            Divider()
            suspectsSection(project)
            Divider()
            cluesSection(project)
            Divider()
            accusationSection(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project, canExportText: !project.clues.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
            Text("JSON transfers include suspects and clues. Imported clues must be verified again.")
                .font(.caption).foregroundColor(.secondary)
        }
        .sheet(item: $clueDraft) { value in
            MysteryClueEditor(draft: value, model: model, close: { clueDraft = nil })
        }
        .sheet(item: $suspectDraft) { value in
            MysterySuspectEditor(draft: value, model: model, close: { suspectDraft = nil })
        }
        .confirmationDialog("Reopen this case and clear its accusation history?", isPresented: $confirmReopen) {
            Button("Reopen Case", role: .destructive) {
                if let id = model.state.selectedID {
                    _ = model.edit(id) { try $0.reopen() }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this suspect and their accusations? Their clues will become unassigned.",
                            isPresented: Binding<Bool>(
                                get: { deletingSuspect != nil },
                                set: { if !$0 { deletingSuspect = nil } }
                            ), presenting: deletingSuspect) { suspect in
            Button("Delete Suspect", role: .destructive) {
                if let id = model.state.selectedID {
                    _ = model.edit(id) { try $0.removeSuspect(suspect) }
                }
                deletingSuspect = nil
            }
            Button("Cancel", role: .cancel) { deletingSuspect = nil }
        }
    }

    private func controls(_ project: AudioMysteryProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Playback", selection: Binding<MysteryPlaybackMode>(
                get: { project.mode },
                set: { mode in
                    _ = model.edit(project.id) { try $0.configure(mode: mode, suspect: $0.suspectFilter) }
                }
            )) {
                ForEach(MysteryPlaybackMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            HStack {
                Picker("Suspect", selection: Binding<UUID?>(
                    get: { project.suspectFilter },
                    set: { suspect in
                        _ = model.edit(project.id) { try $0.configure(mode: $0.mode, suspect: suspect) }
                    }
                )) {
                    Text("All Suspects").tag(UUID?.none)
                    ForEach(project.suspects) { suspect in
                        Text(suspect.name).tag(Optional(suspect.id))
                    }
                }
                Spacer()
                Text("\(project.clues.filter { $0.verified }.count) of \(project.clues.count) clues verified")
                    .foregroundColor(.secondary)
                Button("Start Over") { _ = model.edit(project.id) { $0.restart() } }
            }
            if project.playbackSegments.isEmpty {
                Label("No audio matches this playback mode", systemImage: "exclamationmark.circle")
                    .foregroundColor(.orange)
            }
        }
    }

    private func suspectsSection(_ project: AudioMysteryProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Suspects").font(.headline)
                Spacer()
                Button("Add Suspect") {
                    suspectDraft = MysterySuspectDraft(projectID: project.id, suspect: MysterySuspect())
                }
                .disabled(project.isSolved || project.suspects.count >= 30)
            }
            Text("Only verified clues affect suspicion scores. A confirmed alibi lowers the score by 3, and a contradicted alibi raises it by 2.")
                .font(.caption).foregroundColor(.secondary)
            if project.suspects.isEmpty {
                Text("No suspects yet.").foregroundColor(.secondary)
            }
            ForEach(project.rankedSuspects) { suspect in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(suspect.name).bold()
                        if suspect.dismissed {
                            Text("Dismissed").foregroundColor(.secondary)
                        }
                        Spacer()
                        Text("Suspicion: \(project.score(for: suspect.id))").monospacedDigit()
                    }
                    if !suspect.motive.isEmpty {
                        Text("Motive: \(suspect.motive)").textSelection(.enabled)
                    }
                    Text(suspect.alibi.isEmpty ? "No alibi recorded" :
                         "Alibi: \(suspect.alibi) (\(suspect.alibiStatus.title))")
                        .font(.caption).foregroundColor(.secondary)
                    HStack {
                        Button("Edit…") {
                            suspectDraft = MysterySuspectDraft(projectID: project.id, suspect: suspect)
                        }
                        Button(suspect.dismissed ? "Restore Suspect" : "Dismiss Suspect") {
                            _ = model.edit(project.id) {
                                try $0.setDismissed(!suspect.dismissed, suspect: suspect.id)
                            }
                        }
                        Spacer()
                        Button("Delete", role: .destructive) { deletingSuspect = suspect.id }
                    }
                    .disabled(project.isSolved)
                }
                .padding(10)
                .background(Color.secondary.opacity(0.08))
                .cornerRadius(6)
            }
        }
    }

    private func cluesSection(_ project: AudioMysteryProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Clues").font(.headline)
                Spacer()
                Button("Add Clue") {
                    let start = project.position < project.audio.end - 0.1 ? project.position : project.audio.start
                    clueDraft = MysteryClueDraft(
                        projectID: project.id,
                        clue: MysteryClue(start: start, end: min(project.audio.end, start + 5),
                                          suspectID: project.suspectFilter)
                    )
                }
                .disabled(project.isSolved || project.clues.count >= 200)
            }
            if project.visibleClues.isEmpty {
                Text("No clues to show.").foregroundColor(.secondary)
            }
            ForEach(project.visibleClues) { clue in
                clueRow(clue, project: project)
            }
        }
    }

    private func clueRow(_ clue: MysteryClue, project: AudioMysteryProject) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(clue.title).bold()
                Text(clue.kind.title).foregroundColor(.secondary)
                Spacer()
                Text("\(AudioToolText.format(clue.start)) to \(AudioToolText.format(clue.end))")
                    .font(.caption).monospacedDigit()
            }
            if !clue.detail.isEmpty {
                Text(clue.detail).textSelection(.enabled)
            }
            Text("\(project.suspectName(clue.suspectID)), \(clue.effect.title), reliability \(clue.reliability)/3")
                .font(.caption).foregroundColor(.secondary)
            let conflicts = project.contradictions(of: clue.id)
            if !conflicts.isEmpty {
                Label("Contradicts: " + conflicts.map { $0.title }.joined(separator: ", "),
                      systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundColor(.orange)
            }
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(clue.id) }) {
                        _ = model.play(project.id)
                    }
                }
                Group {
                    Button(clue.verified ? "Mark Unverified" : "Verify") {
                        _ = model.edit(project.id) { try $0.setVerified(!clue.verified, clue: clue.id) }
                    }
                    Button("Edit…") {
                        clueDraft = MysteryClueDraft(projectID: project.id, clue: clue)
                    }
                    Spacer()
                    if clue.verified {
                        Label("Verified", systemImage: "checkmark.circle.fill").foregroundColor(.green)
                    }
                    Button("Delete", role: .destructive) {
                        _ = model.edit(project.id) { try $0.remove(clue.id) }
                    }
                }
                .disabled(project.isSolved)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func accusationSection(_ project: AudioMysteryProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Accusation").font(.headline)
            ForEach(project.accusations) { accusation in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(project.suspectName(accusation.suspectID)).bold()
                        Spacer()
                        Text(accusation.outcome.title)
                            .foregroundColor(accusation.outcome == .correct ? .green : .secondary)
                    }
                    Text(accusation.reasoning).textSelection(.enabled)
                    Text("Evidence: " + project.clues.filter { accusation.clueIDs.contains($0.id) }
                        .map { $0.title }.joined(separator: ", "))
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            if project.isSolved {
                HStack {
                    Label("Case solved", systemImage: "checkmark.seal.fill").foregroundColor(.green)
                    Spacer()
                    Button("Reopen Case…") { confirmReopen = true }
                }
            } else if project.pendingAccusation != nil {
                HStack {
                    Button("The Reveal Confirms This Accusation") {
                        _ = model.edit(project.id) { try $0.resolveAccusation(correct: true) }
                    }
                    Button("The Reveal Disproves It") {
                        _ = model.edit(project.id) { try $0.resolveAccusation(correct: false) }
                    }
                    Button("Withdraw") {
                        _ = model.edit(project.id) { try $0.withdrawAccusation() }
                    }
                }
            } else {
                Picker("Accuse", selection: $accused) {
                    Text("Choose a Suspect").tag(UUID?.none)
                    ForEach(project.suspects.filter { !$0.dismissed }) { suspect in
                        Text(suspect.name).tag(Optional(suspect.id))
                    }
                }
                TextField("Explain why the verified evidence points to this suspect", text: $reasoning, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                Button("Make Accusation") {
                    guard let suspect = accused else {
                        model.report(AudioToolError.invalid("Choose a suspect to accuse"))
                        return
                    }
                    let text = reasoning
                    if model.edit(project.id, { try $0.accuse(suspect, reasoning: text) }) {
                        reasoning = ""
                        accused = nil
                    }
                }
                .disabled(accused == nil || AudioToolText.clean(reasoning).isEmpty)
                Text("Changing evidence withdraws a pending accusation.")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }
}

private struct MysterySuspectEditor: View {
    let draft: MysterySuspectDraft
    @ObservedObject var model: AudioMysteryModel
    let close: () -> Void
    @State private var suspect: MysterySuspect
    @State private var error: String?

    init(draft: MysterySuspectDraft, model: AudioMysteryModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _suspect = State(initialValue: draft.suspect)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Suspect").font(.title2).bold()
            TextField("Name", text: $suspect.name).textFieldStyle(.roundedBorder)
            Text("Motive")
            TextEditor(text: $suspect.motive).frame(minHeight: 65)
                .border(Color.secondary.opacity(0.3))
            Text("Alibi")
            TextEditor(text: $suspect.alibi).frame(minHeight: 65)
                .border(Color.secondary.opacity(0.3))
            Picker("Alibi status", selection: $suspect.alibiStatus) {
                ForEach(MysteryAlibiStatus.allCases) { status in
                    Text(status.title).tag(status)
                }
            }
            .pickerStyle(.segmented)
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    let value = suspect
                    if model.edit(draft.projectID, { try $0.saveSuspect(value) }) {
                        close()
                    } else {
                        error = model.errorText ?? "Could not save the suspect"
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }
}

private struct MysteryClueEditor: View {
    let draft: MysteryClueDraft
    @ObservedObject var model: AudioMysteryModel
    let close: () -> Void
    @State private var clue: MysteryClue
    @State private var start: String
    @State private var end: String
    @State private var error: String?

    init(draft: MysteryClueDraft, model: AudioMysteryModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _clue = State(initialValue: draft.clue)
        _start = State(initialValue: String(draft.clue.start))
        _end = State(initialValue: String(draft.clue.end))
    }

    private var project: AudioMysteryProject? { model.project(draft.projectID) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Mystery Clue").font(.title2).bold()
            TextField("Title", text: $clue.title).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("to")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            Group {
                Picker("Kind", selection: $clue.kind) {
                    ForEach(MysteryClueKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                Picker("Suspect", selection: $clue.suspectID) {
                    Text("Unassigned").tag(UUID?.none)
                    ForEach(project?.suspects ?? []) { suspect in
                        Text(suspect.name).tag(Optional(suspect.id))
                    }
                }
                Picker("Effect", selection: $clue.effect) {
                    ForEach(MysteryEvidenceEffect.allCases) { effect in
                        Text(effect.title).tag(effect)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(clue.suspectID == nil)
                Picker("Contradicts", selection: $clue.contradictsID) {
                    Text("No Contradiction").tag(UUID?.none)
                    ForEach((project?.clues ?? []).filter { $0.id != clue.id }) { other in
                        Text(other.title).tag(Optional(other.id))
                    }
                }
            }
            Stepper("Reliability: \(clue.reliability)/3", value: $clue.reliability, in: 1...3)
            Text("Details")
            TextEditor(text: $clue.detail).frame(minHeight: 80)
                .border(Color.secondary.opacity(0.3))
            Toggle("Verified", isOn: $clue.verified)
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    private func save() {
        do {
            var value = clue
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the clue"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
