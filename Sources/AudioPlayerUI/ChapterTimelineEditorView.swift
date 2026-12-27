import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

struct ChapterTimelineEditorMonitoring: ViewModifier {
    let player: PlayerViewModel

    func body(content: Content) -> some View {
        content.onAppear {
            player.chapterPlaylists.timelineEditor.connect(player: player)
        }
    }
}

struct ChapterTimelineEditorLauncherButton: View {
    @ObservedObject var player: PlayerViewModel
    @State private var presented = false

    var body: some View {
        Button {
            player.chapterPlaylists.timelineEditor.connect(player: player)
            presented = true
        } label: {
            Label("Chapter Timeline", systemImage: "list.bullet.rectangle")
        }
        .help("Edit, import, and export episode chapters")
        .accessibilityIdentifier("openChapterTimelineEditor")
        .sheet(isPresented: $presented) {
            ChapterTimelineEditorView(player: player, model: player.chapterPlaylists.timelineEditor, close: { presented = false })
        }
    }
}

private enum ChapterTimelinePanel: String, CaseIterable, Identifiable {
    case edit = "Edit"
    case transfer = "Import and Export"
    case history = "History"
    var id: String { rawValue }
}

struct ChapterTimelineEditorView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: ChapterTimelineEditorModel
    let close: () -> Void

    @State private var panel: ChapterTimelinePanel = .edit
    @State private var confirmingRecovery = false
    @State private var confirmingDiscard = false
    @State private var confirmingRestore = false
    @State private var confirmingOverwrite = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Chapter Timeline").font(.title2.weight(.semibold))
                Spacer()
                Button("Undo") { model.undo() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!model.canUndo)
                Button("Redo") { model.redo() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(!model.canRedo)
                Button("Done", action: close).keyboardShortcut(.cancelAction)
            }
            messages
            HStack {
                Picker("Episode", selection: Binding<UUID?>(
                    get: { model.trackID },
                    set: { if let id = $0 { model.selectTrack(id) } }
                )) {
                    if model.trackID == nil {
                        Text("Choose an Episode").tag(UUID?.none)
                    }
                    ForEach(model.tracks) { track in
                        Text(player.displayTitle(for: track)).tag(Optional(track.id))
                    }
                }
                .frame(maxWidth: 440)
                if let current = player.currentTrack, model.tracks.contains(where: { $0.id == current.id }) {
                    Button("Current Episode") { model.selectTrack(current.id) }
                        .disabled(model.trackID == current.id)
                }
                Spacer()
                Picker("Panel", selection: $panel) {
                    ForEach(ChapterTimelinePanel.allCases) { value in
                        Text(value.rawValue).tag(value)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 300)
            }
            if model.track != nil {
                timeline
                Group {
                    switch panel {
                    case .edit:
                        ChapterTimelineEditingPanel(player: player, model: model)
                            .id(model.trackID)
                    case .transfer:
                        ChapterTimelineTransferPanel(model: model)
                            .id(model.trackID)
                    case .history:
                        history
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                footer
            } else {
                Text(model.tracks.isEmpty ? "Add an episode to your library to create chapters." : "Choose an episode to edit its chapters.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(16)
        .frame(minWidth: 820, idealWidth: 980, minHeight: 580, idealHeight: 720)
        .onAppear {
            model.connect(player: player)
            if model.track == nil || model.tracks.allSatisfy({ $0.id != model.trackID }) {
                let available = model.tracks
                if let current = player.currentTrack, available.contains(where: { $0.id == current.id }) {
                    model.selectTrack(current.id)
                } else if let first = available.first {
                    model.selectTrack(first.id)
                }
            }
        }
        .task {
            await player.chapterPlaylists.loadEmbeddedChapters(player: player)
        }
        .confirmationDialog("Reset unreadable chapter timelines?", isPresented: $confirmingRecovery, titleVisibility: .visible) {
            Button("Back Up and Reset", role: .destructive) { model.recoverUnreadableData() }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Discard this chapter draft?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
            Button("Discard Draft", role: .destructive) { model.discardDraft() }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Restore the original chapters?", isPresented: $confirmingRestore, titleVisibility: .visible) {
            Button("Restore Original", role: .destructive) { model.restoreOriginal() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The current draft will be discarded. The applied chapters will remain in History.")
        }
        .confirmationDialog("Apply over the changed chapters?", isPresented: $confirmingOverwrite, titleVisibility: .visible) {
            Button("Apply Draft", role: .destructive) { model.apply(overwriteConflict: true) }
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
                    if model.hasUnsavedDraft {
                        Button("Retry Saving") { model.retrySavingDraft() }
                    }
                    Button("Dismiss") { model.dismissError() }
                }
            }
        } else if let status = model.statusText {
            Text(status).font(.caption).foregroundStyle(.secondary)
        }
        if model.hasUnsavedDraft && model.errorText == nil {
            HStack {
                Text("Some draft changes have not been saved.").foregroundStyle(.orange)
                Button("Retry Saving") { model.retrySavingDraft() }
            }
        }
        if model.hasConflict {
            Text("The episode's chapters changed elsewhere while this draft was open.")
                .foregroundStyle(.orange)
        }
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.12))
                    ForEach(Array(model.chapters.enumerated()), id: \.element.id) { index, chapter in
                        let duration = max(model.duration, 0.001)
                        let start = min(max(0, chapter.startTime), duration)
                        let end = min(max(start, ChapterTimelineEditor.end(of: chapter.id, in: model.chapters, duration: duration)), duration)
                        Button {
                            if model.selection.contains(chapter.id) {
                                model.selection.remove(chapter.id)
                            } else {
                                model.selection = [chapter.id]
                            }
                        } label: {
                            Text(chapter.title)
                                .font(.caption2)
                                .lineLimit(1)
                                .padding(.horizontal, 3)
                                .frame(width: max(1, geometry.size.width * CGFloat((end - start) / duration)), height: 34, alignment: .leading)
                                .background(model.selection.contains(chapter.id) ? Color.accentColor.opacity(0.55) : Color.accentColor.opacity(index % 2 == 0 ? 0.18 : 0.30))
                                .clipped()
                        }
                        .buttonStyle(.plain)
                        .help("\(chapter.title), \(PracticeTime.format(chapter.startTime))")
                        .offset(x: geometry.size.width * CGFloat(start / duration))
                    }
                    if player.currentTrack?.id == model.trackID, model.duration > 0, player.currentTime.isFinite {
                        Rectangle()
                            .fill(Color.red)
                            .frame(width: 2, height: 34)
                            .offset(x: geometry.size.width * CGFloat(min(1, max(0, player.currentTime / model.duration))))
                            .allowsHitTesting(false)
                    }
                }
            }
            .frame(height: 34)
            HStack {
                Text("0:00.000")
                Spacer()
                Text("\(model.chapters.count) chapters")
                Spacer()
                Text(PracticeTime.format(model.duration))
            }
            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
    }

    private var footer: some View {
        HStack {
            Text(model.hasDraft ? "Unapplied draft" : (model.isCustomized ? "Using edited chapters" : "Using original chapters"))
                .foregroundStyle(.secondary)
            if !model.issues.isEmpty {
                Menu {
                    ForEach(model.issues) { issue in
                        Button(issue.message) {
                            if let id = issue.chapterID { model.selection = [id] }
                        }
                    }
                } label: {
                    Label("\(model.issues.count) problems", systemImage: "exclamationmark.triangle")
                }
                .fixedSize()
                Button("Repair") { model.repair() }
                    .help("Remove chapters outside the episode and chapters that start too close together")
            }
            Spacer()
            if model.isCustomized {
                Button("Restore Original") { confirmingRestore = true }
            }
            Button("Discard Draft") { confirmingDiscard = true }
                .disabled(!model.hasDraft)
            Button("Apply to Episode") {
                if model.hasConflict {
                    confirmingOverwrite = true
                } else {
                    model.apply()
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.hasDraft || !model.issues.isEmpty || model.loadFailed)
        }
    }

    private var history: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if model.versions.isEmpty {
                    Text("Previous chapters appear here after you apply changes.").foregroundStyle(.secondary)
                }
                ForEach(model.versions) { version in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(version.date.formatted(date: .abbreviated, time: .standard))
                            Text(version.chapters.isEmpty ? "No chapters" : version.chapters.map { $0.title }.joined(separator: ", "))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer()
                        Button("Load into Draft") {
                            if model.restoreVersion(version.id) { panel = .edit }
                        }
                    }
                    Divider()
                }
            }
        }
    }
}

private struct ChapterTimelineEditingPanel: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: ChapterTimelineEditorModel

    @State private var newTitle = ""
    @State private var newTime = "0:00"
    @State private var editTitle = ""
    @State private var editTime = ""
    @State private var splitTime = ""
    @State private var splitTitle = ""
    @State private var shiftText = "1"
    @State private var intervalText = "5:00"
    @State private var findText = ""
    @State private var replacement = ""
    @State private var mergeTitle = ""

    private var selected: Chapter? {
        guard model.selection.count == 1, let id = model.selection.first else { return nil }
        return model.chapters.first { $0.id == id }
    }

    private var currentPosition: TimeInterval? {
        guard player.currentTrack?.id == model.trackID, player.currentTime.isFinite else { return nil }
        return player.currentTime
    }

    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField("New chapter title", text: $newTitle).textFieldStyle(.roundedBorder)
                    TextField("Start", text: $newTime).textFieldStyle(.roundedBorder).frame(width: 105)
                    Button("Now") {
                        if let currentPosition { newTime = PracticeTime.format(currentPosition) }
                    }
                    .disabled(currentPosition == nil)
                    Button("Add") {
                        perform {
                            if model.add(title: newTitle, at: try PracticeTime.parse(newTime)) {
                                newTitle = ""
                            }
                        }
                    }
                }
                HStack {
                    Button("Select All") { model.selection = Set(model.chapters.map { $0.id }) }
                    Button("Select None") { model.selection = [] }
                    Spacer()
                    Text("\(model.selection.count) selected").foregroundStyle(.secondary)
                }
                .controlSize(.small)
                ScrollView {
                    LazyVStack(spacing: 3) {
                        if model.chapters.isEmpty {
                            Text("This episode has no chapters. Add one, divide the episode, or import chapters.")
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 20)
                        }
                        ForEach(model.chapters) { chapter in
                            HStack {
                                Toggle("", isOn: Binding(
                                    get: { model.selection.contains(chapter.id) },
                                    set: { enabled in
                                        if enabled { model.selection.insert(chapter.id) }
                                        else { model.selection.remove(chapter.id) }
                                    }
                                ))
                                .toggleStyle(.checkbox)
                                .labelsHidden()
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(chapter.title).lineLimit(1)
                                    Text("\(PracticeTime.format(chapter.startTime)) – \(PracticeTime.format(ChapterTimelineEditor.end(of: chapter.id, in: model.chapters, duration: model.duration)))")
                                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button {
                                    model.play(chapter.id)
                                } label: {
                                    Image(systemName: "play.fill")
                                }
                                .buttonStyle(.borderless)
                                .help("Play this chapter")
                            }
                            .padding(6)
                            .background(model.selection.contains(chapter.id) ? Color.accentColor.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                            .contentShape(Rectangle())
                            .onTapGesture { model.selection = [chapter.id] }
                        }
                    }
                }
            }
            .padding(.trailing, 8)
            .frame(minWidth: 400, maxWidth: .infinity)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let chapter = selected {
                        Text("Selected Chapter").font(.headline)
                        TextField("Title", text: $editTitle).textFieldStyle(.roundedBorder)
                        HStack {
                            TextField("Start", text: $editTime).textFieldStyle(.roundedBorder)
                            Button("Save Chapter") {
                                perform {
                                    let time = editTime == PracticeTime.format(chapter.startTime) ? chapter.startTime : try PracticeTime.parse(editTime)
                                    model.update(chapter.id, title: editTitle, time: time)
                                }
                            }
                        }
                        Divider()
                        Text("Split Chapter").font(.headline)
                        HStack {
                            TextField("Split time", text: $splitTime).textFieldStyle(.roundedBorder)
                            Button("Now") {
                                if let currentPosition { splitTime = PracticeTime.format(currentPosition) }
                            }
                            .disabled(currentPosition == nil)
                        }
                        HStack {
                            TextField("New part title", text: $splitTitle).textFieldStyle(.roundedBorder)
                            Button("Split") {
                                perform {
                                    if model.split(chapter.id, at: try PracticeTime.parse(splitTime), title: splitTitle) {
                                        splitTitle = ""
                                    }
                                }
                            }
                        }
                        Divider()
                    }
                    if model.selection.count > 1 {
                        HStack {
                            TextField("Merged title (optional)", text: $mergeTitle).textFieldStyle(.roundedBorder)
                            Button("Merge") {
                                if model.mergeSelection(title: mergeTitle) { mergeTitle = "" }
                            }
                        }
                    }
                    if !model.selection.isEmpty {
                        Button("Delete Selected Chapters", role: .destructive) { model.deleteSelection() }
                        Divider()
                    }
                    Text(model.selection.isEmpty ? "All Chapters" : "Selected Chapters").font(.headline)
                    HStack {
                        TextField("Seconds", text: $shiftText).textFieldStyle(.roundedBorder).frame(width: 90)
                        Button("Move Earlier") { shift(-1) }
                        Button("Move Later") { shift(1) }
                    }
                    TextField("Find in titles", text: $findText).textFieldStyle(.roundedBorder)
                    HStack {
                        TextField("Replace with", text: $replacement).textFieldStyle(.roundedBorder)
                        Button("Replace") { model.replaceTitles(find: findText, replacement: replacement) }
                            .disabled(findText.isEmpty)
                    }
                    Button("Number Titles") { model.numberTitles() }
                    Divider()
                    Text("Replace Entire Timeline").font(.headline)
                    HStack {
                        TextField("Chapter length", text: $intervalText).textFieldStyle(.roundedBorder)
                        Button("Divide Episode") {
                            perform { model.divide(every: try PracticeTime.parse(intervalText), prefix: "Chapter") }
                        }
                    }
                    Button("Clear All Chapters", role: .destructive) { model.clear() }
                        .disabled(model.chapters.isEmpty)
                }
                .padding(.leading, 12)
            }
            .frame(minWidth: 320, idealWidth: 360)
        }
        .disabled(model.loadFailed)
        .onAppear { loadSelection() }
        .onChange(of: model.selection) { _ in loadSelection() }
        .onChange(of: model.chapters) { _ in loadSelection() }
    }

    private func loadSelection() {
        guard let chapter = selected else {
            editTitle = ""
            editTime = ""
            splitTime = ""
            return
        }
        editTitle = chapter.title
        editTime = PracticeTime.format(chapter.startTime)
        let end = ChapterTimelineEditor.end(of: chapter.id, in: model.chapters, duration: model.duration)
        splitTime = PracticeTime.format((chapter.startTime + end) / 2)
    }

    private func shift(_ direction: Double) {
        perform {
            let value = try PracticeTime.parse(shiftText)
            model.shift(by: direction * value)
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            model.report(error)
        }
    }
}

private struct ChapterTimelineTransferPanel: View {
    @ObservedObject var model: ChapterTimelineEditorModel
    @State private var text = ""
    @State private var format: ChapterTimelineFormat?
    @State private var mode: ChapterTimelineImportMode = .replace
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("Import Format", selection: $format) {
                    Text("Detect Automatically").tag(ChapterTimelineFormat?.none)
                    ForEach(ChapterTimelineFormat.allCases) { value in
                        Text(value.title).tag(Optional(value))
                    }
                }
                Picker("Mode", selection: $mode) {
                    ForEach(ChapterTimelineImportMode.allCases) { value in
                        Text(value.title).tag(value)
                    }
                }
            }
            Text("Paste chapter data or open a file. Text timestamps use one chapter per line, such as 01:30 Interview.")
                .font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $text)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 120)
                .border(Color.secondary.opacity(0.25))
            HStack {
                Button("Open File…") { openFile() }
                Button("Paste") {
                    if let value = NSPasteboard.general.string(forType: .string) {
                        text = value
                    }
                }
                Spacer()
                if model.importPreview != nil {
                    Button("Cancel Preview") { model.cancelImport() }
                }
                Button("Preview Import") {
                    model.previewImport(text, format: format, mode: mode)
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.loadFailed)
                Button("Import into Draft") {
                    if model.acceptImport() { text = "" }
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.importPreview == nil || model.loadFailed)
            }
            if let preview = model.importPreview {
                Text("\(preview.format.title): \(preview.imported.count) imported chapters, \(preview.before.count) current chapters, \(preview.result.count) after import")
                    .font(.caption)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(preview.result) { chapter in
                            Text("\(PracticeTime.format(chapter.startTime))   \(chapter.title)")
                                .font(.caption).monospacedDigit()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 130)
            }
            Divider()
            HStack {
                Picker("Export Format", selection: Binding(
                    get: { model.state.exportFormat },
                    set: { model.setExportFormat($0); copied = false }
                )) {
                    ForEach(ChapterTimelineFormat.allCases) { value in
                        Text(value.title).tag(value)
                    }
                }
                .frame(maxWidth: 360)
                Spacer()
                Button(copied ? "Copied" : "Copy Chapters") {
                    if let value = model.exportedText() {
                        NSPasteboard.general.clearContents()
                        copied = NSPasteboard.general.setString(value, forType: .string)
                    }
                }
                .disabled(model.chapters.isEmpty)
                Button("Export File…") { saveFile() }
                    .disabled(model.chapters.isEmpty)
            }
        }
        .onChange(of: text) { _ in model.cancelImport() }
        .onChange(of: format) { _ in model.cancelImport() }
        .onChange(of: mode) { _ in model.cancelImport() }
    }

    private func openFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, .xml, .plainText, .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url, let value = model.readImportFile(url) {
            text = value
        }
    }

    private func saveFile() {
        let format = model.state.exportFormat
        let panel = NSSavePanel()
        if let type = UTType(filenameExtension: format.fileExtension) {
            panel.allowedContentTypes = [type]
        }
        let name = model.track?.title ?? "Episode"
        let safe = name.components(separatedBy: CharacterSet(charactersIn: "/:")).joined(separator: "-")
        panel.nameFieldStringValue = "\(safe) Chapters.\(format.fileExtension)"
        if panel.runModal() == .OK, let url = panel.url {
            model.export(to: url, format: format)
        }
    }
}
