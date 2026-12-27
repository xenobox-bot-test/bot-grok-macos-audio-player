import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

struct LoopPracticeLauncherButton: View {
    @ObservedObject var player: PlayerViewModel
    @State private var presented = false

    var body: some View {
        Button {
            player.chapterPlaylists.loopPractice.connect(player: player)
            presented = true
        } label: {
            Label("Loop Practice", systemImage: "repeat.circle")
        }
        .help("Practice saved segments with repetitions, pauses, and increasing speed")
        .accessibilityIdentifier("openLoopPractice")
        .sheet(isPresented: $presented) {
            LoopPracticeView(player: player, model: player.chapterPlaylists.loopPractice, close: { presented = false })
        }
    }
}

private enum LoopPracticeFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case remaining = "To Practice"
    case completed = "Completed"
    var id: String { rawValue }
}

struct LoopPracticeView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: LoopPracticeModel
    let close: () -> Void

    @State private var trackID: UUID?
    @State private var draft: LoopPracticeSegment?
    @State private var query = ""
    @State private var filter: LoopPracticeFilter = .all
    @State private var allEpisodes = false
    @State private var segmentLength = 15.0
    @State private var confirmingRecovery = false

    private var visible: [LoopPracticeSegment] {
        model.state.segments.filter { segment in
            if !allEpisodes && segment.trackID != trackID { return false }
            if filter == .remaining && segment.completed { return false }
            if filter == .completed && !segment.completed { return false }
            let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty || [segment.title, segment.note, segment.episodeTitle].contains {
                $0.localizedCaseInsensitiveContains(text)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Loop Practice").font(.title2.weight(.semibold))
                Spacer()
                fileMenu
                Button("Done", action: close).keyboardShortcut(.cancelAction)
            }
            messages
            HStack {
                Picker("Episode", selection: $trackID) {
                    Text("Choose an Episode").tag(UUID?.none)
                    ForEach(model.tracks) { track in
                        Text(player.displayTitle(for: track)).tag(Optional(track.id))
                    }
                }
                .frame(maxWidth: 420)
                Spacer()
                Button("New Segment") {
                    if let trackID { draft = model.makeDraft(trackID: trackID) }
                }
                .disabled(trackID == nil || model.loadFailed)
                Menu("From Chapter") {
                    ForEach(model.chapters(for: trackID)) { candidate in
                        Button(candidate.chapter.title) {
                            if let trackID { draft = model.makeDraft(trackID: trackID, chapter: candidate) }
                        }
                    }
                }
                .disabled(model.chapters(for: trackID).isEmpty || model.loadFailed)
            }
            HStack {
                Text("Split episode into segments of")
                Picker("Segment Length", selection: $segmentLength) {
                    ForEach([5.0, 10.0, 15.0, 30.0, 60.0, 120.0], id: \.self) { value in
                        Text("\(Int(value)) seconds").tag(value)
                    }
                }
                .labelsHidden()
                .frame(width: 130)
                Button("Create Segments") {
                    if let trackID { _ = model.createFromChapters(trackID: trackID, maximumLength: segmentLength) }
                }
                .disabled(trackID == nil || model.loadFailed)
                Spacer()
                Toggle("Continue to next segment", isOn: Binding(
                    get: { model.state.advanceAutomatically },
                    set: { model.setAdvanceAutomatically($0) }
                ))
                .toggleStyle(.checkbox)
                .disabled(model.loadFailed)
            }
            if model.isActive { activePanel }
            HSplitView {
                list.frame(minWidth: 270, idealWidth: 320, maxWidth: 420)
                Group {
                    if let draft {
                        LoopPracticeEditor(
                            player: player,
                            model: model,
                            initial: draft,
                            close: { self.draft = nil }
                        )
                        .id(draft.id)
                    } else if let selected = model.state.selected {
                        LoopPracticeDetails(model: model, segment: selected, edit: { draft = selected })
                            .id(selected.id)
                    } else {
                        Text("Create a segment or choose a chapter to start practicing.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(minWidth: 430, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(16)
        .frame(minWidth: 800, idealWidth: 960, minHeight: 560, idealHeight: 700)
        .onAppear {
            model.connect(player: player)
            if trackID == nil {
                let available = model.tracks
                if let current = player.currentTrack, available.contains(where: { $0.id == current.id }) {
                    trackID = current.id
                } else if let selected = model.state.selected, available.contains(where: { $0.id == selected.trackID }) {
                    trackID = selected.trackID
                } else {
                    trackID = available.first?.id
                }
            }
        }
        .task {
            await player.chapterPlaylists.loadEmbeddedChapters(player: player)
        }
        .confirmationDialog("Reset unreadable practice segments?", isPresented: $confirmingRecovery, titleVisibility: .visible) {
            Button("Back Up and Reset", role: .destructive) { model.recoverUnreadableData() }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var messages: some View {
        if let error = model.errorText {
            HStack {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                Spacer()
                if model.loadFailed {
                    Button("Retry") { model.reload() }
                    Button("Recover") { confirmingRecovery = true }
                } else {
                    Button("Dismiss") { model.dismissError() }
                }
            }
        } else if let status = model.statusText {
            Text(status).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var activePanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let segment = model.state.segments.first(where: { $0.id == model.activeID }) {
                HStack {
                    Text(segment.title).font(.headline)
                    Spacer()
                    Text("Repetition \(model.repetition + 1) of \(segment.repetitions)")
                    Text(String(format: "%.2fx", Double(model.currentRate ?? 1))).monospacedDigit()
                }
                ProgressView(value: min(1, max(0, (player.currentTime.isFinite ? player.currentTime - segment.start : 0) / segment.duration)))
                HStack {
                    Text("\(PracticeTime.format(segment.start)) – \(PracticeTime.format(segment.end))").monospacedDigit()
                    if model.phase == .gap || model.gapRemaining > 0 {
                        Text(String(format: "Next repetition in %.1f seconds", model.gapRemaining))
                    }
                    Spacer()
                    Button(model.phase == .paused ? "Resume" : "Pause") { model.togglePause() }
                    if model.phase == .gap {
                        Button("Skip Pause") { model.skipGap() }
                    }
                    Button("Restart Repetition") { model.restartRepetition() }
                    Button("Stop") { model.stop() }
                }
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Search segments and notes", text: $query)
                .textFieldStyle(.roundedBorder)
            Picker("Show", selection: $filter) {
                ForEach(LoopPracticeFilter.allCases) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Toggle("All episodes", isOn: $allEpisodes).toggleStyle(.checkbox)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if visible.isEmpty {
                        Text("No practice segments match.").foregroundStyle(.secondary).padding(.vertical, 12)
                    }
                    ForEach(visible) { segment in
                        Button {
                            model.select(segment.id)
                            draft = nil
                        } label: {
                            HStack(alignment: .top) {
                                Image(systemName: model.problem(for: segment) != nil ? "exclamationmark.triangle" : (segment.completed ? "checkmark.circle.fill" : "repeat"))
                                    .foregroundStyle(model.problem(for: segment) != nil ? Color.orange : Color.accentColor)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(segment.title).lineLimit(1)
                                    Text("\(PracticeTime.format(segment.start)) – \(PracticeTime.format(segment.end))")
                                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                                    if allEpisodes {
                                        Text(segment.episodeTitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                                Spacer()
                            }
                            .padding(7)
                            .contentShape(Rectangle())
                            .background(model.state.selected?.id == segment.id ? Color.accentColor.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Move Up") { model.move(segment.id, by: -1) }
                            Button("Move Down") { model.move(segment.id, by: 1) }
                            Button("Duplicate") { _ = model.duplicate(segment.id) }
                            Button("Delete", role: .destructive) { model.delete(segment.id) }
                        }
                    }
                }
            }
            if model.deleted != nil {
                Button("Undo Delete") { model.undoDelete() }
            }
        }
        .padding(.trailing, 8)
    }

    private var fileMenu: some View {
        Menu("Import and Export") {
            Button("Import into Selected Episode…") {
                guard let trackID else { return }
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.json]
                panel.allowsMultipleSelection = false
                panel.canChooseDirectories = false
                if panel.runModal() == .OK, let url = panel.url {
                    _ = model.importSegments(from: url, into: trackID)
                }
            }
            .disabled(trackID == nil || model.loadFailed)
            Button("Export Selected Episode…") { export(trackID: trackID) }
                .disabled(trackID == nil || model.loadFailed)
            Button("Export All Segments…") { export(trackID: nil) }
                .disabled(model.state.segments.isEmpty || model.loadFailed)
        }
        .fixedSize()
    }

    private func export(trackID: UUID?) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Loop Practice.json"
        if panel.runModal() == .OK, let url = panel.url {
            model.exportSegments(to: url, trackID: trackID)
        }
    }
}

private struct LoopPracticeDetails: View {
    @ObservedObject var model: LoopPracticeModel
    let segment: LoopPracticeSegment
    let edit: () -> Void
    @State private var note = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(segment.title).font(.title3.weight(.semibold))
                Text(segment.episodeTitle).foregroundStyle(.secondary)
                Text("A  \(PracticeTime.format(segment.start))     B  \(PracticeTime.format(segment.end))")
                    .monospacedDigit()
                if let problem = model.problem(for: segment) {
                    HStack {
                        Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                        if segment.problem(duration: model.duration(for: segment.trackID)) != nil,
                           model.duration(for: segment.trackID) >= 0.5 {
                            Button("Fit to Episode") { model.repair(segment.id) }
                        }
                    }
                }
                HStack {
                    Button {
                        model.start(segment.id)
                    } label: {
                        Label("Start Practice", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.problem(for: segment) != nil || model.loadFailed)
                    Button("Edit", action: edit).disabled(model.loadFailed)
                    Button("Duplicate") { _ = model.duplicate(segment.id) }.disabled(model.loadFailed)
                    Button("Delete", role: .destructive) { model.delete(segment.id) }.disabled(model.loadFailed)
                }
                Toggle("Completed", isOn: Binding(
                    get: { segment.completed },
                    set: { model.setCompleted(segment.id, completed: $0) }
                ))
                .disabled(model.loadFailed)
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    GridRow {
                        Text("Repetitions")
                        Text("\(segment.repetitions)")
                    }
                    GridRow {
                        Text("Pause between repetitions")
                        Text(String(format: "%.1f seconds", segment.gap))
                    }
                    GridRow {
                        Text("Speed")
                        Text(String(format: "%.2fx to %.2fx", Double(segment.initialRate), Double(segment.finalRate)))
                    }
                    GridRow {
                        Text("Estimated time")
                        Text(PracticeTime.format(segment.estimatedDuration))
                    }
                    GridRow {
                        Text("Practice history")
                        Text("\(segment.completedSessions) sessions, \(segment.completedRepetitions) repetitions")
                    }
                    if let last = segment.lastPracticed {
                        GridRow {
                            Text("Last practiced")
                            Text(last.formatted(date: .abbreviated, time: .shortened))
                        }
                    }
                }
                Divider()
                Text("Notes").font(.headline)
                TextEditor(text: $note)
                    .frame(minHeight: 120)
                    .border(Color.secondary.opacity(0.25))
                HStack {
                    Spacer()
                    Button("Revert Note") { note = segment.note }
                        .disabled(note == segment.note)
                    Button("Save Note") { model.setNote(segment.id, note: note) }
                        .disabled(note == segment.note || model.loadFailed)
                }
            }
            .padding(.leading, 12)
        }
        .onAppear { note = segment.note }
        .onChange(of: segment.note) { value in note = value }
    }
}

private struct LoopPracticeEditor: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: LoopPracticeModel
    let initial: LoopPracticeSegment
    let close: () -> Void

    @State private var value: LoopPracticeSegment
    @State private var startText: String
    @State private var endText: String

    init(player: PlayerViewModel, model: LoopPracticeModel, initial: LoopPracticeSegment, close: @escaping () -> Void) {
        self.player = player
        self.model = model
        self.initial = initial
        self.close = close
        _value = State(initialValue: initial)
        _startText = State(initialValue: PracticeTime.format(initial.start))
        _endText = State(initialValue: PracticeTime.format(initial.end))
    }

    private var canCapture: Bool {
        player.currentTrack?.id == value.trackID && player.currentTime.isFinite
    }

    private var parsed: LoopPracticeSegment? {
        guard let start = try? PracticeTime.parse(startText),
              let end = try? PracticeTime.parse(endText) else { return nil }
        var result = value
        result.start = startText == PracticeTime.format(initial.start) ? initial.start : start
        result.end = endText == PracticeTime.format(initial.end) ? initial.end : end
        return result
    }

    private var validation: String? {
        guard let parsed else { return "Enter times such as 12.5, 1:12.500, or 1:02:03" }
        do {
            try parsed.validate()
        } catch {
            return error.localizedDescription
        }
        return parsed.problem(duration: model.duration(for: parsed.trackID))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Edit Practice Segment").font(.title3.weight(.semibold))
                TextField("Name", text: $value.title).textFieldStyle(.roundedBorder)
                timeRow(label: "A", text: $startText)
                timeRow(label: "B", text: $endText)
                Stepper("Repetitions: \(value.repetitions)", value: $value.repetitions, in: 1...50)
                HStack {
                    Text("Pause between repetitions")
                    Slider(value: $value.gap, in: 0...60, step: 0.5)
                    Text(String(format: "%.1f s", value.gap)).monospacedDigit().frame(width: 55)
                }
                HStack {
                    Text("Starting speed")
                    Slider(value: Binding(
                        get: { Double(value.initialRate) },
                        set: { speed in
                            value.initialRate = Float(speed)
                            if value.finalRate < value.initialRate { value.finalRate = value.initialRate }
                        }
                    ), in: 0.5...2, step: 0.05)
                    Text(String(format: "%.2fx", Double(value.initialRate))).monospacedDigit().frame(width: 55)
                }
                HStack {
                    Text("Final speed")
                    Slider(value: Binding(
                        get: { Double(value.finalRate) },
                        set: { speed in
                            value.finalRate = Float(speed)
                            if value.initialRate > value.finalRate { value.initialRate = value.finalRate }
                        }
                    ), in: 0.5...2, step: 0.05)
                    Text(String(format: "%.2fx", Double(value.finalRate))).monospacedDigit().frame(width: 55)
                }
                Text("Notes").font(.headline)
                TextEditor(text: $value.note)
                    .frame(minHeight: 100)
                    .border(Color.secondary.opacity(0.25))
                if let validation {
                    Text(validation).foregroundStyle(.red).font(.caption)
                } else if let parsed {
                    Text("Estimated time: \(PracticeTime.format(parsed.estimatedDuration))")
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Spacer()
                    Button("Cancel", action: close)
                    Button("Save") {
                        if let parsed, model.save(parsed) != nil { close() }
                    }
                    .disabled(validation != nil || model.loadFailed)
                    Button("Save and Play") {
                        if let parsed, let id = model.save(parsed) {
                            close()
                            model.start(id)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(validation != nil || model.loadFailed)
                }
            }
            .padding(.leading, 12)
        }
    }

    private func timeRow(label: String, text: Binding<String>) -> some View {
        HStack {
            Text(label).font(.headline).frame(width: 20)
            TextField("Time", text: text).textFieldStyle(.roundedBorder).frame(width: 140)
            Button("−0.5 s") { adjust(text, by: -0.5) }
            Button("+0.5 s") { adjust(text, by: 0.5) }
            Button("Use Current Position") {
                text.wrappedValue = PracticeTime.format(player.currentTime)
            }
            .disabled(!canCapture)
        }
    }

    private func adjust(_ text: Binding<String>, by offset: Double) {
        guard let time = try? PracticeTime.parse(text.wrappedValue) else { return }
        let length = model.duration(for: value.trackID)
        text.wrappedValue = PracticeTime.format(min(length, max(0, time + offset)))
    }
}
