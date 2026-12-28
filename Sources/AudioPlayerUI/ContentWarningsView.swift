import SwiftUI
import AudioPlayerCore

public typealias ContentWarningsModel = AudioProjectModel<ContentWarningProject>

struct ContentWarningsLauncherButton: View {
    @ObservedObject var player: PlayerViewModel

    var body: some View {
        AudioProjectLauncherButton(
            player: player,
            model: player.contentWarnings,
            title: "Content Warnings",
            systemImage: "exclamationmark.shield",
            identifier: "openContentWarnings"
        ) { close in
            ContentWarningsView(player: player, model: player.contentWarnings, close: close)
        }
    }
}

private struct ContentWarningDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let section: ContentWarningSection
}

struct ContentWarningsView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: ContentWarningsModel
    let close: () -> Void

    @State private var draft: ContentWarningDraft?
    @State private var filter: ContentWarningCategory?
    @State private var replaceOnImport = false
    @State private var shiftText = "0"

    var body: some View {
        ListenerToolShell(
            player: player,
            model: model,
            title: "Content Warnings",
            introduction: "Mark sensitive sections of an episode and choose, for each category, whether to pause, skip, or play normally.",
            close: close,
            make: { try ContentWarningProject(name: $0, track: $1) }
        ) { project in
            listening(project)
            Divider()
            policies(project)
            Divider()
            sections(project)
            Divider()
            transfer(project)
        }
        .sheet(item: $draft) { value in
            ContentWarningEditor(draft: value, model: model, close: { draft = nil })
        }
    }

    @ViewBuilder
    private func listening(_ project: ContentWarningProject) -> some View {
        HStack {
            Text(project.audio.sourceTitle).font(.headline)
            Spacer()
            Text("Listening time \(AudioToolText.format(project.listeningDuration)), skipping \(AudioToolText.format(project.skippedDuration))")
                .foregroundColor(.secondary)
        }
        AudioProjectTransport(model: model, project: project)
        ListenerEpisodeControls(
            player: player, model: model, project: project,
            duration: project.audio.end, position: project.position,
            replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
        )
        if !project.pendingWarnings.isEmpty {
            GroupBox("Content Warning") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(project.pendingWarnings) { warning in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(warning.category.title), \(AudioToolText.format(warning.start)) to \(AudioToolText.format(warning.end))")
                                .bold()
                            Text(warning.detail).textSelection(.enabled)
                        }
                    }
                    HStack {
                        Button("Listen Anyway") {
                            if model.edit(project.id, undo: false, { try $0.acknowledgePending() }) {
                                _ = model.play(project.id)
                            }
                        }
                        Button("Skip This Section") {
                            if model.edit(project.id, undo: false, { try $0.skipPending() }),
                               model.project(project.id)?.finished == false {
                                _ = model.play(project.id)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }
        }
        HStack {
            if project.finished {
                Text("Finished").foregroundColor(.secondary)
            }
            Spacer()
            Button("Start Over") { _ = model.edit(project.id) { $0.restart() } }
        }
    }

    private func policies(_ project: ContentWarningProject) -> some View {
        DisclosureGroup("Category Settings") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(ContentWarningCategory.allCases) { category in
                    Picker(category.title, selection: Binding<ContentWarningAction>(
                        get: { model.project(project.id)?.policy(for: category) ?? .warn },
                        set: { value in _ = model.edit(project.id) { try $0.setPolicy(value, for: category) } }
                    )) {
                        ForEach(ContentWarningAction.allCases) { action in
                            Text(action.title).tag(action)
                        }
                    }
                }
                Text("When sections overlap, skipping takes priority over warning. A setting on an individual section takes priority over its category.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.top, 4)
        }
    }

    @ViewBuilder
    private func sections(_ project: ContentWarningProject) -> some View {
        HStack {
            Picker("Show", selection: $filter) {
                Text("All Categories").tag(ContentWarningCategory?.none)
                ForEach(ContentWarningCategory.allCases) { category in
                    Text(category.title).tag(Optional(category))
                }
            }
            .frame(maxWidth: 300)
            Spacer()
            Button("Add Content Warning") {
                let start = min(project.position, max(0, project.audio.end - 0.1))
                let end = min(project.audio.end, start + 10)
                draft = ContentWarningDraft(
                    projectID: project.id,
                    section: ContentWarningSection(start: start, end: end, category: filter ?? .other)
                )
            }
        }
        let visible = project.sections.filter { filter == nil || $0.category == filter }
        if visible.isEmpty {
            Text("No content warnings to show").foregroundColor(.secondary)
        }
        ForEach(visible) { section in
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("\(AudioToolText.format(section.start)) to \(AudioToolText.format(section.end))")
                        .monospacedDigit().bold()
                    Text(section.category.title)
                    Text(project.action(for: section).title)
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("Listen Before") {
                        let time = max(project.audio.start, section.start - 5)
                        if model.seek(project.id, to: time) && model.activeID != project.id {
                            if let current = model.project(project.id), !current.finished, current.pendingWarnings.isEmpty {
                                _ = model.play(project.id)
                            }
                        }
                    }
                    Button("Edit") {
                        draft = ContentWarningDraft(projectID: project.id, section: section)
                    }
                    Button("Delete", role: .destructive) {
                        _ = model.edit(project.id) { try $0.remove(section.id) }
                    }
                }
                Text(section.detail).textSelection(.enabled)
            }
            .padding(8)
            .background(Color.secondary.opacity(0.06))
            .cornerRadius(6)
        }
    }

    private func transfer(_ project: ContentWarningProject) -> some View {
        GroupBox("Import, Export, and Timing") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Toggle("Replace existing warnings when importing", isOn: $replaceOnImport)
                    Spacer()
                    Button("Import…") { importFile(project) }
                }
                HStack {
                    Spacer()
                    Button("Export JSON…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "json") {
                            _ = model.export(project.id, to: url) { try $0.documentData() }
                        }
                    }
                    Button("Export Text…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "txt") {
                            _ = model.export(project.id, to: url) { $0.textData() }
                        }
                    }
                }
                .disabled(project.sections.isEmpty)
                Text("Text format: start - end | category | description, one warning per line. JSON also saves category settings and individual overrides.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                HStack {
                    TextField("Offset in seconds", text: $shiftText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 150)
                    Button("Shift All Warnings") {
                        guard let offset = Double(shiftText.trimmingCharacters(in: .whitespacesAndNewlines)),
                              offset.isFinite else {
                            model.report(AudioToolError.invalid("Enter an offset in seconds, such as 2.5 or -2.5"))
                            return
                        }
                        _ = model.edit(project.id) { try $0.shift(by: offset) }
                    }
                    .disabled(project.sections.isEmpty)
                }
            }
            .padding(4)
        }
    }

    private func importFile(_ project: ContentWarningProject) {
        guard let url = audioProjectOpenPanel(extensions: ["json", "txt"]) else { return }
        do {
            let data = try readAudioToolImport(url)
            let replacing = replaceOnImport
            let isText = url.pathExtension.lowercased() == "txt"
            if model.edit(project.id, {
                if isText {
                    try $0.importText(data, replacing: replacing)
                } else {
                    try $0.importDocument(data, replacing: replacing)
                }
            }) {
                model.setStatus("Imported content warnings")
            }
        } catch {
            model.report(AudioToolError.invalid("Could not import content warnings: \(error.localizedDescription)"))
        }
    }
}

private struct ContentWarningEditor: View {
    let draft: ContentWarningDraft
    @ObservedObject var model: ContentWarningsModel
    let close: () -> Void
    @State private var start: String
    @State private var end: String
    @State private var category: ContentWarningCategory
    @State private var detail: String
    @State private var override: ContentWarningAction?
    @State private var error: String?

    init(draft: ContentWarningDraft, model: ContentWarningsModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _start = State(initialValue: audioToolTimeField(draft.section.start))
        _end = State(initialValue: audioToolTimeField(draft.section.end))
        _category = State(initialValue: draft.section.category)
        _detail = State(initialValue: draft.section.detail)
        _override = State(initialValue: draft.section.override)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Content Warning").font(.headline)
            HStack {
                Text("Start")
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("End")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            Picker("Category", selection: $category) {
                ForEach(ContentWarningCategory.allCases) { value in
                    Text(value.title).tag(value)
                }
            }
            Picker("Playback", selection: $override) {
                Text("Use Category Setting").tag(ContentWarningAction?.none)
                ForEach(ContentWarningAction.allCases) { value in
                    Text(value.title).tag(Optional(value))
                }
            }
            Text("Description")
            TextEditor(text: $detail).frame(height: 100).border(Color.secondary.opacity(0.3))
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
            var section = draft.section
            section.start = try audioToolEditedTime(start, original: draft.section.start)
            section.end = try audioToolEditedTime(end, original: draft.section.end)
            section.category = category
            section.detail = detail
            section.override = override
            let value = section
            if model.edit(draft.projectID, { try $0.save(value) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the content warning"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
