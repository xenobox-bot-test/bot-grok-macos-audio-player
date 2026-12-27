import SwiftUI
import AudioPlayerCore

public typealias PodcastErrataModel = AudioProjectModel<PodcastErrataProject>

struct PodcastErrataLauncherButton: View {
    @ObservedObject var player: PlayerViewModel

    var body: some View {
        AudioProjectLauncherButton(
            player: player,
            model: player.podcastErrata,
            title: "Podcast Corrections",
            systemImage: "text.badge.checkmark",
            identifier: "openPodcastErrata"
        ) { close in
            PodcastErrataView(player: player, model: player.podcastErrata, close: close)
        }
    }
}

private struct PodcastErratumDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let entry: PodcastErratum
}

private enum PodcastErrataFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case unread = "Unread"
    case retracted = "Retracted"

    var id: String { rawValue }
}

struct PodcastErrataView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastErrataModel
    let close: () -> Void

    @State private var newName = ""
    @State private var newTrackID: UUID?
    @State private var draft: PodcastErratumDraft?
    @State private var filter = PodcastErrataFilter.all
    @State private var shiftText = "0"
    @State private var replacementID: UUID?
    @State private var removeOutOfRange = false
    @State private var replaceOnImport = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AudioProjectHeader(model: model, title: "Podcast Corrections", close: close)
            HStack {
                TextField("New corrections project", text: $newName)
                    .textFieldStyle(.roundedBorder)
                AudioProjectTrackPicker(player: player, trackID: $newTrackID, title: "Episode")
                    .frame(maxWidth: 320)
                Button("Create") {
                    do {
                        let track = try audioProjectTrack(player, newTrackID)
                        let project = try PodcastErrataProject(name: newName, track: track)
                        if model.add(project) != nil { newName = "" }
                    } catch {
                        model.report(error)
                    }
                }
            }
            .disabled(model.loadFailed)
            Divider()
            if let project = model.state.selected {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        listening(project)
                        Divider()
                        entries(project)
                        Divider()
                        tools(project)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .disabled(model.loadFailed)
            } else {
                Text("Record corrections for an episode. Playback pauses at each unread correction so you can read it.")
                    .foregroundColor(.secondary)
                Spacer()
            }
        }
        .padding(20)
        .frame(minWidth: 760, minHeight: 600)
        .sheet(item: $draft) { value in
            PodcastErratumEditor(draft: value, model: model, close: { draft = nil })
        }
        .onAppear {
            if newTrackID == nil { newTrackID = player.currentTrack?.id ?? player.library.first?.id }
        }
    }

    @ViewBuilder
    private func listening(_ project: PodcastErrataProject) -> some View {
        HStack {
            Text(project.audio.sourceTitle).font(.headline)
            Spacer()
            Text("\(project.unreadCount) unread of \(project.entries.count)")
                .foregroundColor(.secondary)
        }
        AudioProjectTransport(model: model, project: project)
        HStack {
            Toggle("Pause Only for Critical Corrections", isOn: Binding(
                get: { project.pauseOnlyForCritical },
                set: { value in _ = model.edit(project.id) { $0.setPauseOnlyForCritical(value) } }
            ))
            Spacer()
            Button("Start Over") { _ = model.edit(project.id) { $0.restart(resetAcknowledgements: false) } }
            Button("Start Over and Mark All Unread") {
                _ = model.edit(project.id) { $0.restart(resetAcknowledgements: true) }
            }
        }
        if let pending = project.pending {
            GroupBox("Correction at \(AudioToolText.format(pending.time))") {
                VStack(alignment: .leading, spacing: 8) {
                    details(pending)
                    HStack {
                        Button("Acknowledge") {
                            _ = model.edit(project.id) { try $0.acknowledge(pending.id) }
                        }
                        Button("Acknowledge and Continue") {
                            if model.edit(project.id, { try $0.acknowledge(pending.id) }) {
                                _ = model.play(project.id)
                            }
                        }
                        .keyboardShortcut(.defaultAction)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }
        }
    }

    @ViewBuilder
    private func details(_ entry: PodcastErratum) -> some View {
        Text("Original: \(entry.original)")
            .foregroundColor(.secondary)
            .textSelection(.enabled)
        Text("Correction: \(entry.correction)")
            .textSelection(.enabled)
        if !entry.source.isEmpty {
            Text("Source: \(entry.source)")
                .font(.caption)
                .textSelection(.enabled)
        }
    }

    @ViewBuilder
    private func entries(_ project: PodcastErrataProject) -> some View {
        HStack {
            Picker("Show", selection: $filter) {
                ForEach(PodcastErrataFilter.allCases) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 380)
            Spacer()
            Button("Mark All as Read") { _ = model.edit(project.id) { $0.acknowledgeAll() } }
                .disabled(project.unreadCount == 0)
            Button("Add Correction") {
                let time = min(project.position, project.audio.end - 0.1)
                draft = PodcastErratumDraft(
                    projectID: project.id,
                    entry: PodcastErratum(time: time, original: "", correction: "")
                )
            }
        }
        let visible = project.entries.filter { entry in
            switch filter {
            case .all: return true
            case .unread: return !entry.acknowledged && !entry.retracted
            case .retracted: return entry.retracted
            }
        }
        if visible.isEmpty {
            Text("No corrections to show").foregroundColor(.secondary)
        }
        ForEach(visible) { entry in
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(AudioToolText.format(entry.time)).monospacedDigit().bold()
                    Text(entry.severity.title)
                        .foregroundColor(entry.severity == .critical ? .red : .secondary)
                    Text(entry.retracted ? "Retracted" : (entry.acknowledged ? "Read" : "Unread"))
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("Listen with Context") {
                        if model.edit(project.id, undo: false, { try $0.go(to: entry.id, context: 5) }) {
                            _ = model.play(project.id)
                        }
                    }
                    Button("Edit") {
                        draft = PodcastErratumDraft(projectID: project.id, entry: entry)
                    }
                    Menu("More") {
                        if !entry.retracted {
                            if entry.acknowledged {
                                Button("Mark as Unread") {
                                    _ = model.edit(project.id) { try $0.markUnread(entry.id) }
                                }
                            } else {
                                Button("Mark as Read") {
                                    _ = model.edit(project.id) { try $0.acknowledge(entry.id) }
                                }
                            }
                        }
                        Button(entry.retracted ? "Restore Correction" : "Retract Correction") {
                            _ = model.edit(project.id) {
                                try $0.setRetracted(entry.id, retracted: !entry.retracted)
                            }
                        }
                        Button("Delete Correction", role: .destructive) {
                            _ = model.edit(project.id) { try $0.remove(entry.id) }
                        }
                    }
                    .frame(width: 80)
                }
                details(entry)
            }
            .padding(8)
            .background(Color.secondary.opacity(0.06))
            .cornerRadius(6)
            .opacity(entry.retracted ? 0.65 : 1)
        }
    }

    @ViewBuilder
    private func tools(_ project: PodcastErrataProject) -> some View {
        GroupBox("Import and Export") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Toggle("Replace existing corrections when importing", isOn: $replaceOnImport)
                    Spacer()
                    Button("Import Corrections…") { importDocument(project) }
                }
                HStack {
                    Spacer()
                    Button("Export Corrections…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "json") {
                            _ = model.export(project.id, to: url) { try $0.documentData() }
                        }
                    }
                    Button("Export Text Report…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "txt") {
                            _ = model.export(project.id, to: url) { $0.reportData() }
                        }
                    }
                }
                .disabled(project.entries.isEmpty)
            }
            .padding(4)
        }
        GroupBox("Adjust Episode") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField("Offset in seconds", text: $shiftText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 150)
                    Button("Shift All Corrections") {
                        let text = shiftText.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard let offset = Double(text), offset.isFinite else {
                            model.report(AudioToolError.invalid("Enter an offset in seconds, such as 2.5 or -2.5"))
                            return
                        }
                        _ = model.edit(project.id) { try $0.shift(by: offset) }
                    }
                    .disabled(project.entries.isEmpty)
                }
                HStack {
                    AudioProjectTrackPicker(player: player, trackID: $replacementID, title: "Replacement")
                    Toggle("Remove corrections beyond the end", isOn: $removeOutOfRange)
                    Button("Replace") {
                        do {
                            let track = try audioProjectTrack(player, replacementID)
                            let remove = removeOutOfRange
                            _ = model.edit(project.id) {
                                try $0.replaceAudio(with: track, removeOutOfRange: remove)
                            }
                        } catch {
                            model.report(error)
                        }
                    }
                    .disabled(replacementID == nil)
                }
            }
            .padding(4)
        }
    }

    private func importDocument(_ project: PodcastErrataProject) {
        guard let url = audioProjectOpenPanel(extensions: ["json"]) else { return }
        do {
            let data = try readAudioToolImport(url)
            let replacing = replaceOnImport
            if model.edit(project.id, { try $0.importDocument(data, replacing: replacing) }) {
                model.setStatus("Imported corrections")
            }
        } catch {
            model.report(AudioToolError.invalid("Could not import corrections: \(error.localizedDescription)"))
        }
    }
}

private struct PodcastErratumEditor: View {
    let draft: PodcastErratumDraft
    @ObservedObject var model: PodcastErrataModel
    let close: () -> Void
    @State private var time: String
    @State private var original: String
    @State private var correction: String
    @State private var source: String
    @State private var severity: PodcastErratumSeverity
    @State private var error: String?

    init(draft: PodcastErratumDraft, model: PodcastErrataModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _time = State(initialValue: audioToolTimeField(draft.entry.time))
        _original = State(initialValue: draft.entry.original)
        _correction = State(initialValue: draft.entry.correction)
        _source = State(initialValue: draft.entry.source)
        _severity = State(initialValue: draft.entry.severity)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Edit Correction").font(.headline)
            HStack {
                TextField("Time", text: $time).textFieldStyle(.roundedBorder)
                Picker("Severity", selection: $severity) {
                    ForEach(PodcastErratumSeverity.allCases) { value in
                        Text(value.title).tag(value)
                    }
                }
            }
            Text("Original statement")
            TextEditor(text: $original).frame(height: 80).border(Color.secondary.opacity(0.3))
            Text("Correction")
            TextEditor(text: $correction).frame(height: 80).border(Color.secondary.opacity(0.3))
            TextField("Source (optional)", text: $source).textFieldStyle(.roundedBorder)
            if let error {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    private func save() {
        do {
            var entry = draft.entry
            entry.time = try audioToolEditedTime(time, original: draft.entry.time)
            entry.original = original
            entry.correction = correction
            entry.source = source
            entry.severity = severity
            let value = entry
            if model.edit(draft.projectID, { try $0.save(value) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the correction"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
