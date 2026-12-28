import SwiftUI
import AudioPlayerCore

public typealias AudioPrivacyReviewModel = AudioProjectModel<AudioPrivacyProject>

fileprivate struct PrivacyDetailDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let detail: PrivacyDetail
}

struct AudioPrivacyReviewView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: AudioPrivacyReviewModel
    let close: () -> Void

    @State private var draft: PrivacyDetailDraft?
    @State private var scanning: UUID?
    @State private var pendingDelete: PrivacyDetail?
    @State private var filter: PrivacyReviewDecision?
    @State private var padding = "1"
    @State private var conversion = ""
    @State private var converted = ""
    @State private var confirmClear = false

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Audio Privacy Review",
            introduction: "Mark personal information before playing a recording for other people. Details waiting for review are skipped along with excluded details. Playback skipping does not change the original audio file.",
            close: close,
            make: { try AudioPrivacyProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                Picker("Playback", selection: Binding<PrivacyPlaybackMode>(
                    get: { project.mode },
                    set: { mode in _ = model.edit(project.id) { try $0.setMode(mode) } }
                )) {
                    ForEach(PrivacyPlaybackMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                if project.mode != .shared {
                    Label("This mode can play personal information. Switch to Shared Listening before playing for others.",
                          systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundColor(.orange)
                }
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
            }
            Divider()
            summary(project)
            Divider()
            list(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project, canExportText: !project.details.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
            HStack {
                Text("JSON and CSV exports contain the private details. The shared report contains only time ranges.")
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                Button("Export Shared Report…") {
                    if let url = audioToolSavePanel(name: project.name + " shared timeline", extension: "md") {
                        _ = model.export(project.id, to: url) { try $0.sharedReportData() }
                    }
                }
                .disabled(project.pendingCount > 0)
            }
        }
        .sheet(item: $draft) { value in
            PrivacyDetailEditor(draft: value, model: model, close: { draft = nil })
        }
        .sheet(isPresented: Binding<Bool>(
            get: { scanning != nil },
            set: { if !$0 { scanning = nil } }
        )) {
            if let id = scanning {
                PrivacyTranscriptScanner(projectID: id, model: model, close: { scanning = nil })
            }
        }
        .confirmationDialog("Delete this privacy detail?", isPresented: Binding<Bool>(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        ), presenting: pendingDelete) { detail in
            Button("Delete Detail", role: .destructive) {
                if let id = model.state.selectedID {
                    _ = model.edit(id) { try $0.remove(detail.id) }
                }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { _ in
            Text("Audio that is no longer covered by another privacy detail will play during shared listening.")
        }
        .confirmationDialog("Clear all pending details for sharing?", isPresented: $confirmClear) {
            Button("Clear All Pending Details") {
                if let id = model.state.selectedID {
                    _ = model.edit(id) { try $0.decidePending(category: nil, decision: .cleared) }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .onChange(of: model.state.selectedID) { _ in
            converted = ""
            conversion = ""
            padding = String(model.state.selected?.padding ?? 1)
        }
        .onAppear {
            padding = String(model.state.selected?.padding ?? 1)
        }
    }

    private func summary(_ project: AudioPrivacyProject) -> some View {
        GroupBox("Shared Listening Timeline") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Shared audio: \(AudioToolText.format(project.sharedDuration))    Excluded audio: \(AudioToolText.format(project.excludedDuration))")
                    .monospacedDigit()
                if project.pendingCount > 0 {
                    Text("\(project.pendingCount) details still need review and are currently excluded.")
                        .foregroundColor(.orange)
                } else {
                    Text(project.details.isEmpty ? "No personal information has been marked." : "All marked details have been reviewed.")
                        .foregroundColor(.secondary)
                }
                HStack {
                    TextField("Padding in seconds", text: $padding)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 140)
                    Button("Apply Padding") {
                        do {
                            let value = try AudioToolText.parse(padding)
                            _ = model.edit(project.id) { try $0.setPadding(value) }
                        } catch {
                            model.report(error)
                        }
                    }
                    Text("Current padding: \(String(format: "%.1f", project.padding)) seconds on each side")
                        .font(.caption).foregroundColor(.secondary)
                    Spacer()
                }
                HStack {
                    TextField("Time to convert", text: $conversion)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 140)
                    Button("Original to Shared") {
                        convert(project, toShared: true)
                    }
                    Button("Shared to Original") {
                        convert(project, toShared: false)
                    }
                    Button("Go to Shared Time") {
                        do {
                            let time = try AudioToolText.parse(conversion)
                            _ = model.edit(project.id, undo: false) { try $0.seekShared(time) }
                        } catch {
                            model.report(error)
                        }
                    }
                    .disabled(project.sharedSegments.isEmpty)
                }
                if !converted.isEmpty {
                    Text(converted).font(.caption).textSelection(.enabled)
                }
                DisclosureGroup("Retained Sections (\(project.sharedTimeline.count))") {
                    ForEach(project.sharedTimeline) { piece in
                        HStack {
                            Text("Shared \(AudioToolText.format(piece.sharedStart)) to \(AudioToolText.format(piece.sharedEnd))")
                            Spacer()
                            Text("Original \(AudioToolText.format(piece.originalStart)) to \(AudioToolText.format(piece.originalEnd))")
                                .foregroundColor(.secondary)
                        }
                        .font(.caption).monospacedDigit()
                    }
                }
            }
            .padding(4)
        }
    }

    private func convert(_ project: AudioPrivacyProject, toShared: Bool) {
        do {
            let time = try AudioToolText.parse(conversion)
            if toShared {
                let result = try project.sharedTime(forOriginal: time)
                converted = "Original \(AudioToolText.format(time)) corresponds to shared \(AudioToolText.format(result))"
            } else {
                let result = try project.originalTime(forShared: time)
                converted = "Shared \(AudioToolText.format(time)) corresponds to original \(AudioToolText.format(result))"
            }
        } catch {
            converted = ""
            model.report(error)
        }
    }

    @ViewBuilder
    private func list(_ project: AudioPrivacyProject) -> some View {
        HStack {
            Text("Personal Information").font(.headline)
            Spacer()
            Picker("Show", selection: $filter) {
                Text("All").tag(PrivacyReviewDecision?.none)
                ForEach(PrivacyReviewDecision.allCases) { decision in
                    Text(decision.title).tag(Optional(decision))
                }
            }
            .frame(maxWidth: 260)
            Button("Scan Transcript…") { scanning = project.id }
            Button("Add Detail") {
                let start = project.position < project.audio.end - 0.1 ? project.position : 0
                draft = PrivacyDetailDraft(
                    projectID: project.id,
                    detail: PrivacyDetail(title: "", start: start, end: min(project.audio.end, start + 10))
                )
            }
        }
        HStack {
            Button("Exclude All Pending") {
                _ = model.edit(project.id) { try $0.decidePending(category: nil, decision: .exclude) }
            }
            .disabled(project.pendingCount == 0)
            Menu("Review by Category") {
                ForEach(PrivacyDetailCategory.allCases) { category in
                    Menu(category.title) {
                        Button("Exclude Pending Details") {
                            _ = model.edit(project.id) { try $0.decidePending(category: category, decision: .exclude) }
                        }
                        Button("Clear Pending Details") {
                            _ = model.edit(project.id) { try $0.decidePending(category: category, decision: .cleared) }
                        }
                    }
                    .disabled(!project.details.contains { $0.category == category && $0.decision == .pending })
                }
                Divider()
                Button("Clear All Pending Details…") { confirmClear = true }
                    .disabled(project.pendingCount == 0)
            }
            .fixedSize()
            Spacer()
            Button("Merge Overlapping Details") {
                _ = model.edit(project.id) { try $0.mergeOverlapping() }
            }
            .disabled(project.mergeableCount == 0)
        }
        let visible = project.orderedDetails.filter { filter == nil || $0.decision == filter }
        if visible.isEmpty {
            Text(project.details.isEmpty ? "Add a detail or scan a timestamped transcript." : "No details match this filter.")
                .foregroundColor(.secondary)
        }
        ForEach(visible) { detail in
            row(detail, project: project)
        }
    }

    private func row(_ detail: PrivacyDetail, project: AudioPrivacyProject) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(detail.title).bold()
                    Text(detail.category.title).font(.caption).foregroundColor(.secondary)
                    Spacer()
                    Text("\(AudioToolText.format(detail.start)) to \(AudioToolText.format(detail.end))")
                        .font(.caption).monospacedDigit()
                }
                if !detail.note.isEmpty {
                    Text(detail.note).textSelection(.enabled)
                }
                HStack {
                    Picker("Decision", selection: Binding<PrivacyReviewDecision>(
                        get: { detail.decision },
                        set: { decision in
                            _ = model.edit(project.id) { try $0.decide(detail.id, decision: decision) }
                        }
                    )) {
                        ForEach(PrivacyReviewDecision.allCases) { decision in
                            Text(decision.title).tag(decision)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 220)
                    Spacer()
                    Button("Listen Privately") {
                        if model.edit(project.id, undo: false, { try $0.review(detail.id) }) {
                            _ = model.play(project.id)
                        }
                    }
                    Button("Edit…") {
                        draft = PrivacyDetailDraft(projectID: project.id, detail: detail)
                    }
                    Button("Delete…", role: .destructive) { pendingDelete = detail }
                }
            }
            .padding(4)
        }
    }
}

private struct PrivacyDetailEditor: View {
    let draft: PrivacyDetailDraft
    @ObservedObject var model: AudioPrivacyReviewModel
    let close: () -> Void

    @State private var detail: PrivacyDetail
    @State private var start: String
    @State private var end: String
    @State private var error: String?

    init(draft: PrivacyDetailDraft, model: AudioPrivacyReviewModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _detail = State(initialValue: draft.detail)
        _start = State(initialValue: String(draft.detail.start))
        _end = State(initialValue: String(draft.detail.end))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Privacy Detail").font(.title2).bold()
            TextField("Personal information", text: $detail.title).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("to")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            Text("Enter seconds, minutes:seconds, or hours:minutes:seconds.")
                .font(.caption).foregroundColor(.secondary)
            Picker("Category", selection: $detail.category) {
                ForEach(PrivacyDetailCategory.allCases) { category in
                    Text(category.title).tag(category)
                }
            }
            Picker("Decision", selection: $detail.decision) {
                ForEach(PrivacyReviewDecision.allCases) { decision in
                    Text(decision.title).tag(decision)
                }
            }
            Text("Changing the description, category, or time of a saved detail sends it back for review.")
                .font(.caption).foregroundColor(.secondary)
            Text("Private Note")
            TextEditor(text: $detail.note)
                .frame(height: 120)
                .border(Color.secondary.opacity(0.3))
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 540)
    }

    private func save() {
        do {
            var value = detail
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save this privacy detail"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct PrivacyTranscriptScanner: View {
    let projectID: UUID
    @ObservedObject var model: AudioPrivacyReviewModel
    let close: () -> Void

    @State private var transcript = ""
    @State private var terms = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Scan Transcript for Personal Information").font(.title2).bold()
            Text("Enter one timestamped line at a time, for example: 0:10-0:20 | Email me at alex@example.com")
                .font(.caption).foregroundColor(.secondary)
            Text("The scanner finds email addresses, phone numbers, and the custom terms you enter. Every new match is added for review.")
                .font(.caption).foregroundColor(.secondary)
            TextEditor(text: $transcript)
                .font(.system(.body, design: .monospaced))
                .frame(height: 240)
                .border(Color.secondary.opacity(0.3))
            TextField("Custom names or terms, separated by commas", text: $terms)
                .textFieldStyle(.roundedBorder)
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Button("Open Text File…") {
                    guard let url = audioProjectOpenPanel(extensions: ["txt"]) else { return }
                    do {
                        let data = try readAudioToolImport(url)
                        guard let text = String(data: data, encoding: .utf8) else {
                            throw AudioToolError.invalid("Choose a UTF-8 text file")
                        }
                        transcript = text
                        error = nil
                    } catch {
                        self.error = error.localizedDescription
                    }
                }
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Scan and Add") { scan() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 620)
    }

    private func scan() {
        let text = transcript
        let custom = terms
        var count = 0
        if model.edit(projectID, { count = try $0.scanTranscript(text, customTerms: custom) }) {
            model.setStatus(count == 0 ? "No new personal information was found" : "Added \(count) privacy details for review")
            close()
        } else {
            error = model.errorText ?? "Could not scan this transcript"
        }
    }
}
