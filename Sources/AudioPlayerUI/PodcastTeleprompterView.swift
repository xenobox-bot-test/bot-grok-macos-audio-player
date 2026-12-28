import SwiftUI
import AudioPlayerCore

public typealias PodcastTeleprompterModel = AudioProjectModel<PodcastTeleprompterProject>

struct PodcastTeleprompterView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastTeleprompterModel
    let close: () -> Void

    @State private var pageDraft: TeleprompterDraft?
    @State private var scriptProject: TeleprompterProjectDraft?
    @State private var deletion: TeleprompterDraft?

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Teleprompter",
            introduction: "Prepare a reading script for hosts, check its pace against the episode, and record rehearsals.",
            close: close,
            make: { try PodcastTeleprompterProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
            }
            Divider()
            displayControls(project)
            TeleprompterDisplay(model: model, project: project)
            Divider()
            pageList(project)
            Divider()
            summary(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project,
                canExportText: !project.pages.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $pageDraft) { value in
            TeleprompterPageEditor(draft: value, model: model, close: { pageDraft = nil })
        }
        .sheet(item: $scriptProject) { value in
            TeleprompterScriptEditor(projectID: value.id, model: model, close: { scriptProject = nil })
        }
        .confirmationDialog("Delete this teleprompter page?", isPresented: Binding<Bool>(
            get: { deletion != nil },
            set: { if !$0 { deletion = nil } }
        ), presenting: deletion) { value in
            Button("Delete Page", role: .destructive) {
                _ = model.edit(value.projectID) { try $0.remove(value.page.id) }
                deletion = nil
            }
            Button("Cancel", role: .cancel) { deletion = nil }
        } message: { _ in
            Text("The page and its rehearsal history will be deleted.")
        }
    }

    private func displayControls(_ project: PodcastTeleprompterProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Stepper("Reading speed: \(project.wordsPerMinute) words per minute", value: Binding<Int>(
                    get: { project.wordsPerMinute },
                    set: { speed in _ = model.edit(project.id) { try $0.setReadingSpeed(speed) } }
                ), in: 60...300, step: 10)
                Spacer()
                Stepper("Text size: \(project.fontSize)", value: Binding<Int>(
                    get: { project.fontSize },
                    set: { size in
                        _ = model.edit(project.id) { next in
                            let current = next
                            try next.setDisplay(fontSize: size, mirrored: current.mirrored, followsPlayback: current.followsPlayback)
                        }
                    }
                ), in: 16...72, step: 2)
            }
            HStack {
                Toggle("Follow playback", isOn: Binding<Bool>(
                    get: { project.followsPlayback },
                    set: { follow in
                        _ = model.edit(project.id) { next in
                            let current = next
                            try next.setDisplay(fontSize: current.fontSize, mirrored: current.mirrored, followsPlayback: follow)
                        }
                    }
                ))
                Toggle("Mirror text", isOn: Binding<Bool>(
                    get: { project.mirrored },
                    set: { mirror in
                        _ = model.edit(project.id) { next in
                            let current = next
                            try next.setDisplay(fontSize: current.fontSize, mirrored: mirror, followsPlayback: current.followsPlayback)
                        }
                    }
                ))
                Spacer()
                Button("Retime Script") {
                    _ = model.edit(project.id) { try $0.retime() }
                }
                .disabled(project.pages.isEmpty)
                .help("Place pages one after another using the current reading speed")
            }
        }
    }

    private func pageList(_ project: PodcastTeleprompterProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Script Pages").font(.headline)
                Spacer()
                Button("Add Page") {
                    let start = min(project.pages.last?.end ?? 0, max(0, project.audio.end - 0.1))
                    pageDraft = TeleprompterDraft(
                        projectID: project.id,
                        page: PodcastTeleprompterPage(start: start, end: min(project.audio.end, start + 10))
                    )
                }
                .disabled(project.pages.count >= 200)
                Button("Paste Script…") {
                    scriptProject = TeleprompterProjectDraft(id: project.id)
                }
                .disabled(project.pages.count >= 200)
            }
            if project.pages.isEmpty {
                Text("Add a page or paste a script. Blank lines separate pasted paragraphs into pages.")
                    .foregroundColor(.secondary)
            }
            ForEach(project.pages) { page in
                pageRow(project, page)
            }
        }
    }

    private func pageRow(_ project: PodcastTeleprompterProject, _ page: PodcastTeleprompterPage) -> some View {
        let pace = project.pace(page)
        let isLast = project.pages.last?.id == page.id
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(page.speaker).font(.headline)
                Text("\(AudioToolText.format(page.start)) to \(AudioToolText.format(page.end))")
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                Text(pace.rawValue)
                    .foregroundColor(pace == .comfortable ? Color.green : Color.orange)
            }
            Text(page.text).lineLimit(3)
            HStack {
                Text("\(page.words.count) words, estimated \(AudioToolText.format(project.estimatedDuration(page)))")
                if let average = page.averageRehearsal {
                    Text("Average rehearsal \(AudioToolText.format(average)) over \(page.rehearsals.count)")
                }
            }
            .font(.caption).foregroundColor(.secondary)
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(page.id) }) {
                        _ = model.play(project.id)
                    }
                }
                Button("Edit…") {
                    pageDraft = TeleprompterDraft(projectID: project.id, page: page)
                }
                Menu("Arrange") {
                    Button("Split in Half") {
                        _ = model.edit(project.id) { try $0.split(page.id, atWord: page.words.count / 2) }
                    }
                    .disabled(page.words.count < 2)
                    Button("Merge with Next") {
                        _ = model.edit(project.id) { try $0.mergeWithNext(page.id) }
                    }
                    .disabled(isLast)
                    Button("Swap with Next") {
                        _ = model.edit(project.id) { try $0.swapWithNext(page.id) }
                    }
                    .disabled(isLast)
                    Button("Clear Rehearsals") {
                        _ = model.edit(project.id) { try $0.clearRehearsals(page.id) }
                    }
                    .disabled(page.rehearsals.isEmpty)
                }
                .fixedSize()
                Spacer()
                Button("Delete", role: .destructive) {
                    deletion = TeleprompterDraft(projectID: project.id, page: page)
                }
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func summary(_ project: PodcastTeleprompterProject) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Script Summary").font(.headline)
                Spacer()
                Button("Export Script…") {
                    if let url = audioToolSavePanel(name: project.name, extension: "txt") {
                        _ = model.export(project.id, to: url) { Data($0.scriptText().utf8) }
                    }
                }
                .disabled(project.pages.isEmpty)
            }
            Text("\(project.totalWords) words across \(project.pages.count) pages")
            ForEach(project.speakerWords.keys.sorted(), id: \.self) { speaker in
                Text("\(speaker): \(project.speakerWords[speaker, default: 0]) words")
                    .foregroundColor(.secondary)
            }
        }
    }
}

private struct TeleprompterDisplay: View {
    @ObservedObject var model: PodcastTeleprompterModel
    let project: PodcastTeleprompterProject

    @State private var rehearsalStart: Date?
    @State private var rehearsalPageID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let page = project.displayedPage {
                HStack {
                    Text(page.speaker).font(.headline)
                    Spacer()
                    Text("Page \((project.pages.firstIndex(where: { $0.id == page.id }) ?? 0) + 1) of \(project.pages.count)")
                        .foregroundColor(.secondary)
                }
                if !page.direction.isEmpty {
                    Text(page.direction).italic().foregroundColor(.orange)
                }
                highlighted(page)
                    .font(.system(size: CGFloat(project.fontSize), weight: .medium))
                    .frame(maxWidth: .infinity, minHeight: 140, alignment: .topLeading)
                    .scaleEffect(x: project.mirrored ? -1 : 1, y: 1)
                HStack {
                    Button("Previous") {
                        _ = model.edit(project.id, undo: false) { try $0.move(by: -1) }
                    }
                    .disabled(project.pages.first?.id == page.id)
                    Button("Next") {
                        _ = model.edit(project.id, undo: false) { try $0.move(by: 1) }
                    }
                    .disabled(project.pages.last?.id == page.id)
                    Spacer()
                    if let started = rehearsalStart, let id = rehearsalPageID {
                        Button("Finish Rehearsal") {
                            let duration = max(0.1, Date().timeIntervalSince(started))
                            if model.edit(project.id, { try $0.recordRehearsal(id, duration: duration) }) {
                                rehearsalStart = nil
                                rehearsalPageID = nil
                            }
                        }
                        Button("Cancel Rehearsal") {
                            rehearsalStart = nil
                            rehearsalPageID = nil
                        }
                    } else {
                        Button("Start Rehearsal") {
                            rehearsalPageID = page.id
                            rehearsalStart = Date()
                        }
                    }
                }
            } else {
                Text("The teleprompter will show your script here.").foregroundColor(.secondary)
            }
        }
        .padding(12)
        .background(Color.secondary.opacity(0.12))
        .cornerRadius(8)
        .onChange(of: project.id) { _ in
            rehearsalStart = nil
            rehearsalPageID = nil
        }
    }

    private func highlighted(_ page: PodcastTeleprompterPage) -> Text {
        let words = page.words
        guard let index = project.highlightedWord(page), words.indices.contains(index) else {
            return Text(page.text)
        }
        let before = words[..<index].joined(separator: " ")
        let after = words[(index + 1)...].joined(separator: " ")
        return Text(before.isEmpty ? "" : before + " ")
            + Text(words[index]).foregroundColor(.accentColor).bold()
            + Text(after.isEmpty ? "" : " " + after)
    }
}

private struct TeleprompterDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let page: PodcastTeleprompterPage
}

private struct TeleprompterProjectDraft: Identifiable {
    let id: UUID
}

private struct TeleprompterPageEditor: View {
    let draft: TeleprompterDraft
    @ObservedObject var model: PodcastTeleprompterModel
    let close: () -> Void
    @State private var pageValue: PodcastTeleprompterPage
    @State private var startText: String
    @State private var endText: String
    @State private var splitText = ""
    @State private var failureText: String?

    init(draft: TeleprompterDraft, model: PodcastTeleprompterModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _pageValue = State(initialValue: draft.page)
        _startText = State(initialValue: String(draft.page.start))
        _endText = State(initialValue: String(draft.page.end))
    }

    private var existing: Bool {
        model.project(draft.projectID)?.pages.contains(where: { $0.id == draft.page.id }) == true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Teleprompter Page").font(.title2).bold()
            TextField("Speaker", text: $pageValue.speaker)
            TextEditor(text: $pageValue.text)
                .frame(height: 180)
                .border(Color.secondary.opacity(0.3))
            TextField("Direction, such as pause or speak softly", text: $pageValue.direction)
            HStack {
                TextField("Start", text: $startText)
                Text("to")
                TextField("End", text: $endText)
            }
            if existing {
                HStack {
                    TextField("Split before word number", text: $splitText)
                    Button("Split Saved Page") { splitPage() }
                }
            }
            if let failureText { Text(failureText).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { savePage() }.keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 520)
    }

    private func savePage() {
        do {
            var value = pageValue
            value.start = try AudioToolText.parse(startText)
            value.end = try AudioToolText.parse(endText)
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                failureText = model.errorText ?? "Could not save the page"
            }
        } catch {
            failureText = error.localizedDescription
        }
    }

    private func splitPage() {
        guard let number = Int(AudioToolText.clean(splitText)), number >= 2 else {
            failureText = "Enter the number of the word that starts the second page, beginning at 2"
            return
        }
        let id = draft.page.id
        if model.edit(draft.projectID, { try $0.split(id, atWord: number - 1) }) {
            close()
        } else {
            failureText = model.errorText ?? "Could not save the split"
        }
    }
}

private struct TeleprompterScriptEditor: View {
    let projectID: UUID
    @ObservedObject var model: PodcastTeleprompterModel
    let close: () -> Void
    @State private var speakerName = "Host"
    @State private var scriptValue = ""
    @State private var startText: String
    @State private var failureText: String?

    init(projectID: UUID, model: PodcastTeleprompterModel, close: @escaping () -> Void) {
        self.projectID = projectID
        self.model = model
        self.close = close
        let end = model.project(projectID)?.pages.last?.end ?? 0
        _startText = State(initialValue: String(end))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Paste Script").font(.title2).bold()
            Text("Separate pages with a blank line. Timing is calculated from the reading speed.")
                .foregroundColor(.secondary)
            TextField("Speaker", text: $speakerName)
            TextEditor(text: $scriptValue)
                .frame(height: 240)
                .border(Color.secondary.opacity(0.3))
            TextField("Start time", text: $startText)
            if let failureText { Text(failureText).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Add Pages") {
                    do {
                        let start = try AudioToolText.parse(startText)
                        let speaker = speakerName
                        let script = scriptValue
                        if model.edit(projectID, { try $0.importScript(script, speaker: speaker, from: start) }) {
                            close()
                        } else {
                            failureText = model.errorText ?? "Could not add the script"
                        }
                    } catch {
                        failureText = error.localizedDescription
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 540)
    }
}
