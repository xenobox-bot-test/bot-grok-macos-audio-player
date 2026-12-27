import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

private enum PodcastDebateTab: String, CaseIterable, Identifiable {
    case arguments = "Arguments"
    case transcript = "Transcript"
    case conclusion = "Questions and Conclusion"

    var id: String { rawValue }
}

public struct PodcastDebateView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var debates: PodcastDebateModel
    private let onClose: () -> Void

    @State private var newTitle = ""
    @State private var search = ""
    @State private var tab: PodcastDebateTab = .arguments
    @State private var captureTrack: UUID?
    @State private var confirmsDelete = false
    @State private var confirmsRecovery = false
    @State private var showsDetails = false

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.debates = model.podcastDebates
        self.onClose = onClose
    }

    private var filteredDebates: [PodcastDebate] {
        debates.saved.debates.filter { $0.matches(search) }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let error = debates.errorText {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                    Spacer()
                    if debates.loadFailed {
                        Button("Retry") { debates.reload() }
                        Button("Recover") { confirmsRecovery = true }
                    } else {
                        Button("Dismiss") { debates.dismissError() }
                    }
                }
            }
            Divider()
            HStack(alignment: .top, spacing: 0) {
                sidebar.frame(width: 240)
                Divider()
                ScrollView {
                    detail
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
            }
            if let status = debates.statusText {
                Text(status).font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(18)
        .frame(minWidth: 900, idealWidth: 1040, minHeight: 620, idealHeight: 720)
        .onAppear {
            debates.open(player: model)
            if captureTrack == nil {
                captureTrack = model.currentTrack?.id ?? debates.tracks.first?.id
            }
        }
        .interactiveDismissDisabled(debates.draft != nil)
        .confirmationDialog("Delete this debate and its conclusions?", isPresented: $confirmsDelete) {
            Button("Delete Debate", role: .destructive) { _ = debates.deleteSelected() }
        }
        .confirmationDialog("Recover saved debates?", isPresented: $confirmsRecovery) {
            Button("Recover", role: .destructive) { _ = debates.recover() }
        } message: {
            Text("Unreadable debate data will be kept in a backup file.")
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Label("Podcast Debate Board", systemImage: "scale.3d").font(.title2.bold())
                Text("Compare arguments across episodes and save your conclusion")
                    .font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            if model.currentTrack != nil {
                Button {
                    debates.togglePlayback()
                } label: {
                    Label(model.isPlaying ? "Pause Audio" : "Play Audio", systemImage: model.isPlaying ? "pause.fill" : "play.fill")
                }
            }
            Button("Undo") { _ = debates.undo() }
                .disabled(debates.undoStack.isEmpty || !debates.canEdit)
            Button("Done", action: onClose)
                .keyboardShortcut(.cancelAction)
                .disabled(debates.draft != nil)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("New Debate").font(.headline)
            TextField("Question to examine", text: $newTitle)
                .onSubmit { createDebate() }
                .accessibilityIdentifier("newPodcastDebateTitle")
            Button {
                createDebate()
            } label: {
                Label("Create Debate", systemImage: "plus")
            }
            .disabled(PodcastGlossaryText.clean(newTitle).isEmpty)
            Divider()
            TextField("Search debates", text: $search)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(filteredDebates) { debate in
                        Button {
                            debates.select(debate.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(debate.title).fontWeight(.medium).lineLimit(2)
                                Text(sidebarSummary(debate))
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(7)
                            .background(debates.selectedID == debate.id ? Color.accentColor.opacity(0.16) : Color.clear)
                            .cornerRadius(6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.trailing, 14)
        .disabled(!debates.canEdit)
    }

    private func sidebarSummary(_ debate: PodcastDebate) -> String {
        if debate.conclusionNeedsReview { return "Conclusion needs review" }
        if let conclusion = debate.conclusion {
            return "\(debate.arguments.count) arguments, \(conclusion.verdict.title)"
        }
        return "\(debate.arguments.count) arguments"
    }

    private func createDebate() {
        if debates.create(title: newTitle) {
            newTitle = ""
            search = ""
            tab = .arguments
            showsDetails = false
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let draft = debates.draft, let debate = debates.selected {
            PodcastDebateArgumentEditor(debates: debates, debate: debate, initial: draft)
                .id(draft.id)
        } else if let debate = debates.selected {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(debate.title).font(.title3.bold())
                        if !debate.context.isEmpty {
                            Text(debate.context).foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                    Menu("Actions") {
                        Button("Edit Details") { showsDetails.toggle() }
                        Button("Export Markdown") { export(fileExtension: "md") }
                        Button("Export Arguments as CSV") { export(fileExtension: "csv") }
                        Divider()
                        Button("Delete Debate", role: .destructive) { confirmsDelete = true }
                    }
                    .fixedSize()
                }
                if showsDetails {
                    PodcastDebateDetailsEditor(debates: debates, debate: debate) {
                        showsDetails = false
                    }
                    .id(debate.id)
                }
                balance(debate)
                Picker("View", selection: $tab) {
                    ForEach(PodcastDebateTab.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                switch tab {
                case .arguments:
                    captureControls
                    PodcastDebateArgumentsView(debates: debates, debate: debate)
                        .id(debate.id)
                case .transcript:
                    PodcastDebateTranscriptView(debates: debates, trackID: $captureTrack)
                case .conclusion:
                    PodcastDebateConclusionView(debates: debates, debate: debate)
                        .id(debate.id)
                }
            }
            .disabled(debates.loadFailed)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("Start a debate").font(.title3.bold())
                Text("Write a question such as \"Should cities make public transport free?\" Then collect arguments from any episodes in your library.")
                    .foregroundColor(.secondary)
            }
        }
    }

    private func balance(_ debate: PodcastDebate) -> some View {
        let value = debate.balance
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("For: \(value.pro) points").foregroundColor(.green)
                Spacer()
                Text(value.summary).font(.caption)
                Spacer()
                Text("Against: \(value.con) points").foregroundColor(.red)
            }
            if let share = value.proShare {
                ProgressView(value: share)
                    .tint(.green)
                    .accessibilityLabel("Share of weighted arguments in favor")
            }
            Text("\(value.episodeCount) episodes, \(value.neutralCount) context notes, \(value.excludedCount) excluded, \(debate.unresolvedQuestions.count) unresolved questions")
                .font(.caption).foregroundColor(.secondary)
            if debate.conclusionNeedsReview {
                Button {
                    tab = .conclusion
                } label: {
                    Label("Arguments or questions changed since your conclusion. Review it now.", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.link)
            }
        }
        .padding(12)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(8)
    }

    private var captureControls: some View {
        HStack {
            Picker("Episode", selection: $captureTrack) {
                Text("Choose an episode").tag(UUID?.none)
                ForEach(debates.tracks) { track in
                    Text(track.title).tag(Optional(track.id))
                }
            }
            if let current = model.currentTrack, current.id != captureTrack {
                Button("Use Current Episode") { captureTrack = current.id }
            }
            Button("Add For") { _ = debates.beginArgument(side: .pro, trackID: captureTrack) }
                .disabled(captureTrack == nil)
            Button("Add Against") { _ = debates.beginArgument(side: .con, trackID: captureTrack) }
                .disabled(captureTrack == nil)
            Button("Add Context") { _ = debates.beginArgument(side: .neutral, trackID: captureTrack) }
                .disabled(captureTrack == nil)
        }
    }

    private func export(fileExtension ext: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: ext) ?? .plainText]
        panel.nameFieldStringValue = "Podcast Debate.\(ext)"
        if panel.runModal() == .OK, let url = panel.url {
            _ = debates.exportSelected(to: url)
        }
    }
}

private struct PodcastDebateDetailsEditor: View {
    @ObservedObject var debates: PodcastDebateModel
    let onDone: () -> Void
    @State private var title: String
    @State private var context: String

    init(debates: PodcastDebateModel, debate: PodcastDebate, onDone: @escaping () -> Void) {
        self.debates = debates
        self.onDone = onDone
        _title = State(initialValue: debate.title)
        _context = State(initialValue: debate.context)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Debate question", text: $title)
            TextField("Description", text: $context, axis: .vertical)
                .lineLimit(2...5)
            HStack {
                Spacer()
                Button("Cancel", action: onDone)
                Button("Save Details") {
                    if debates.editDetails(title: title, context: context) { onDone() }
                }
            }
        }
    }
}

private struct PodcastDebateArgumentsView: View {
    @ObservedObject var debates: PodcastDebateModel
    let debate: PodcastDebate
    @State private var search = ""
    @State private var minimumStrength = 1
    @State private var sort: PodcastDebateSort = .strongest

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("Search arguments, speakers or episodes", text: $search)
                Picker("Minimum strength", selection: $minimumStrength) {
                    ForEach(1...5, id: \.self) { value in
                        Text(value == 1 ? "Any strength" : "Strength \(value)+").tag(value)
                    }
                }
                .labelsHidden()
                .frame(width: 140)
                Picker("Sort", selection: $sort) {
                    ForEach(PodcastDebateSort.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .labelsHidden()
                .frame(width: 160)
            }
            HStack(alignment: .top, spacing: 12) {
                column(.pro)
                column(.con)
            }
            if !arguments(.neutral).isEmpty {
                column(.neutral)
            }
        }
    }

    private func arguments(_ side: PodcastDebateSide) -> [PodcastDebateArgument] {
        debate.filteredArguments(side: side, search: search, minimumStrength: minimumStrength, sort: sort)
    }

    private func column(_ side: PodcastDebateSide) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(side.title).font(.headline)
            if arguments(side).isEmpty {
                Text(debate.arguments.contains(where: { $0.side == side }) ? "No matching arguments" : "No arguments yet")
                    .font(.caption).foregroundColor(.secondary)
            }
            ForEach(arguments(side)) { argument in
                card(argument)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func card(_ argument: PodcastDebateArgument) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(argument.claim).fontWeight(.medium)
                .fixedSize(horizontal: false, vertical: true)
            if !argument.speaker.isEmpty {
                Label(argument.speaker, systemImage: "person").font(.caption)
            }
            if !argument.evidence.isEmpty {
                Text(argument.evidence).font(.callout).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                _ = debates.play(argument.source)
            } label: {
                Label("\(argument.source.episodeTitle) at \(PodcastGlossaryText.timestamp(argument.source.timestamp))", systemImage: "play.circle")
                    .lineLimit(2)
            }
            .buttonStyle(.link)
            .disabled(!debates.isAvailable(argument.source))
            if !debates.isAvailable(argument.source) {
                Text("This episode moment is no longer available")
                    .font(.caption).foregroundColor(.secondary)
            }
            if let targetID = argument.rebuts, let target = debate.arguments.first(where: { $0.id == targetID }) {
                Text("Rebuts: \(target.claim)").font(.caption).foregroundColor(.orange)
            }
            let rebuttals = debate.rebuttals(to: argument.id)
            if !rebuttals.isEmpty {
                Text("Rebutted by \(rebuttals.count) \(rebuttals.count == 1 ? "argument" : "arguments")")
                    .font(.caption).foregroundColor(.orange)
            }
            HStack(spacing: 3) {
                ForEach(1...5, id: \.self) { value in
                    Button {
                        _ = debates.rate(argument.id, strength: value)
                    } label: {
                        Image(systemName: value <= argument.strength ? "star.fill" : "star")
                            .foregroundColor(value <= argument.strength ? .orange : .secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Rate strength \(value)")
                }
                Spacer()
                Toggle("Count", isOn: Binding(
                    get: { argument.included },
                    set: { included in
                        if included != argument.included { _ = debates.toggleIncluded(argument.id) }
                    }
                ))
                .toggleStyle(.checkbox)
            }
            HStack {
                Button("Edit") { _ = debates.editArgument(argument.id) }
                if argument.side != .neutral {
                    Button("Rebut") { _ = debates.beginRebuttal(to: argument.id) }
                }
                Spacer()
                Button {
                    _ = debates.deleteArgument(argument.id)
                } label: {
                    Image(systemName: "trash")
                }
                .accessibilityLabel("Delete argument")
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(argument.included ? 0.10 : 0.04))
        .cornerRadius(8)
        .opacity(argument.included ? 1 : 0.7)
    }
}

private struct PodcastDebateArgumentEditor: View {
    @ObservedObject var debates: PodcastDebateModel
    let debate: PodcastDebate
    @State private var trackID: UUID?
    @State private var timeText: String
    private let initialSource: PodcastGlossarySource

    init(debates: PodcastDebateModel, debate: PodcastDebate, initial: PodcastDebateArgument) {
        self.debates = debates
        self.debate = debate
        self.initialSource = initial.source
        _trackID = State(initialValue: initial.source.trackID)
        _timeText = State(initialValue: PodcastDebateArgumentEditor.format(initial.source.timestamp))
    }

    static func format(_ seconds: TimeInterval) -> String {
        let base = PodcastGlossaryText.timestamp(seconds)
        guard seconds.isFinite, seconds >= 0, seconds <= 1_000_000 else { return base }
        let fraction = seconds - floor(seconds)
        guard fraction > 0.000_001 else { return base }
        var suffix = String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), fraction)
        while suffix.hasSuffix("0") { suffix.removeLast() }
        if suffix == "0." { return base }
        let decimals = String(suffix.dropFirst(2))
        if decimals.isEmpty || suffix.hasPrefix("1") { return base }
        return base + "." + decimals
    }

    private func field<T>(_ keyPath: WritableKeyPath<PodcastDebateArgument, T>, fallback: T) -> Binding<T> {
        Binding(
            get: { debates.draft?[keyPath: keyPath] ?? fallback },
            set: { value in debates.draft?[keyPath: keyPath] = value }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Debate Argument").font(.title3.bold())
            Picker("Side", selection: Binding(
                get: { debates.draft?.side ?? .pro },
                set: { side in
                    guard var value = debates.draft else { return }
                    value.side = side
                    if let target = value.rebuts,
                       !debate.rebuttalCandidates(for: value).contains(where: { $0.id == target }) {
                        value.rebuts = nil
                    }
                    debates.draft = value
                }
            )) {
                ForEach(PodcastDebateSide.allCases) { side in
                    Text(side.title).tag(side)
                }
            }
            .pickerStyle(.segmented)

            Text("Argument").font(.headline)
            TextEditor(text: field(\.claim, fallback: ""))
                .frame(minHeight: 70)
                .accessibilityLabel("Argument")
            TextField("Speaker (optional)", text: field(\.speaker, fallback: ""))
            Text("Evidence or quotation").font(.headline)
            TextEditor(text: field(\.evidence, fallback: ""))
                .frame(minHeight: 90)
                .accessibilityLabel("Evidence or quotation")
            Stepper("Strength: \(field(\.strength, fallback: 3).wrappedValue)/5", value: field(\.strength, fallback: 3), in: 1...5)

            HStack {
                Picker("Episode", selection: $trackID) {
                    if !debates.tracks.contains(where: { $0.id == initialSource.trackID }) {
                        Text("\(initialSource.episodeTitle) (unavailable)").tag(Optional(initialSource.trackID))
                    }
                    ForEach(debates.tracks) { track in
                        Text(track.title).tag(Optional(track.id))
                    }
                }
                TextField("Time", text: $timeText)
                    .frame(width: 100)
                Button("Use Current Moment") {
                    if debates.useCurrentMoment(), let source = debates.draft?.source {
                        trackID = source.trackID
                        timeText = Self.format(source.timestamp)
                    }
                }
                .disabled(debates.currentTrack == nil)
            }

            if let draft = debates.draft {
                Picker("Rebuts", selection: field(\.rebuts, fallback: nil as UUID?)) {
                    Text("No linked argument").tag(UUID?.none)
                    ForEach(debate.rebuttalCandidates(for: draft)) { candidate in
                        Text(candidate.claim).tag(Optional(candidate.id))
                    }
                }
            }

            HStack {
                Spacer()
                Button("Cancel") { debates.cancelDraft() }
                Button("Save Argument") { save() }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func save() {
        guard let current = debates.draft else { return }
        let unchangedTime = timeText == Self.format(current.source.timestamp)
        let sourceTime = unchangedTime ? current.source.timestamp : nil
        guard debates.setDraftSource(trackID: trackID, timeText: timeText) else { return }
        if let sourceTime {
            debates.draft?.source.timestamp = sourceTime
        }
        _ = debates.saveDraft()
    }
}

private struct PodcastDebateTranscriptView: View {
    @ObservedObject var debates: PodcastDebateModel
    @Binding var trackID: UUID?
    @State private var search = ""
    @State private var cues: [TranscriptCue] = []

    private var filtered: [TranscriptCue] {
        let query = PodcastGlossaryText.key(search)
        guard !query.isEmpty else { return cues }
        return cues.filter { PodcastGlossaryText.key($0.text).contains(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Episode", selection: $trackID) {
                Text("Choose an episode").tag(UUID?.none)
                ForEach(debates.tracks) { track in
                    Text(track.title).tag(Optional(track.id))
                }
            }
            TextField("Search this transcript", text: $search)
            if cues.isEmpty {
                Text("No transcript is available for this episode. You can still add arguments manually.")
                    .foregroundColor(.secondary)
            } else if filtered.isEmpty {
                Text("No transcript lines match your search").foregroundColor(.secondary)
            }
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(Array(filtered.prefix(200))) { cue in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .top) {
                            Text(PodcastGlossaryText.timestamp(cue.startTime))
                                .font(.caption.monospacedDigit()).foregroundColor(.secondary)
                            Text(cue.text).fixedSize(horizontal: false, vertical: true)
                        }
                        HStack {
                            ForEach(PodcastDebateSide.allCases) { side in
                                Button("Add as \(side.title)") {
                                    if let trackID {
                                        _ = debates.beginFromTranscript(trackID: trackID, cue: cue, side: side)
                                    }
                                }
                            }
                        }
                        .controlSize(.small)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.secondary.opacity(0.08))
                    .cornerRadius(6)
                }
            }
            if filtered.count > 200 {
                Text("Showing the first 200 lines. Search to narrow the transcript.")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
        .onAppear { cues = debates.transcriptCues(for: trackID) }
        .onChange(of: trackID) { value in
            cues = debates.transcriptCues(for: value)
        }
    }
}

private struct PodcastDebateConclusionView: View {
    @ObservedObject var debates: PodcastDebateModel
    let debate: PodcastDebate
    @State private var newQuestion = ""
    @State private var verdict: PodcastDebateVerdict
    @State private var reasoning: String
    @State private var confidence: Int

    init(debates: PodcastDebateModel, debate: PodcastDebate) {
        self.debates = debates
        self.debate = debate
        _verdict = State(initialValue: debate.conclusion?.verdict ?? .undecided)
        _reasoning = State(initialValue: debate.conclusion?.reasoning ?? "")
        _confidence = State(initialValue: debate.conclusion?.confidence ?? 3)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Questions to Resolve").font(.headline)
            HStack {
                TextField("What still needs an answer?", text: $newQuestion)
                    .onSubmit { addQuestion() }
                Button("Add Question") { addQuestion() }
                    .disabled(PodcastGlossaryText.clean(newQuestion).isEmpty)
            }
            ForEach(debate.questions) { question in
                PodcastDebateQuestionRow(debates: debates, question: question)
                    .id("\(question.id.uuidString)|\(question.answer)")
            }
            Divider()
            Text("Your Conclusion").font(.headline)
            Picker("Position", selection: $verdict) {
                ForEach(PodcastDebateVerdict.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            TextEditor(text: $reasoning)
                .frame(minHeight: 110)
                .accessibilityLabel("Conclusion reasoning")
            HStack {
                Stepper("Confidence: \(confidence)/5", value: $confidence, in: 1...5)
                Spacer()
                Button("Save Conclusion") {
                    _ = debates.saveConclusion(verdict: verdict, reasoning: reasoning, confidence: confidence)
                }
                .disabled(PodcastGlossaryText.clean(reasoning).isEmpty)
            }
            if !debate.unresolvedQuestions.isEmpty {
                Text("\(debate.unresolvedQuestions.count) unresolved questions will be recorded with this conclusion.")
                    .font(.caption).foregroundColor(.secondary)
            }
            if !debate.conclusions.isEmpty {
                Divider()
                Text("Conclusion History").font(.headline)
                ForEach(Array(debate.conclusions.reversed())) { conclusion in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(conclusion.verdict.title).fontWeight(.semibold)
                            Text("Confidence \(conclusion.confidence)/5").foregroundColor(.secondary)
                            Spacer()
                            Text(conclusion.savedAt, style: .date).foregroundColor(.secondary)
                        }
                        Text(conclusion.reasoning).fixedSize(horizontal: false, vertical: true)
                        let balance = PodcastDebateBalance(arguments: conclusion.arguments)
                        Text("At the time: \(balance.pro) points for, \(balance.con) against")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.secondary.opacity(0.08))
                    .cornerRadius(6)
                }
            }
        }
        .onChange(of: debate.conclusion) { conclusion in
            verdict = conclusion?.verdict ?? .undecided
            reasoning = conclusion?.reasoning ?? ""
            confidence = conclusion?.confidence ?? 3
        }
    }

    private func addQuestion() {
        if debates.addQuestion(newQuestion) {
            newQuestion = ""
        }
    }
}

private struct PodcastDebateQuestionRow: View {
    @ObservedObject var debates: PodcastDebateModel
    let question: PodcastDebateQuestion
    @State private var answer: String

    init(debates: PodcastDebateModel, question: PodcastDebateQuestion) {
        self.debates = debates
        self.question = question
        _answer = State(initialValue: question.answer)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(question.text, systemImage: question.isResolved ? "checkmark.circle.fill" : "questionmark.circle")
            HStack {
                TextField("Answer", text: $answer)
                Button("Save Answer") {
                    _ = debates.answerQuestion(question.id, answer: answer)
                }
                .disabled(PodcastGlossaryText.clean(answer) == question.answer)
                Button {
                    _ = debates.deleteQuestion(question.id)
                } label: {
                    Image(systemName: "trash")
                }
                .accessibilityLabel("Delete question")
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }
}
