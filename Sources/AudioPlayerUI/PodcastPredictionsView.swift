import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

public struct PodcastPredictionsView: View {
    private enum PredictionSection: String, CaseIterable, Identifiable {
        case predictions = "Predictions"
        case scores = "Accuracy"
        var id: String { rawValue }
    }

    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var predictions: PodcastPredictionsModel
    private let onClose: () -> Void
    @State private var section: PredictionSection = .predictions
    @State private var referenceTrack: UUID?
    @State private var referenceTime = "0:00"
    @State private var outcome: PodcastPredictionOutcome = .correct
    @State private var resolution = ""
    @State private var updateText = ""
    @State private var renamingSpeaker: String?
    @State private var replacementSpeaker = ""
    @State private var showsRename = false
    @State private var exportFormat: PodcastPredictionsExportFormat = .markdown
    @State private var confirmsDelete = false
    @State private var confirmsArchive = false
    @State private var confirmsRecovery = false
    @State private var pendingRestore: URL?
    @State private var confirmsRestore = false

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.predictions = model.podcastPredictions
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading) {
                    Text("Podcast Predictions").font(.title2.bold())
                    Text("\(predictions.saved.due(at: predictions.now).count) predictions due for review")
                        .font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Button("Undo") { _ = predictions.undo() }
                    .disabled(predictions.undoStack.isEmpty || predictions.loadFailed || predictions.draft != nil)
                Button("Done", action: onClose)
                    .keyboardShortcut(.cancelAction)
                    .disabled(predictions.draft != nil)
            }
            if let error = predictions.errorText {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                    Spacer()
                    if predictions.loadFailed {
                        Button("Retry") { predictions.reload() }
                        Button("Recover") { confirmsRecovery = true }
                    } else {
                        Button("Dismiss") { predictions.dismissError() }
                    }
                }
            }
            HStack {
                Picker("Section", selection: $section) {
                    ForEach(PredictionSection.allCases) { value in Text(value.rawValue).tag(value) }
                }
                .pickerStyle(.segmented)
                .frame(width: 280)
                Spacer()
                Button("Record Prediction at Current Moment") {
                    if predictions.beginNew(trackID: model.currentTrack?.id, timeText: nil) {
                        section = .predictions
                    }
                }
                .disabled(model.currentTrack == nil)
                Button("Archive Resolved") { confirmsArchive = true }
                    .disabled(!predictions.saved.items.contains { !$0.archived && $0.outcome != .pending })
            }
            .disabled(predictions.draft != nil || predictions.loadFailed)
            Divider()
            if let draft = predictions.draft {
                ScrollView {
                    editor(draft).frame(maxWidth: .infinity, alignment: .leading).padding(8)
                }
            } else if section == .predictions {
                list
            } else {
                scores
            }
            Divider()
            HStack {
                Text("\(predictions.visible.count) of \(predictions.saved.items.count) predictions")
                    .foregroundColor(.secondary)
                if let status = predictions.statusText {
                    Text(status).foregroundColor(.secondary).lineLimit(1)
                }
                Spacer()
                Button("Restore Backup…") { chooseRestore() }
                Picker("Export", selection: $exportFormat) {
                    ForEach(PodcastPredictionsExportFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                .frame(width: 220)
                Button("Export…") { exportData() }
            }
            .disabled(predictions.draft != nil || predictions.loadFailed)
        }
        .padding(16)
        .frame(minWidth: 820, idealWidth: 980, minHeight: 580, idealHeight: 700)
        .onAppear {
            predictions.open(player: model)
            if referenceTrack == nil {
                referenceTrack = model.currentTrack?.id ?? model.portableToolTracks.first?.id
            }
        }
        .onChange(of: predictions.selectedID) { _ in
            outcome = .correct
            resolution = ""
            updateText = ""
        }
        .interactiveDismissDisabled(predictions.draft != nil)
        .confirmationDialog("Delete this prediction?", isPresented: $confirmsDelete) {
            Button("Delete Prediction", role: .destructive) {
                if let id = predictions.selectedID {
                    _ = predictions.change("Deleted prediction") { try $0.remove(id) }
                }
            }
        }
        .confirmationDialog("Archive all resolved predictions?", isPresented: $confirmsArchive) {
            Button("Archive Resolved") { _ = predictions.archiveResolved() }
        } message: {
            Text("Archived predictions remain included in accuracy statistics")
        }
        .confirmationDialog("Recover saved predictions?", isPresented: $confirmsRecovery) {
            Button("Preserve Unreadable Data and Recover", role: .destructive) { _ = predictions.recover() }
        } message: {
            Text("Unreadable data will be copied to a backup before starting an empty list")
        }
        .confirmationDialog("Replace predictions with this backup?", isPresented: $confirmsRestore) {
            Button("Replace Predictions", role: .destructive) {
                if let url = pendingRestore { _ = predictions.restoreBackup(from: url) }
                pendingRestore = nil
            }
            Button("Cancel", role: .cancel) { pendingRestore = nil }
        }
        .sheet(isPresented: $showsRename) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Rename Speaker").font(.headline)
                Text("Update every prediction by " + (renamingSpeaker ?? "") + ". Using an existing speaker name combines their statistics.")
                TextField("Speaker name", text: $replacementSpeaker).textFieldStyle(.roundedBorder)
                if let error = predictions.errorText { Text(error).foregroundColor(.red) }
                HStack {
                    Spacer()
                    Button("Cancel") { showsRename = false }
                    Button("Rename") {
                        if let speaker = renamingSpeaker, predictions.renameSpeaker(speaker, to: replacementSpeaker) {
                            showsRename = false
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(width: 420)
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Search predictions, speakers, topics or updates", text: $predictions.filter.query)
                    .textFieldStyle(.roundedBorder)
                Picker("Show", selection: $predictions.filter.scope) {
                    ForEach(PodcastPredictionScope.allCases) { scope in Text(scope.title).tag(scope) }
                }
                .frame(width: 200)
                Picker("Sort", selection: $predictions.filter.sort) {
                    ForEach(PodcastPredictionSort.allCases) { sort in Text(sort.title).tag(sort) }
                }
                .frame(width: 220)
            }
            HStack {
                Picker("Speaker", selection: $predictions.filter.speaker) {
                    Text("All Speakers").tag(String?.none)
                    ForEach(predictions.saved.speakers, id: \.self) { speaker in
                        Text(speaker).tag(Optional(speaker))
                    }
                }
                Picker("Topic", selection: $predictions.filter.topic) {
                    Text("All Topics").tag(String?.none)
                    ForEach(predictions.saved.topics, id: \.self) { topic in
                        Text(topic).tag(Optional(topic))
                    }
                }
                Toggle("Current Episode", isOn: Binding(
                    get: { predictions.filter.currentEpisode != nil },
                    set: { predictions.filter.currentEpisode = $0 ? model.currentTrack?.id : nil }
                ))
                .toggleStyle(.checkbox)
                .disabled(model.currentTrack == nil && predictions.filter.currentEpisode == nil)
                Button("Clear Filters") { predictions.filter = PodcastPredictionFilter() }
            }
            HStack {
                referencePicker
                TextField("Time", text: $referenceTime).textFieldStyle(.roundedBorder).frame(width: 90)
                Button("New Prediction") {
                    _ = predictions.beginNew(trackID: referenceTrack, timeText: referenceTime)
                }
                .disabled(referenceTrack == nil || predictions.loadFailed)
            }
            HSplitView {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        if predictions.visible.isEmpty {
                            Text(predictions.saved.items.isEmpty ? "Record predictions you hear in podcasts and revisit them later" : "No predictions match these filters")
                                .foregroundColor(.secondary).padding(8)
                        }
                        ForEach(predictions.visible) { item in
                            Button {
                                predictions.select(item.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title).font(.headline).lineLimit(3)
                                    Text(item.speaker + ", \(item.confidence)%").font(.subheadline)
                                    Text(item.isDue(at: predictions.now) ? "Due for review" : item.outcome.title + ", " + item.deadline.formatted(date: .abbreviated, time: .omitted))
                                        .font(.caption)
                                        .foregroundColor(item.isDue(at: predictions.now) ? .orange : .secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                                .background(predictions.selectedID == item.id ? Color.accentColor.opacity(0.15) : Color.clear)
                                .cornerRadius(6)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(minWidth: 230, idealWidth: 280)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let item = predictions.selected {
                            detail(item)
                        } else {
                            Text("Choose an episode and record a prediction").foregroundColor(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                }
                .frame(minWidth: 420)
            }
        }
    }

    private func field<Value>(_ path: WritableKeyPath<PodcastPrediction, Value>, _ fallback: Value) -> Binding<Value> {
        Binding(get: { predictions.draft?[keyPath: path] ?? fallback }, set: { predictions.draft?[keyPath: path] = $0 })
    }

    private func editor(_ draft: PodcastPrediction) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Prediction").font(.headline)
            TextEditor(text: field(\.title, "")).frame(minHeight: 70).border(Color.secondary.opacity(0.3))
            HStack {
                TextField("Speaker", text: field(\.speaker, ""))
                Menu("Existing Speakers") {
                    ForEach(predictions.saved.speakers, id: \.self) { speaker in
                        Button(speaker) { predictions.draft?.speaker = speaker }
                    }
                }
                .disabled(predictions.saved.speakers.isEmpty)
                TextField("Topic", text: field(\.topic, ""))
            }
            HStack {
                Text("Speaker confidence: \(draft.confidence)%").frame(width: 190, alignment: .leading)
                Slider(value: Binding(
                    get: { Double(predictions.draft?.confidence ?? 70) },
                    set: { predictions.draft?.confidence = Int($0.rounded()) }
                ), in: 0...100, step: 1)
            }
            Toggle("Record my own confidence", isOn: Binding(
                get: { predictions.draft?.listenerConfidence != nil },
                set: { predictions.draft?.listenerConfidence = $0 ? (predictions.draft?.listenerConfidence ?? 50) : nil }
            ))
            if let listener = draft.listenerConfidence {
                HStack {
                    Text("My confidence: \(listener)%").frame(width: 190, alignment: .leading)
                    Slider(value: Binding(
                        get: { Double(predictions.draft?.listenerConfidence ?? 50) },
                        set: { predictions.draft?.listenerConfidence = Int($0.rounded()) }
                    ), in: 0...100, step: 1)
                }
            }
            DatePicker("Review deadline", selection: field(\.deadline, predictions.now), displayedComponents: [.date, .hourAndMinute])
            Text("Notes").font(.headline)
            TextEditor(text: field(\.notes, "")).frame(minHeight: 80).border(Color.secondary.opacity(0.3))
            references(draft.sources, editing: true)
            HStack {
                referencePicker
                TextField("Time", text: $referenceTime).frame(width: 90)
                Button("Add Reference") {
                    _ = predictions.addReference(trackID: referenceTrack, timeText: referenceTime)
                }
                Button("Add Current Moment") {
                    _ = predictions.addReference(trackID: model.currentTrack?.id, timeText: nil)
                }
                .disabled(model.currentTrack == nil)
            }
            HStack {
                Spacer()
                Button("Cancel") { predictions.cancelDraft() }
                Button("Save") { _ = predictions.saveDraft() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(predictions.loadFailed)
            }
        }
        .textFieldStyle(.roundedBorder)
    }

    private func detail(_ item: PodcastPrediction) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(item.title).font(.title2.bold()).textSelection(.enabled)
            Text(item.speaker + (item.topic.isEmpty ? "" : ", " + item.topic)).foregroundColor(.secondary)
            HStack(spacing: 16) {
                Text("Speaker confidence: \(item.confidence)%")
                if let listener = item.listenerConfidence {
                    Text("My confidence: \(listener)%")
                }
            }
            Text("Deadline: " + item.deadline.formatted(date: .abbreviated, time: .shortened))
            if item.isDue(at: predictions.now) {
                Label("Due for review", systemImage: "clock.badge.exclamationmark").foregroundColor(.orange)
            }
            if let snoozed = item.snoozedUntil, snoozed > predictions.now {
                HStack {
                    Text("Review snoozed until " + snoozed.formatted(date: .abbreviated, time: .shortened))
                    Button("Clear Snooze") {
                        let date = predictions.now
                        _ = predictions.change("Cleared snooze") { try $0.clearSnooze(item.id, now: date) }
                    }
                }
            }
            if !item.notes.isEmpty { Text(item.notes).textSelection(.enabled) }
            HStack {
                Button("Edit") { predictions.beginEditing(item.id) }
                if item.outcome != .pending {
                    Button(item.archived ? "Unarchive" : "Archive") {
                        let date = predictions.now
                        _ = predictions.change(item.archived ? "Unarchived prediction" : "Archived prediction") {
                            try $0.setArchived(!item.archived, for: item.id, now: date)
                        }
                    }
                }
                Button("Delete", role: .destructive) { confirmsDelete = true }
            }
            Divider()
            Text("Outcome").font(.headline)
            if item.outcome == .pending {
                HStack {
                    Picker("Outcome", selection: $outcome) {
                        ForEach(PodcastPredictionOutcome.allCases.filter { $0 != .pending }) { value in
                            Text(value.title).tag(value)
                        }
                    }
                    Menu("Snooze Review") {
                        Button("1 Day") { _ = predictions.snooze(item.id, days: 1) }
                        Button("7 Days") { _ = predictions.snooze(item.id, days: 7) }
                        Button("30 Days") { _ = predictions.snooze(item.id, days: 30) }
                    }
                }
                TextEditor(text: $resolution).frame(minHeight: 70).border(Color.secondary.opacity(0.3))
                    .accessibilityLabel("What happened")
                Button("Save Outcome") {
                    if predictions.resolve(item.id, outcome: outcome, resolution: resolution) {
                        resolution = ""
                    }
                }
                .disabled(PodcastGlossaryText.clean(resolution).isEmpty)
            } else {
                Text(item.outcome.title).font(.headline)
                Text(item.resolution).textSelection(.enabled)
                if let date = item.resolvedAt {
                    Text("Resolved " + date.formatted(date: .abbreviated, time: .omitted)).foregroundColor(.secondary)
                }
                if let score = item.speakerBrierScore {
                    Text("Speaker Brier score: " + String(format: "%.3f", score))
                }
                if let score = item.listenerBrierScore {
                    Text("My Brier score: " + String(format: "%.3f", score))
                }
                Button("Reopen Prediction") {
                    let date = predictions.now
                    _ = predictions.change("Reopened prediction") { try $0.reopen(item.id, now: date) }
                }
            }
            Divider()
            Text("Updates").font(.headline)
            HStack {
                TextField("Add a development or observation", text: $updateText).textFieldStyle(.roundedBorder)
                Button("Add Update") {
                    let date = predictions.now
                    let text = updateText
                    if predictions.change("Added update", { state in
                        try state.addUpdate(text, to: item.id, now: date)
                    }) {
                        updateText = ""
                    }
                }
                .disabled(PodcastGlossaryText.clean(updateText).isEmpty)
            }
            ForEach(item.updates.reversed()) { update in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(update.date.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundColor(.secondary)
                        Text(update.text).textSelection(.enabled)
                    }
                    Spacer()
                    Button("Remove") {
                        _ = predictions.change("Removed update") { try $0.removeUpdate(update.id, from: item.id) }
                    }
                }
            }
            Divider()
            references(item.sources, editing: false)
        }
        .disabled(predictions.loadFailed)
    }

    private var scores: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Accuracy counts correct and incorrect predictions, including archived ones. Inconclusive predictions are excluded. A lower Brier score means better confidence estimates.")
                    .foregroundColor(.secondary)
                scoreRow(PodcastPredictionScore(id: "overall", name: "All Predictions", predictions: predictions.saved.items), speaker: false)
                Divider()
                Text("By Speaker").font(.headline)
                ForEach(predictions.saved.speakerScores) { score in
                    scoreRow(score, speaker: true)
                }
                Divider()
                Text("By Topic").font(.headline)
                ForEach(predictions.saved.topicScores) { score in
                    scoreRow(score, speaker: false)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
        }
    }

    private func scoreRow(_ score: PodcastPredictionScore, speaker: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(score.name).font(.headline)
                Spacer()
                Text(score.accuracy.map { String(format: "%.0f%% accurate", $0 * 100) } ?? "No scored predictions")
                if speaker {
                    Button("Show") {
                        var filter = PodcastPredictionFilter()
                        filter.speaker = score.name
                        predictions.filter = filter
                        section = .predictions
                    }
                    Button("Rename") {
                        renamingSpeaker = score.name
                        replacementSpeaker = score.name
                        predictions.dismissError()
                        showsRename = true
                    }
                    .disabled(predictions.loadFailed)
                }
            }
            Text("\(score.correct) correct, \(score.incorrect) incorrect, \(score.pending) pending, \(score.inconclusive) inconclusive")
                .font(.caption).foregroundColor(.secondary)
            if let brier = score.brierScore {
                Text("Brier score: " + String(format: "%.3f", brier)).font(.caption)
            }
            if let paired = score.pairedSpeakerBrierScore, let listener = score.listenerBrierScore {
                Text("On predictions with my confidence: speaker " + String(format: "%.3f", paired) + ", me " + String(format: "%.3f", listener))
                    .font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(8)
    }

    private var referencePicker: some View {
        Picker("Episode", selection: $referenceTrack) {
            Text("Choose an episode").tag(UUID?.none)
            ForEach(predictions.tracks) { track in Text(track.title).tag(Optional(track.id)) }
        }
    }

    private func references(_ sources: [PodcastGlossarySource], editing: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Heard In").font(.headline)
            ForEach(sources) { source in
                HStack {
                    VStack(alignment: .leading) {
                        Text(source.episodeTitle)
                        Text(source.show + ", " + PodcastGlossaryText.timestamp(source.timestamp))
                            .font(.caption).foregroundColor(.secondary)
                        if !predictions.isAvailable(source.trackID) {
                            Text("Episode unavailable").font(.caption).foregroundColor(.orange)
                        }
                    }
                    Spacer()
                    Button {
                        _ = predictions.play(source)
                    } label: {
                        Image(systemName: "play.circle")
                    }
                    .help("Play this moment")
                    .disabled(!predictions.isAvailable(source.trackID))
                    if editing {
                        Button {
                            _ = predictions.removeReference(source.id)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .help("Remove reference")
                        .disabled(sources.count <= 1)
                    }
                }
            }
        }
    }

    private func exportData() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Podcast Predictions." + exportFormat.fileExtension
        if let type = UTType(filenameExtension: exportFormat.fileExtension) {
            panel.allowedContentTypes = [type]
        }
        if panel.runModal() == .OK, let url = panel.url {
            _ = predictions.export(to: url, format: exportFormat)
        }
    }

    private func chooseRestore() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            pendingRestore = url
            confirmsRestore = true
        }
    }
}
