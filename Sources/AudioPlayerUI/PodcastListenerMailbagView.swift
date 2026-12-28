import SwiftUI
import AudioPlayerCore

public typealias PodcastListenerMailbagModel = AudioProjectModel<PodcastListenerMailbagProject>

private struct ListenerLetterDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let letter: ListenerLetter
}

struct PodcastListenerMailbagView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastListenerMailbagModel
    let close: () -> Void

    @State private var draft: ListenerLetterDraft?
    @State private var workflow: ListenerLetterDraft?
    @State private var deletion: ListenerLetterDraft?
    @State private var bulkProject: UUID?
    @State private var showBulk = false
    @State private var search = ""

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Listener Mailbag",
            introduction: "Collect listener letters, confirm permission to broadcast, assign hosts, and record answers linked to the episode.",
            close: close,
            make: { try PodcastListenerMailbagProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                summary(project)
                HStack {
                    Picker("Show and play", selection: Binding<ListenerMailbagMode>(
                        get: { project.mode },
                        set: { mode in
                            _ = model.edit(project.id) {
                                try $0.configure(mode: mode, topic: $0.topicFilter)
                            }
                        }
                    )) {
                        ForEach(ListenerMailbagMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    Picker("Topic", selection: Binding<String>(
                        get: { project.topicFilter },
                        set: { topic in
                            _ = model.edit(project.id) {
                                try $0.configure(mode: $0.mode, topic: topic)
                            }
                        }
                    )) {
                        Text("All Topics").tag("")
                        ForEach(filterTopics(project), id: \.self) { topic in
                            Text(topic).tag(topic)
                        }
                    }
                }
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
                if project.playbackSegments.isEmpty {
                    Label("No listener letters are available with these filters", systemImage: "exclamationmark.circle")
                        .foregroundColor(.orange)
                }
            }
            Divider()
            list(project)
            Divider()
            Text("JSON exports are full backups and include sender names. CSV exports include only letters allowed on air and hide anonymous senders.")
                .font(.caption).foregroundColor(.secondary)
            ListenerDocumentTransfer(
                model: model, project: project,
                canExportText: !project.exportableLetters.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $draft) { value in
            ListenerLetterEditor(draft: value, model: model, close: { draft = nil })
        }
        .sheet(item: $workflow) { value in
            ListenerLetterWorkflow(draft: value, model: model, close: { workflow = nil })
        }
        .sheet(isPresented: $showBulk) {
            if let bulkProject {
                ListenerMailbagBulkImport(projectID: bulkProject, model: model,
                                          close: { showBulk = false })
            }
        }
        .confirmationDialog("Delete this listener letter?", isPresented: Binding<Bool>(
            get: { deletion != nil },
            set: { if !$0 { deletion = nil } }
        ), presenting: deletion) { value in
            Button("Delete Letter", role: .destructive) {
                _ = model.edit(value.projectID) { try $0.remove(value.letter.id) }
                deletion = nil
            }
            Button("Cancel", role: .cancel) { deletion = nil }
        }
    }

    private func filterTopics(_ project: PodcastListenerMailbagProject) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        if !project.topicFilter.isEmpty {
            result.append(project.topicFilter)
            seen.insert(project.topicFilter.lowercased())
        }
        for letter in project.letters where seen.insert(letter.topic.lowercased()).inserted {
            result.append(letter.topic)
        }
        return result
    }

    private func summary(_ project: PodcastListenerMailbagProject) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(project.letters.filter { $0.status == .received }.count) pending, \(project.letters.filter { $0.status == .selected }.count) selected, \(project.letters.filter { $0.status == .answered }.count) answered")
            Text("Selected audio: \(AudioToolText.format(project.selectedDuration))")
                .font(.caption).foregroundColor(.secondary)
            if let next = project.recommendedLetters.first {
                HStack {
                    Text("Recommended: \(next.subject) (\(next.supporters) \(next.supporters == 1 ? "listener" : "listeners"))")
                        .font(.headline)
                    Spacer()
                    Button("Handle Letter…") {
                        workflow = ListenerLetterDraft(projectID: project.id, letter: next)
                    }
                }
            }
            if !project.topics.isEmpty {
                DisclosureGroup("Topics") {
                    ForEach(project.topics) { topic in
                        HStack {
                            Text(topic.topic)
                            Spacer()
                            Text("\(topic.letters) letters, \(topic.supporters) listeners")
                                .foregroundColor(.secondary)
                        }
                        .font(.caption)
                    }
                }
            }
        }
    }

    private func list(_ project: PodcastListenerMailbagProject) -> some View {
        let query = AudioToolText.clean(search)
        let visible = project.visibleLetters.filter {
            query.isEmpty || $0.publicSender.localizedCaseInsensitiveContains(query) ||
            $0.subject.localizedCaseInsensitiveContains(query) ||
            $0.message.localizedCaseInsensitiveContains(query) ||
            $0.topic.localizedCaseInsensitiveContains(query) ||
            $0.response.localizedCaseInsensitiveContains(query)
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Listener Letters").font(.headline)
                TextField("Search letters", text: $search).textFieldStyle(.roundedBorder)
                Button("Add Letter") {
                    let start = project.position <= project.audio.end - 0.1 ? project.position : project.audio.start
                    draft = ListenerLetterDraft(
                        projectID: project.id,
                        letter: ListenerLetter(
                            topic: project.topicFilter.isEmpty ? "General" : project.topicFilter,
                            start: start, end: min(project.audio.end, start + 5)
                        )
                    )
                }
                .disabled(project.letters.count >= 300)
                Button("Paste Letters…") {
                    bulkProject = project.id
                    showBulk = true
                }
                .disabled(project.letters.count >= 300)
            }
            if visible.isEmpty {
                Text("No listener letters to show.").foregroundColor(.secondary)
            }
            ForEach(visible) { letter in
                row(letter, project: project)
            }
        }
    }

    private func row(_ letter: ListenerLetter, project: PodcastListenerMailbagProject) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(letter.subject).font(.headline)
                Spacer()
                Text("\(AudioToolText.format(letter.start)) to \(AudioToolText.format(letter.end))")
                    .font(.caption).monospacedDigit()
            }
            Text("\(letter.publicSender), \(letter.topic), \(letter.status.title), \(letter.supporters) \(letter.supporters == 1 ? "listener" : "listeners")")
                .font(.caption).foregroundColor(.secondary)
            Text(letter.permission.title)
                .font(.caption)
                .foregroundColor(letter.permission == .allowed ? .secondary : .orange)
            Text(letter.message).font(.callout).textSelection(.enabled)
            if !letter.assignee.isEmpty {
                Text("Host: \(letter.assignee)").font(.caption)
            }
            if !letter.response.isEmpty {
                Text("Response: \(letter.response)").font(.callout)
            }
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(letter.id) }) {
                        _ = model.play(project.id)
                    }
                }
                Button("Edit…") {
                    draft = ListenerLetterDraft(projectID: project.id, letter: letter)
                }
                .disabled(letter.status == .archived)
                if letter.status != .archived {
                    Button("Handle Letter…") {
                        workflow = ListenerLetterDraft(projectID: project.id, letter: letter)
                    }
                    Button("Archive") {
                        _ = model.edit(project.id) { try $0.archive(letter.id) }
                    }
                }
                if letter.status != .received {
                    Button("Reopen") {
                        _ = model.edit(project.id) { try $0.reopen(letter.id) }
                    }
                }
                Spacer()
                Button("Delete", role: .destructive) {
                    deletion = ListenerLetterDraft(projectID: project.id, letter: letter)
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }
}

private struct ListenerLetterEditor: View {
    let draft: ListenerLetterDraft
    @ObservedObject var model: PodcastListenerMailbagModel
    let close: () -> Void
    @State private var letter: ListenerLetter
    @State private var start: String
    @State private var end: String
    @State private var error: String?

    init(draft: ListenerLetterDraft, model: PodcastListenerMailbagModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _letter = State(initialValue: draft.letter)
        _start = State(initialValue: String(draft.letter.start))
        _end = State(initialValue: String(draft.letter.end))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Listener Letter").font(.title2).bold()
            HStack {
                TextField("Sender", text: $letter.sender)
                TextField("Topic", text: $letter.topic)
            }
            TextField("Subject", text: $letter.subject)
            Text("Message").font(.caption)
            TextEditor(text: $letter.message).frame(height: 130)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
            HStack {
                TextField("Start", text: $start)
                Text("to")
                TextField("End", text: $end)
            }
            Picker("Broadcast permission", selection: $letter.permission) {
                ForEach(ListenerLetterPermission.allCases) { permission in
                    Text(permission.title).tag(permission)
                }
            }
            Toggle("Hide sender name in the letter list and CSV exports", isOn: $letter.anonymous)
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 560)
    }

    private func save() {
        do {
            var value = letter
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the listener letter"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct ListenerLetterWorkflow: View {
    let draft: ListenerLetterDraft
    @ObservedObject var model: PodcastListenerMailbagModel
    let close: () -> Void
    @State private var host: String
    @State private var response: String
    @State private var targetID: UUID?
    @State private var error: String?

    init(draft: ListenerLetterDraft, model: PodcastListenerMailbagModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _host = State(initialValue: draft.letter.assignee)
        _response = State(initialValue: draft.letter.response)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let project = model.project(draft.projectID),
               let letter = project.letters.first(where: { $0.id == draft.letter.id }) {
                Text(letter.subject).font(.title2).bold()
                Text(letter.message).lineLimit(6)
                Picker("Broadcast permission", selection: Binding<ListenerLetterPermission>(
                    get: { letter.permission },
                    set: { permission in
                        apply { try $0.setPermission(letter.id, permission) }
                    }
                )) {
                    ForEach(ListenerLetterPermission.allCases) { permission in
                        Text(permission.title).tag(permission)
                    }
                }
                Divider()
                if letter.status == .received || letter.status == .selected {
                    HStack {
                        TextField("Host", text: $host)
                        Button(letter.status == .selected ? "Change Host" : "Select for Episode") {
                            let savedHost = host
                            apply { try $0.selectForEpisode(letter.id, host: savedHost) }
                        }
                        .disabled(letter.permission != .allowed)
                    }
                }
                if letter.status == .selected || letter.status == .answered {
                    Text("Response").font(.caption)
                    TextEditor(text: $response).frame(height: 120)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
                    Button("Save Answer") {
                        let savedResponse = response
                        if apply({ try $0.answer(letter.id, response: savedResponse) }) {
                            close()
                        }
                    }
                }
                if letter.status == .received {
                    let targets = project.letters.filter {
                        $0.id != letter.id && $0.status != .archived &&
                        $0.topic.lowercased() == letter.topic.lowercased() &&
                        $0.permission == .allowed
                    }
                    Divider()
                    Text("Combine Similar Letters").font(.headline)
                    if targets.isEmpty || letter.permission != .allowed {
                        Text("Combining requires another active letter on the same topic, and both listeners must allow broadcasting.")
                            .font(.caption).foregroundColor(.secondary)
                    } else {
                        Picker("Combine into", selection: $targetID) {
                            Text("Choose a letter").tag(UUID?.none)
                            ForEach(targets) { target in
                                Text(target.subject).tag(Optional(target.id))
                            }
                        }
                        Button("Combine Letters") {
                            guard let targetID else { return }
                            if apply({ try $0.combine(letter.id, into: targetID) }) {
                                close()
                            }
                        }
                        .disabled(targetID == nil)
                    }
                }
                if letter.status == .archived {
                    Text("This letter is archived.").foregroundColor(.secondary)
                }
            } else {
                Text("This listener letter no longer exists.").foregroundColor(.red)
            }
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Done") { close() }.keyboardShortcut(.cancelAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 560)
    }

    @discardableResult
    private func apply(_ body: (inout PodcastListenerMailbagProject) throws -> Void) -> Bool {
        if model.edit(draft.projectID, body) {
            error = nil
            return true
        }
        error = model.errorText ?? "Could not save the listener letter"
        return false
    }
}

private struct ListenerMailbagBulkImport: View {
    let projectID: UUID
    @ObservedObject var model: PodcastListenerMailbagModel
    let close: () -> Void
    @State private var text = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Paste Listener Letters").font(.title2).bold()
            Text("Enter one letter per line with tabs between sender, subject, and message. You can add a topic as a fourth column. Each letter is assigned five seconds starting at the current position, and broadcast permission starts as not confirmed.")
                .font(.caption).foregroundColor(.secondary)
            TextEditor(text: $text).frame(height: 220)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Import") {
                    let saved = text
                    var count = 0
                    if model.edit(projectID, { count = try $0.importLines(saved) }) {
                        model.setStatus(count == 1 ? "Imported 1 letter" : "Imported \(count) letters")
                        close()
                    } else {
                        error = model.errorText ?? "Could not import the letters"
                    }
                }
                .disabled(AudioToolText.clean(text).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 600)
    }
}
