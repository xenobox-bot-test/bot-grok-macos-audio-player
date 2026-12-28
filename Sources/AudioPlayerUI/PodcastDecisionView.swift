import SwiftUI
import AudioPlayerCore

public typealias PodcastDecisionModel = AudioProjectModel<PodcastDecisionProject>

private enum PodcastDecisionDraft: Identifiable {
    case option(UUID, PodcastDecisionOption)
    case criterion(UUID, PodcastDecisionCriterion)
    case decision(UUID, PodcastDecisionOption)

    var id: String {
        switch self {
        case .option(let project, let option): return "option-\(project)-\(option.id)"
        case .criterion(let project, let criterion): return "criterion-\(project)-\(criterion.id)"
        case .decision(let project, let option): return "decision-\(project)-\(option.id)"
        }
    }
}

struct PodcastDecisionView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastDecisionModel
    let close: () -> Void

    @State private var draft: PodcastDecisionDraft?

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Decision Matrix",
            introduction: "Compare options discussed in an episode using weighted criteria, listen to the options in ranked order, and save your decision.",
            close: close,
            make: { try PodcastDecisionProject(name: $0, track: $1) }
        ) { project in
            PodcastDecisionQuestion(model: model, project: project)
            playback(project)
            Divider()
            criteria(project)
            Divider()
            options(project)
            Divider()
            transfer(project)
        }
        .sheet(item: $draft) { value in
            switch value {
            case .option(let projectID, let option):
                PodcastDecisionOptionEditor(projectID: projectID, initial: option, model: model,
                                            close: { draft = nil })
            case .criterion(let projectID, let criterion):
                PodcastDecisionCriterionEditor(projectID: projectID, initial: criterion, model: model,
                                               close: { draft = nil })
            case .decision(let projectID, let option):
                PodcastDecisionFinalEditor(projectID: projectID, option: option, model: model,
                                           close: { draft = nil })
            }
        }
    }

    @ViewBuilder
    private func playback(_ project: PodcastDecisionProject) -> some View {
        HStack {
            Text(project.audio.sourceTitle).font(.headline)
            Spacer()
            if project.leadingOptions.count > 1 {
                Text("Tie between \(project.leadingOptions.count) options").foregroundColor(.secondary)
            } else if let leader = project.leadingOptions.first {
                Text("Leading: \(leader.title)").foregroundColor(.secondary)
            }
        }
        if let choice = project.finalChoice {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Label("Decision: \(choice.title)", systemImage: "checkmark.seal.fill")
                        .foregroundColor(.green)
                    Spacer()
                    Button("Edit Reason…") { draft = .decision(project.id, choice) }
                    Button("Clear Decision") {
                        _ = model.edit(project.id) { try $0.decide(nil, reason: "") }
                    }
                }
                if !project.finalReason.isEmpty {
                    Text(project.finalReason).textSelection(.enabled)
                }
            }
        }
        Picker("Playback", selection: Binding<PodcastDecisionMode>(
            get: { model.project(project.id)?.mode ?? .ranked },
            set: { mode in _ = model.edit(project.id) { try $0.setMode(mode) } }
        )) {
            ForEach(PodcastDecisionMode.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        HStack {
            AudioProjectTransport(model: model, project: project)
            Button("Start Over") {
                _ = model.edit(project.id) { $0.restart() }
            }
        }
        ListenerEpisodeControls(
            player: player, model: model, project: project,
            duration: project.audio.end, position: project.position,
            replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
        )
    }

    @ViewBuilder
    private func criteria(_ project: PodcastDecisionProject) -> some View {
        HStack {
            Text("Criteria").font(.headline)
            Spacer()
            Button("Add Criterion…") {
                draft = .criterion(project.id, PodcastDecisionCriterion(name: ""))
            }
            .disabled(project.criteria.count >= 10)
        }
        ForEach(project.criteria) { criterion in
            HStack {
                Text(criterion.name)
                Spacer()
                Text("Weight \(criterion.weight)").foregroundColor(.secondary)
                Button("Edit…") { draft = .criterion(project.id, criterion) }
                Button("Delete", role: .destructive) {
                    _ = model.edit(project.id) { try $0.removeCriterion(criterion.id) }
                }
                .disabled(project.criteria.count <= 1)
            }
        }
    }

    @ViewBuilder
    private func options(_ project: PodcastDecisionProject) -> some View {
        HStack {
            Text("Options").font(.headline)
            Spacer()
            Button("Add Option…") {
                let start = project.position < project.audio.end - 0.1 ? project.position : project.audio.start
                draft = .option(project.id, PodcastDecisionOption(
                    title: "", start: start, end: min(project.audio.end, start + 30)))
            }
            .disabled(project.options.count >= 50)
        }
        if project.options.isEmpty {
            Text("No options yet. Add the alternatives discussed in this episode.")
                .foregroundColor(.secondary)
        }
        ForEach(project.rankedOptions) { option in
            optionRow(option, project: project)
        }
    }

    private func optionRow(_ option: PodcastDecisionOption, project: PodcastDecisionProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(option.title).bold()
                Text("\(AudioToolText.format(option.start)) to \(AudioToolText.format(option.end))")
                    .monospacedDigit().foregroundColor(.secondary)
                if project.mode != .fullEpisode && project.currentOptionID == option.id {
                    Text("Current").foregroundColor(.accentColor)
                }
                Spacer()
                if option.eliminated {
                    Text("Eliminated").foregroundColor(.secondary)
                } else if let score = project.score(for: option) {
                    Text(String(format: "%.2f / 5", locale: Locale(identifier: "en_US_POSIX"), score))
                        .monospacedDigit().bold()
                } else {
                    Text("\(option.scores.count) of \(project.criteria.count) scored")
                        .foregroundColor(.secondary)
                }
            }
            if !option.notes.isEmpty {
                Text(option.notes).textSelection(.enabled)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), alignment: .leading)],
                      alignment: .leading, spacing: 6) {
                ForEach(project.criteria) { criterion in
                    Picker(criterion.name, selection: Binding<Int>(
                        get: {
                            model.project(project.id)?.options.first(where: { $0.id == option.id })?
                                .scores[criterion.id.uuidString] ?? -1
                        },
                        set: { value in
                            _ = model.edit(project.id) {
                                try $0.setScore(value < 0 ? nil : value, optionID: option.id, criterionID: criterion.id)
                            }
                        }
                    )) {
                        Text("Not Scored").tag(-1)
                        ForEach(0...5, id: \.self) { score in
                            Text(String(score)).tag(score)
                        }
                    }
                }
            }
            .disabled(option.eliminated)
            HStack {
                Button("Play Audio") {
                    if model.edit(project.id, undo: false, { try $0.select(option.id) }) {
                        _ = model.play(project.id)
                    }
                }
                .disabled(option.eliminated)
                Button("Edit…") { draft = .option(project.id, option) }
                Button("Choose This Option…") { draft = .decision(project.id, option) }
                    .disabled(option.eliminated || project.score(for: option) == nil)
                Button(option.eliminated ? "Restore" : "Eliminate") {
                    _ = model.edit(project.id) {
                        try $0.setEliminated(!option.eliminated, optionID: option.id)
                    }
                }
                Spacer()
                Button("Delete", role: .destructive) {
                    _ = model.edit(project.id) { try $0.removeOption(option.id) }
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func transfer(_ project: PodcastDecisionProject) -> some View {
        GroupBox("Import and Export") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button("Import and Replace…") {
                        guard let url = audioProjectOpenPanel(extensions: ["json"]) else { return }
                        do {
                            let data = try readAudioToolImport(url)
                            if model.edit(project.id, { try $0.importDocument(data) }) {
                                model.setStatus("Imported decision matrix. Use Undo to restore the previous matrix")
                            }
                        } catch {
                            model.report(error)
                        }
                    }
                    Spacer()
                    Button("Export JSON…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "json") {
                            _ = model.export(project.id, to: url) { try $0.documentData() }
                        }
                    }
                    Button("Export CSV…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "csv") {
                            _ = model.export(project.id, to: url) { $0.csvData() }
                        }
                    }
                    .disabled(project.options.isEmpty)
                }
                Text("Importing replaces the question, criteria, options, and decision in this project.")
                    .font(.caption).foregroundColor(.secondary)
            }
            .padding(4)
        }
    }
}

private struct PodcastDecisionQuestion: View {
    @ObservedObject var model: PodcastDecisionModel
    let project: PodcastDecisionProject
    @State private var question = ""

    var body: some View {
        HStack {
            TextField("What decision are you making?", text: $question)
                .textFieldStyle(.roundedBorder)
                .onSubmit { save() }
            Button("Save Question") { save() }
                .disabled(AudioToolText.clean(question) == project.question)
        }
        .onAppear { question = project.question }
        .onChange(of: project.question) { value in question = value }
    }

    private func save() {
        let text = question
        _ = model.edit(project.id) { try $0.setQuestion(text) }
    }
}

private struct PodcastDecisionOptionEditor: View {
    let projectID: UUID
    @ObservedObject var model: PodcastDecisionModel
    let close: () -> Void
    @State private var option: PodcastDecisionOption
    @State private var start: String
    @State private var end: String
    @State private var error: String?

    init(projectID: UUID, initial: PodcastDecisionOption, model: PodcastDecisionModel,
         close: @escaping () -> Void) {
        self.projectID = projectID
        self.model = model
        self.close = close
        _option = State(initialValue: initial)
        _start = State(initialValue: String(initial.start))
        _end = State(initialValue: String(initial.end))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Decision Option").font(.title2).bold()
            TextField("Title", text: $option.title).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("to")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            Text("Notes")
            TextEditor(text: $option.notes)
                .frame(height: 120).border(Color.secondary.opacity(0.3))
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    private func save() {
        do {
            var value = option
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            if model.edit(projectID, { try $0.saveOption(value) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the option"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct PodcastDecisionCriterionEditor: View {
    let projectID: UUID
    @ObservedObject var model: PodcastDecisionModel
    let close: () -> Void
    @State private var criterion: PodcastDecisionCriterion
    @State private var error: String?

    init(projectID: UUID, initial: PodcastDecisionCriterion, model: PodcastDecisionModel,
         close: @escaping () -> Void) {
        self.projectID = projectID
        self.model = model
        self.close = close
        _criterion = State(initialValue: initial)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Decision Criterion").font(.title2).bold()
            TextField("Name", text: $criterion.name).textFieldStyle(.roundedBorder)
            Picker("Weight", selection: $criterion.weight) {
                ForEach(1...5, id: \.self) { weight in
                    Text(String(weight)).tag(weight)
                }
            }
            .pickerStyle(.segmented)
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    let value = criterion
                    if model.edit(projectID, { try $0.saveCriterion(value) }) {
                        close()
                    } else {
                        error = model.errorText ?? "Could not save the criterion"
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}

private struct PodcastDecisionFinalEditor: View {
    let projectID: UUID
    let option: PodcastDecisionOption
    @ObservedObject var model: PodcastDecisionModel
    let close: () -> Void
    @State private var reason = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose \(option.title)").font(.title2).bold()
            Text("Reason (optional)")
            TextEditor(text: $reason)
                .frame(height: 120).border(Color.secondary.opacity(0.3))
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save Decision") {
                    let text = reason
                    if model.edit(projectID, { try $0.decide(option.id, reason: text) }) {
                        close()
                    } else {
                        error = model.errorText ?? "Could not save the decision"
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear {
            if let project = model.project(projectID), project.finalChoiceID == option.id {
                reason = project.finalReason
            }
        }
    }
}
