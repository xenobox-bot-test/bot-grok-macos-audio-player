import SwiftUI
import AudioPlayerCore

public typealias BilingualSubtitlesModel = AudioProjectModel<BilingualSubtitleProject>

struct BilingualSubtitlesLauncherButton: View {
    @ObservedObject var player: PlayerViewModel

    var body: some View {
        AudioProjectLauncherButton(
            player: player,
            model: player.bilingualSubtitles,
            title: "Bilingual Subtitles",
            systemImage: "captions.bubble",
            identifier: "openBilingualSubtitles"
        ) { close in
            BilingualSubtitlesView(player: player, model: player.bilingualSubtitles, close: close)
        }
    }
}

private struct BilingualSubtitleDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let line: BilingualSubtitleLine
}

private enum BilingualLineFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case untranslated = "Untranslated"
    case unreviewed = "Not Reviewed"

    var id: String { rawValue }
}

struct BilingualSubtitlesView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: BilingualSubtitlesModel
    let close: () -> Void

    @State private var draft: BilingualSubtitleDraft?
    @State private var filter = BilingualLineFilter.all
    @State private var query = ""
    @State private var repetitions = 2

    var body: some View {
        ListenerToolShell(
            player: player,
            model: model,
            title: "Bilingual Subtitles",
            introduction: "Pair an episode with subtitles in two languages, translate each line, and repeat lines while listening.",
            close: close,
            make: { try BilingualSubtitleProject(name: $0, track: $1) }
        ) { project in
            listening(project)
            Divider()
            lineList(project)
            Divider()
            BilingualSubtitleTools(model: model, project: project)
                .id(project.id)
        }
        .sheet(item: $draft) { value in
            BilingualSubtitleEditor(draft: value, model: model, close: { draft = nil })
        }
    }

    @ViewBuilder
    private func listening(_ project: BilingualSubtitleProject) -> some View {
        HStack {
            Text(project.audio.sourceTitle).font(.headline)
            Spacer()
            Text("\(project.translatedCount) of \(project.lines.count) translated, \(project.reviewedCount) reviewed")
                .foregroundColor(.secondary)
        }
        VStack(spacing: 8) {
            let displayed = project.displayedText
            if displayed.isEmpty {
                Text(project.pausedAfterID == nil ? "No subtitle at this position" : "Paused after a subtitle line")
                    .foregroundColor(.secondary)
                if let paused = project.lines.first(where: { $0.id == project.pausedAfterID }) {
                    if project.display != .translation || paused.translation.isEmpty {
                        Text(paused.original).font(.title3)
                    }
                    if project.display != .original && !paused.translation.isEmpty {
                        Text(paused.translation).font(.title3).foregroundColor(.secondary)
                    }
                }
            } else {
                ForEach(Array(displayed.enumerated()), id: \.offset) { index, text in
                    Text(text)
                        .font(index == 0 ? .title2 : .title3)
                        .foregroundColor(index == 0 ? .primary : .secondary)
                        .multilineTextAlignment(.center)
                        .textSelection(.enabled)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 100)
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(8)

        AudioProjectTransport(model: model, project: project)
        ListenerEpisodeControls(
            player: player, model: model, project: project,
            duration: project.audio.end, position: project.position,
            replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
        )
        HStack {
            Picker("Display", selection: Binding<BilingualDisplayMode>(
                get: { model.project(project.id)?.display ?? .both },
                set: { value in
                    _ = model.updateDisplayPreference { $0.display = value }
                }
            )) {
                Text("Both Languages").tag(BilingualDisplayMode.both)
                Text(project.originalLanguage).tag(BilingualDisplayMode.original)
                Text(project.translationLanguage).tag(BilingualDisplayMode.translation)
            }
            Picker("Playback", selection: Binding<BilingualPlaybackMode>(
                get: { model.project(project.id)?.mode ?? .continuous },
                set: { value in _ = model.edit(project.id) { $0.setMode(value) } }
            )) {
                ForEach(BilingualPlaybackMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
        }
        HStack {
            Stepper("Repeat selected line \(repetitions) times", value: $repetitions, in: 1...10)
            Spacer()
            if project.focusedID != nil {
                Button("Leave Line Practice") {
                    _ = model.edit(project.id, undo: false) {
                        let currentMode = $0.mode
                        $0.setMode(currentMode)
                    }
                }
            }
            Button("Start Over") { _ = model.edit(project.id) { $0.restart() } }
        }
    }

    @ViewBuilder
    private func lineList(_ project: BilingualSubtitleProject) -> some View {
        HStack {
            Picker("Show", selection: $filter) {
                ForEach(BilingualLineFilter.allCases) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            .frame(maxWidth: 220)
            TextField("Search both languages", text: $query)
                .textFieldStyle(.roundedBorder)
            Button("Add Line") {
                let start = min(project.position, max(0, project.audio.end - 0.1))
                let following = project.lines.first(where: { $0.start > start })?.start ?? project.audio.end
                let end = min(project.audio.end, following, start + 5)
                draft = BilingualSubtitleDraft(
                    projectID: project.id,
                    line: BilingualSubtitleLine(start: start, end: max(end, min(project.audio.end, start + 0.1)),
                                                original: "")
                )
            }
        }
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = project.lines.filter { line in
            let matchesFilter: Bool
            switch filter {
            case .all: matchesFilter = true
            case .untranslated: matchesFilter = line.translation.isEmpty
            case .unreviewed: matchesFilter = !line.reviewed
            }
            return matchesFilter && (search.isEmpty ||
                line.original.localizedCaseInsensitiveContains(search) ||
                line.translation.localizedCaseInsensitiveContains(search))
        }
        if visible.isEmpty {
            Text("No subtitle lines to show").foregroundColor(.secondary)
        }
        ForEach(visible) { line in
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("\(AudioToolText.format(line.start)) to \(AudioToolText.format(line.end))")
                        .monospacedDigit().bold()
                    if line.reviewed {
                        Label("Reviewed", systemImage: "checkmark.circle")
                            .foregroundColor(.green)
                    }
                    Spacer()
                    Button("Play Line") { playLine(line, project: project, count: 1) }
                    Button("Repeat") { playLine(line, project: project, count: repetitions) }
                    Button("Edit") {
                        draft = BilingualSubtitleDraft(projectID: project.id, line: line)
                    }
                    Menu("More") {
                        Button(line.reviewed ? "Mark as Not Reviewed" : "Mark as Reviewed") {
                            _ = model.edit(project.id) { try $0.setReviewed(line.id, reviewed: !line.reviewed) }
                        }
                        .disabled(line.translation.isEmpty)
                        Button("Split at Current Position") {
                            model.stop()
                            let time = model.project(project.id)?.position ?? project.position
                            _ = model.edit(project.id) { try $0.split(line.id, at: time) }
                        }
                        Button("Merge with Next Line") {
                            _ = model.edit(project.id) { try $0.mergeWithNext(line.id) }
                        }
                        .disabled(project.lines.last?.id == line.id)
                        Button("Delete Line", role: .destructive) {
                            _ = model.edit(project.id) { try $0.remove(line.id) }
                        }
                    }
                    .frame(width: 80)
                }
                Text("\(project.originalLanguage): \(line.original)").textSelection(.enabled)
                Text(line.translation.isEmpty
                     ? "\(project.translationLanguage): Not translated"
                     : "\(project.translationLanguage): \(line.translation)")
                    .foregroundColor(.secondary)
                    .textSelection(.enabled)
            }
            .padding(8)
            .background(project.currentLine?.id == line.id
                        ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06))
            .cornerRadius(6)
        }
    }

    private func playLine(_ line: BilingualSubtitleLine, project: BilingualSubtitleProject, count: Int) {
        if model.edit(project.id, undo: false, { try $0.focus(line.id, repetitions: count) }) {
            _ = model.play(project.id)
        }
    }
}

private struct BilingualSubtitleTools: View {
    @ObservedObject var model: BilingualSubtitlesModel
    let project: BilingualSubtitleProject
    @State private var originalLanguage: String
    @State private var translationLanguage: String
    @State private var overwriteTranslations = false
    @State private var shiftText = "0"

    init(model: BilingualSubtitlesModel, project: BilingualSubtitleProject) {
        self.model = model
        self.project = project
        _originalLanguage = State(initialValue: project.originalLanguage)
        _translationLanguage = State(initialValue: project.translationLanguage)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            GroupBox("Languages and Timing") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        TextField("Original language", text: $originalLanguage)
                            .textFieldStyle(.roundedBorder)
                        TextField("Translation language", text: $translationLanguage)
                            .textFieldStyle(.roundedBorder)
                        Button("Save Languages") {
                            let first = originalLanguage
                            let second = translationLanguage
                            _ = model.edit(project.id) { try $0.setLanguages(original: first, translation: second) }
                        }
                    }
                    HStack {
                        TextField("Offset in seconds", text: $shiftText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 150)
                        Button("Shift All Subtitles") {
                            guard let offset = Double(shiftText.trimmingCharacters(in: .whitespacesAndNewlines)),
                                  offset.isFinite else {
                                model.report(AudioToolError.invalid("Enter an offset in seconds, such as 2.5 or -2.5"))
                                return
                            }
                            _ = model.edit(project.id) { try $0.shift(by: offset) }
                        }
                        .disabled(project.lines.isEmpty)
                    }
                }
                .padding(4)
            }
            GroupBox("Import and Export") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Button("Import Original Subtitles…") { importFile(.original) }
                        Button("Import Translation…") { importFile(.translation) }
                            .disabled(project.lines.isEmpty)
                        Button("Import Bilingual JSON…") { importFile(.json) }
                    }
                    Toggle("Overwrite existing translations when importing a translation", isOn: $overwriteTranslations)
                    Text("Importing original subtitles or bilingual JSON replaces the current lines. You can undo the import.")
                        .font(.caption).foregroundColor(.secondary)
                    HStack {
                        Spacer()
                        ForEach(BilingualExportFormat.allCases) { format in
                            Button("Export \(format.rawValue.uppercased())…") {
                                if let url = audioToolSavePanel(name: project.name, extension: format.rawValue) {
                                    _ = model.export(project.id, to: url) { try $0.exportData(format) }
                                }
                            }
                        }
                    }
                    .disabled(project.lines.isEmpty)
                }
                .padding(4)
            }
        }
        .onChange(of: project.originalLanguage) { originalLanguage = $0 }
        .onChange(of: project.translationLanguage) { translationLanguage = $0 }
    }

    private enum ImportKind {
        case original
        case translation
        case json
    }

    private func importFile(_ kind: ImportKind) {
        let extensions = kind == .json ? ["json"] : ["srt", "vtt"]
        guard let url = audioProjectOpenPanel(extensions: extensions) else { return }
        do {
            let data = try readAudioToolImport(url)
            let overwrite = overwriteTranslations
            let format = TranscriptFormat.format(forFileExtension: url.pathExtension.lowercased())
            var count = 0
            let success = model.edit(project.id) { value in
                switch kind {
                case .json:
                    try value.importDocument(data)
                case .original:
                    guard let format else { throw AudioToolError.invalid("Choose an SRT or WebVTT file") }
                    try value.importOriginal(data, format: format)
                case .translation:
                    guard let format else { throw AudioToolError.invalid("Choose an SRT or WebVTT file") }
                    count = try value.importTranslation(data, format: format, overwrite: overwrite)
                }
            }
            if success {
                model.setStatus(kind == .translation ? "Updated \(count) translations" : "Imported subtitles")
            }
        } catch {
            model.report(AudioToolError.invalid("Could not import subtitles: \(error.localizedDescription)"))
        }
    }
}

private struct BilingualSubtitleEditor: View {
    let draft: BilingualSubtitleDraft
    @ObservedObject var model: BilingualSubtitlesModel
    let close: () -> Void
    @State private var start: String
    @State private var end: String
    @State private var original: String
    @State private var translation: String
    @State private var error: String?

    init(draft: BilingualSubtitleDraft, model: BilingualSubtitlesModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _start = State(initialValue: audioToolTimeField(draft.line.start))
        _end = State(initialValue: audioToolTimeField(draft.line.end))
        _original = State(initialValue: draft.line.original)
        _translation = State(initialValue: draft.line.translation)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Subtitle Line").font(.headline)
            HStack {
                Text("Start")
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("End")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            Text(model.project(draft.projectID)?.originalLanguage ?? "Original")
            TextEditor(text: $original).frame(height: 90).border(Color.secondary.opacity(0.3))
            Text(model.project(draft.projectID)?.translationLanguage ?? "Translation")
            TextEditor(text: $translation).frame(height: 90).border(Color.secondary.opacity(0.3))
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
        .frame(width: 540)
    }

    private func save() {
        do {
            var line = draft.line
            line.start = try audioToolEditedTime(start, original: draft.line.start)
            line.end = try audioToolEditedTime(end, original: draft.line.end)
            line.original = original
            line.translation = translation
            let value = line
            if model.edit(draft.projectID, { try $0.save(value) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the subtitle line"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
