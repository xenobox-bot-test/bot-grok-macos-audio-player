import SwiftUI
import AudioPlayerCore

public typealias ExpiringAudioModel = AudioProjectModel<ExpiringAudioProject>

private struct ExpiringAudioDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let section: ExpiringAudioSection
}

private enum ExpiringAudioFilter: String, CaseIterable, Identifiable {
    case all = "All Sections"
    case current = "Current"
    case expired = "Expired"

    var id: String { rawValue }
}

struct ExpiringAudioView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: ExpiringAudioModel
    let close: () -> Void

    @State private var draft: ExpiringAudioDraft?
    @State private var filter = ExpiringAudioFilter.all
    @State private var replaceOnImport = false

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Time-Sensitive Audio",
            introduction: "Mark news, promotions, and event announcements with expiration dates. Skip outdated sections or review them later.",
            close: close,
            make: { try ExpiringAudioProject(name: $0, track: $1) }
        ) { project in
            playback(project)
            Divider()
            sectionList(project)
            Divider()
            transfer(project)
        }
        .sheet(item: $draft) { value in
            ExpiringAudioEditor(draft: value, model: model, close: { draft = nil })
        }
    }

    @ViewBuilder
    private func playback(_ project: ExpiringAudioProject) -> some View {
        HStack {
            Text(project.audio.sourceTitle).font(.headline)
            Spacer()
            Text("\(project.expiredSections().count) of \(project.sections.count) sections expired")
                .foregroundColor(.secondary)
        }
        Picker("Playback", selection: Binding<ExpiringAudioMode>(
            get: { model.project(project.id)?.mode ?? .skipExpired },
            set: { mode in _ = model.edit(project.id) { try $0.setMode(mode) } }
        )) {
            ForEach(ExpiringAudioMode.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .pickerStyle(.segmented)

        Text("Listening time \(AudioToolText.format(project.playbackDuration)). Omitted audio \(AudioToolText.format(project.omittedDuration)).")
            .foregroundColor(.secondary)
        if project.playbackSegments.isEmpty {
            Label("No audio matches this playback mode", systemImage: "exclamationmark.circle")
                .foregroundColor(.orange)
        }
        if project.needsExpirationRefresh() {
            HStack {
                Label("Some sections have changed expiration status", systemImage: "clock.badge.exclamationmark")
                Spacer()
                Button("Update Expiration Status") {
                    _ = model.edit(project.id) { try $0.refresh() }
                }
            }
        }
        AudioProjectTransport(model: model, project: project)
        ListenerEpisodeControls(
            player: player, model: model, project: project,
            duration: project.audio.end, position: project.position,
            replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
        )
        HStack {
            Button("Start Over") {
                _ = model.edit(project.id) { $0.restart() }
            }
            Spacer()
            let upcoming = project.upcomingSections()
            if !upcoming.isEmpty {
                Text("\(upcoming.count) sections expire within 7 days")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }

    private func visibleSections(_ project: ExpiringAudioProject) -> [ExpiringAudioSection] {
        let now = Date()
        switch filter {
        case .all: return project.sections
        case .current: return project.sections.filter { !$0.isExpired(at: now) }
        case .expired: return project.sections.filter { $0.isExpired(at: now) }
        }
    }

    @ViewBuilder
    private func sectionList(_ project: ExpiringAudioProject) -> some View {
        HStack {
            Text("Sections").font(.headline)
            Picker("Show", selection: $filter) {
                ForEach(ExpiringAudioFilter.allCases) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            .frame(maxWidth: 260)
            Spacer()
            Button("Add Section") {
                let start = project.position < project.audio.end - 0.1 ? project.position : project.audio.start
                draft = ExpiringAudioDraft(
                    projectID: project.id,
                    section: ExpiringAudioSection(
                        title: "", start: start, end: min(project.audio.end, start + 30),
                        expiresAt: Date().addingTimeInterval(7 * 86_400)
                    )
                )
            }
        }
        let visible = visibleSections(project)
        if visible.isEmpty {
            Text(project.sections.isEmpty ? "No time-sensitive sections. Add a section to give it an expiration date." : "No sections match this filter.")
                .foregroundColor(.secondary)
        }
        ForEach(visible) { section in
            sectionRow(section, project: project)
        }
    }

    private func sectionRow(_ section: ExpiringAudioSection, project: ExpiringAudioProject) -> some View {
        let expired = section.isExpired(at: Date())
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(section.title).bold()
                Text(section.category.title).foregroundColor(.secondary)
                Spacer()
                Label(expired ? "Expired" : "Current",
                      systemImage: expired ? "clock.badge.xmark" : "checkmark.circle")
                    .foregroundColor(expired ? .orange : .secondary)
            }
            HStack {
                Text("\(AudioToolText.format(section.start)) to \(AudioToolText.format(section.end))")
                    .monospacedDigit()
                Text("Expires \(section.expiresAt.formatted(date: .abbreviated, time: .shortened))")
                    .foregroundColor(.secondary)
                if section.keepListening {
                    Text("Kept after expiration").foregroundColor(.secondary)
                }
            }
            .font(.caption)
            if !section.note.isEmpty {
                Text(section.note).textSelection(.enabled)
            }
            HStack {
                Button("Play Section") {
                    if model.edit(project.id, undo: false, {
                        try $0.refresh()
                        try $0.select(section.id)
                    }) {
                        _ = model.play(project.id)
                    }
                }
                Button("Edit…") {
                    draft = ExpiringAudioDraft(projectID: project.id, section: section)
                }
                Button("Extend 7 Days") {
                    _ = model.edit(project.id) { try $0.extend(section.id, days: 7) }
                }
                Button(section.keepListening ? "Skip When Expired" : "Keep After Expiration") {
                    var value = section
                    value.keepListening.toggle()
                    _ = model.edit(project.id) { try $0.save(value) }
                }
                Spacer()
                Button("Delete", role: .destructive) {
                    _ = model.edit(project.id) { try $0.remove(section.id) }
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func transfer(_ project: ExpiringAudioProject) -> some View {
        GroupBox("Import and Export") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Toggle("Replace existing sections when importing", isOn: $replaceOnImport)
                    Spacer()
                    Button("Import JSON…") {
                        guard let url = audioProjectOpenPanel(extensions: ["json"]) else { return }
                        do {
                            let data = try readAudioToolImport(url)
                            applyImport(data, to: project.id, replacing: replaceOnImport)
                        } catch {
                            model.report(error)
                        }
                    }
                }
                HStack {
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
                    .disabled(project.sections.isEmpty)
                }
            }
            .padding(4)
        }
    }

    private func applyImport(_ data: Data, to id: UUID, replacing: Bool) {
        if model.edit(id, { try $0.importDocument(data, replacing: replacing) }) {
            model.setStatus("Imported time-sensitive sections")
        }
    }
}

private struct ExpiringAudioEditor: View {
    let draft: ExpiringAudioDraft
    @ObservedObject var model: ExpiringAudioModel
    let close: () -> Void

    @State private var section: ExpiringAudioSection
    @State private var start: String
    @State private var end: String
    @State private var error: String?

    init(draft: ExpiringAudioDraft, model: ExpiringAudioModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _section = State(initialValue: draft.section)
        _start = State(initialValue: String(draft.section.start))
        _end = State(initialValue: String(draft.section.end))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Time-Sensitive Section").font(.title2).bold()
            TextField("Title", text: $section.title).textFieldStyle(.roundedBorder)
            Picker("Category", selection: $section.category) {
                ForEach(ExpiringAudioCategory.allCases) { category in
                    Text(category.title).tag(category)
                }
            }
            HStack {
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("to")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            Text("Enter seconds, minutes:seconds, or hours:minutes:seconds.")
                .font(.caption).foregroundColor(.secondary)
            DatePicker("Expires", selection: $section.expiresAt, displayedComponents: [.date, .hourAndMinute])
            Toggle("Keep listening after this section expires", isOn: $section.keepListening)
            Text("Note")
            TextEditor(text: $section.note)
                .frame(minHeight: 100)
                .border(Color.secondary.opacity(0.3))
            if let error {
                Text(error).foregroundColor(.red)
            }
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
            var value = section
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            if model.edit(draft.projectID, { try $0.save(value) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the section"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
