import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

struct AudioSnippetStudioLauncherButton: View {
    @ObservedObject var player: PlayerViewModel
    @State private var presented = false

    var body: some View {
        Button {
            player.chapterPlaylists.snippets.connect(player: player)
            presented = true
        } label: {
            Label("Clip Studio", systemImage: "waveform.badge.plus")
        }
        .help("Create, listen to, and export short audio clips")
        .accessibilityIdentifier("openAudioSnippetStudio")
        .sheet(isPresented: $presented) {
            AudioSnippetStudioView(
                player: player,
                model: player.chapterPlaylists.snippets,
                close: {
                    if player.chapterPlaylists.snippets.keepDraft() {
                        player.chapterPlaylists.snippets.stopPreview()
                        presented = false
                    }
                }
            )
        }
    }
}

struct AudioSnippetStudioView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: AudioSnippetStudioModel
    let close: () -> Void

    @State private var includeText = true
    @State private var presetName = ""
    @State private var showingPreset = false
    @State private var renamingTag: String?
    @State private var replacementTag = ""
    @State private var permanentDeletion: AudioSnippet?
    @State private var confirmingRecovery = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if let error = model.errorText {
                HStack(alignment: .top) {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                    Spacer()
                    Button("Dismiss") { model.dismissError() }
                }
            }
            if model.loadFailed {
                Button("Recover Unreadable Clip Library") { confirmingRecovery = true }
            }
            if model.isRendering {
                HStack {
                    ProgressView(value: model.progress)
                    Button("Cancel Extraction") { model.cancelRendering() }
                }
            }
            if let status = model.statusText {
                Text(status).font(.callout).foregroundStyle(.secondary)
            }
            HSplitView {
                library.frame(minWidth: 280, idealWidth: 320, maxWidth: 420)
                ScrollView {
                    Group {
                        if model.draft != nil {
                            editor
                        } else {
                            VStack(spacing: 12) {
                                Image(systemName: "waveform").font(.largeTitle)
                                Text("Create a clip of 10 seconds to 3 minutes from an episode or chapter.")
                                    .multilineTextAlignment(.center)
                                Button("New Clip") { model.newClip() }
                                    .disabled(model.tracks.isEmpty || model.loadFailed)
                            }
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(40)
                        }
                    }
                    .padding(.leading, 12)
                }
                .frame(minWidth: 460)
            }
            if model.previewID != nil {
                Divider()
                previewBar
            }
        }
        .padding(18)
        .frame(minWidth: 840, minHeight: 620)
        .interactiveDismissDisabled(model.isRendering)
        .onDisappear { model.stopPreview() }
        .alert("Save Processing Preset", isPresented: $showingPreset) {
            TextField("Preset name", text: $presetName)
            Button("Cancel", role: .cancel) {}
            Button("Save") { model.savePreset(name: presetName) }
        }
        .alert(
            "Rename Tag",
            isPresented: Binding(get: { renamingTag != nil }, set: { if !$0 { renamingTag = nil } })
        ) {
            TextField("Tag", text: $replacementTag)
            Button("Cancel", role: .cancel) { renamingTag = nil }
            Button("Save") {
                if let tag = renamingTag { model.renameTag(tag, to: replacementTag) }
                renamingTag = nil
            }
        } message: {
            Text("Leave the tag empty to remove it from all clips.")
        }
        .alert(
            "Permanently delete this clip?",
            isPresented: Binding(get: { permanentDeletion != nil }, set: { if !$0 { permanentDeletion = nil } }),
            presenting: permanentDeletion
        ) { clip in
            Button("Cancel", role: .cancel) { permanentDeletion = nil }
            Button("Delete", role: .destructive) {
                model.deletePermanently(clip.id)
                permanentDeletion = nil
            }
        } message: { _ in
            Text("The extracted clip will be deleted. The original episode will not change.")
        }
        .alert("Recover the clip library?", isPresented: $confirmingRecovery) {
            Button("Cancel", role: .cancel) {}
            Button("Recover", role: .destructive) { model.recoverUnreadableClips() }
        } message: {
            Text("The unreadable file will be backed up and an empty clip library will be created.")
        }
    }

    private var header: some View {
        HStack {
            Text("Audio Clip Studio").font(.title2.weight(.semibold))
            Spacer()
            Menu("Default Format") {
                ForEach(SnippetFormat.allCases) { format in
                    Button {
                        model.setDefaultFormat(format)
                    } label: {
                        if model.state.defaultFormat == format {
                            Label(format.title, systemImage: "checkmark")
                        } else {
                            Text(format.title)
                        }
                    }
                }
            }
            .fixedSize()
            Button {
                if model.keepDraft() { model.newClip() }
            } label: {
                Label("New Clip", systemImage: "plus")
            }
            .disabled(model.isRendering || model.loadFailed)
            Button("Done", action: close)
                .keyboardShortcut(.cancelAction)
                .disabled(model.isRendering)
        }
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Search clips, notes, and tags", text: $model.query)
                .textFieldStyle(.roundedBorder)
            HStack {
                Picker("Show", selection: $model.filter) {
                    ForEach(SnippetLibraryFilter.allCases) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                Picker("Sort", selection: $model.sort) {
                    ForEach(SnippetSort.allCases) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
            }
            if !model.allTags.isEmpty {
                HStack {
                    Picker("Tag", selection: $model.selectedTag) {
                        Text("All Tags").tag(String?.none)
                        ForEach(model.allTags, id: \.self) { tag in
                            Text(tag).tag(Optional(tag))
                        }
                    }
                    if let tag = model.selectedTag {
                        Button("Rename") {
                            replacementTag = tag
                            renamingTag = tag
                        }
                        .disabled(model.isRendering)
                    }
                }
            }
            if model.visibleClips.isEmpty {
                Text("No clips").foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(model.visibleClips) { clip in
                            clipRow(clip)
                        }
                    }
                }
            }
            Divider()
            Toggle("Include note cards and subtitles", isOn: $includeText)
            HStack {
                Button("Export Shown…") {
                    export(model.visibleClips.map { $0.id })
                }
                .disabled(model.visibleClips.isEmpty || model.filter == .trash || model.isRendering)
                Button("Extract Unfinished") {
                    Task { await model.retryUnfinished() }
                }
                .disabled(model.isRendering || model.loadFailed)
            }
        }
        .padding(.trailing, 8)
    }

    private func clipRow(_ clip: AudioSnippet) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Button {
                if model.keepDraft() { model.select(clip.id) }
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        if clip.favorite {
                            Image(systemName: "star.fill").foregroundStyle(.yellow)
                        }
                        Text(clip.title).fontWeight(.medium).lineLimit(1)
                    }
                    Text(clip.episodeTitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Text("\(PracticeTime.format(clip.start))–\(PracticeTime.format(clip.end)) · \(String(format: "%.2g", clip.speed))x · \(clip.format.title)")
                        .font(.caption).foregroundStyle(.secondary)
                    if !clip.tags.isEmpty {
                        Text(clip.tags.joined(separator: ", ")).font(.caption).lineLimit(1)
                    }
                    if let error = clip.lastError {
                        Text(error).font(.caption).foregroundStyle(.red).lineLimit(2)
                    } else if clip.needsRendering {
                        Text("Not extracted").font(.caption).foregroundStyle(.orange)
                    } else if model.availableFile(for: clip) == nil {
                        Text("Extracted file missing").font(.caption).foregroundStyle(.red)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.isRendering)
            Button {
                model.preview(clip.id)
            } label: {
                Image(systemName: "play.circle")
            }
            .buttonStyle(.borderless)
            .help("Preview clip")
            .disabled(model.availableFile(for: clip) == nil)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(model.draft?.id == clip.id ? Color.accentColor.opacity(0.16) : Color.clear)
        )
        .contextMenu {
            if clip.deletedAt != nil {
                Button("Restore") { model.restoreFromTrash(clip.id) }
                Button("Delete Permanently…", role: .destructive) { permanentDeletion = clip }
            } else {
                Button(clip.favorite ? "Remove from Favorites" : "Add to Favorites") { model.toggleFavorite(clip.id) }
                Button("Extract Again") { Task { await model.renderClips([clip.id]) } }
                Button("Duplicate") { model.duplicate(clip.id) }
                Button("Play Original Episode") { model.playSource(clip.id) }
                Button("Export…") { export([clip.id]) }
                Divider()
                Button("Move to Trash", role: .destructive) { model.moveToTrash(clip.id) }
            }
        }
    }

    private func field<T>(_ keyPath: WritableKeyPath<AudioSnippet, T>, default value: T) -> Binding<T> {
        Binding(
            get: { model.draft?[keyPath: keyPath] ?? value },
            set: { model.draft?[keyPath: keyPath] = $0 }
        )
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let clip = model.draft {
                if clip.deletedAt != nil {
                    HStack {
                        Text("This clip is in the trash.")
                        Button("Restore") { model.restoreFromTrash(clip.id) }
                    }
                }
                Group {
                    sourceSection(clip)
                    processingSection(clip)
                    textSection(clip)
                }
                .disabled(model.isRendering || clip.deletedAt != nil || model.loadFailed)
                HStack {
                    Button("Close Editor") { model.closeDraft() }
                    Spacer()
                    Button("Preview") { Task { await model.previewDraft() } }
                    Button("Save") { model.saveDraft() }
                    Button(clip.renderedFile == nil ? "Save and Extract" : "Save and Extract Again") {
                        Task { await model.extractDraft() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .disabled(model.isRendering || clip.deletedAt != nil || model.loadFailed)
            }
        }
    }

    private func sourceSection(_ clip: AudioSnippet) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Clip title", text: field(\.title, default: ""))
                .textFieldStyle(.roundedBorder)
                .font(.headline)
            if !model.state.clips.contains(where: { $0.id == clip.id }) {
                Picker("Episode", selection: Binding<UUID>(
                    get: { model.draft?.trackID ?? clip.trackID },
                    set: { id in
                        if id != model.draft?.trackID { model.newClip(trackID: id) }
                    }
                )) {
                    ForEach(model.tracks) { track in
                        Text(player.displayTitle(for: track)).tag(track.id)
                    }
                }
            } else {
                Text(clip.episodeTitle).foregroundStyle(.secondary)
            }
            HStack {
                Menu("Choose Chapter") {
                    ForEach(model.chapters(for: clip.trackID)) { chapter in
                        Button(chapter.chapter.title) { model.chooseChapter(chapter) }
                    }
                }
                .disabled(model.chapters(for: clip.trackID).isEmpty)
                Menu("Use Notebook Note") {
                    ForEach(model.notes(for: clip.trackID)) { note in
                        Button(String(note.text.prefix(70))) { model.useNote(note) }
                    }
                }
                .disabled(model.notes(for: clip.trackID).isEmpty)
                Button("Locate Audio File…") { locateAudio() }
            }
            HStack {
                SnippetTimeField(title: "Start", value: field(\.start, default: 0)).id(clip.id)
                Button("Use Current Time") { model.useCurrentTime(asStart: true) }
            }
            HStack {
                SnippetTimeField(title: "End", value: field(\.end, default: 0)).id(clip.id)
                Button("Use Current Time") { model.useCurrentTime(asStart: false) }
            }
            Text("Selected: \(PracticeTime.format(max(0, clip.end - clip.start))) · Exported: \(PracticeTime.format(max(0, clip.outputDuration)))")
                .font(.caption)
                .foregroundStyle(clip.end - clip.start >= 10 && clip.end - clip.start <= 180 ? Color.secondary : Color.red)
        }
    }

    private func processingSection(_ clip: AudioSnippet) -> some View {
        GroupBox("Audio Processing") {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Speed")
                    Slider(value: field(\.speed, default: 1), in: 0.5...2, step: 0.05)
                    Text(String(format: "%.2fx", clip.speed)).monospacedDigit().frame(width: 48)
                }
                Toggle("Preserve voice pitch", isOn: field(\.preservePitch, default: true))
                HStack {
                    Text("Fade in")
                    Slider(value: field(\.fadeIn, default: 0), in: 0...5, step: 0.1)
                    Text(String(format: "%.1f s", clip.fadeIn)).monospacedDigit().frame(width: 48)
                }
                HStack {
                    Text("Fade out")
                    Slider(value: field(\.fadeOut, default: 0), in: 0...5, step: 0.1)
                    Text(String(format: "%.1f s", clip.fadeOut)).monospacedDigit().frame(width: 48)
                }
                Picker("Volume", selection: field(\.normalization, default: .speech)) {
                    ForEach(SnippetNormalization.allCases) { Text($0.title).tag($0) }
                }
                Picker("Format", selection: field(\.format, default: .m4a)) {
                    ForEach(SnippetFormat.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                HStack {
                    Menu("Presets") {
                        ForEach(model.state.presets) { preset in
                            Button(preset.name) { model.applyPreset(preset.id) }
                        }
                        if !model.state.presets.isEmpty {
                            Divider()
                            Menu("Delete Preset") {
                                ForEach(model.state.presets) { preset in
                                    Button(preset.name) { model.deletePreset(preset.id) }
                                }
                            }
                        }
                    }
                    .fixedSize()
                    Button("Save as Preset…") {
                        presetName = ""
                        showingPreset = true
                    }
                }
            }
            .padding(4)
        }
    }

    private func textSection(_ clip: AudioSnippet) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Tags, separated by commas", text: $model.tagText)
                .textFieldStyle(.roundedBorder)
            Toggle("Favorite", isOn: field(\.favorite, default: false))
            Text("Note Card").font(.headline)
            TextEditor(text: field(\.cardText, default: ""))
                .font(.body)
                .frame(minHeight: 90)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
            HStack {
                Button("Load Transcript") { model.loadTranscript(fillCard: false) }
                Button("Use Transcript as Note Card") { model.loadTranscript(fillCard: true) }
                if !clip.captions.isEmpty {
                    Button("Clear Subtitles") { model.draft?.captions = [] }
                }
            }
            if !clip.captions.isEmpty {
                DisclosureGroup("Subtitles (\(clip.captions.count))") {
                    ForEach(Array(clip.captions.enumerated()), id: \.offset) { item in
                        HStack(alignment: .top) {
                            Text(PracticeTime.format((item.element.start - clip.start) / max(0.5, clip.speed)))
                                .font(.caption).monospacedDigit()
                                .frame(width: 75, alignment: .leading)
                            Text(item.element.text).font(.callout).textSelection(.enabled)
                        }
                    }
                }
            }
        }
    }

    private var previewBar: some View {
        HStack {
            Button {
                model.togglePreviewPause()
            } label: {
                Image(systemName: model.previewPaused ? "play.fill" : "pause.fill")
            }
            Slider(
                value: Binding(get: { model.previewTime }, set: { model.seekPreview(to: $0) }),
                in: 0...max(0.01, model.previewDuration)
            )
            Text("\(PracticeTime.format(model.previewTime)) / \(PracticeTime.format(model.previewDuration))")
                .font(.caption).monospacedDigit()
            Button("Stop") { model.stopPreview() }
        }
    }

    private func locateAudio() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            model.relocateDraft(to: url)
        }
    }

    private func export(_ ids: [UUID]) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export"
        if panel.runModal() == .OK, let url = panel.url {
            model.export(ids, to: url, includeText: includeText)
        }
    }
}

private struct SnippetTimeField: View {
    let title: String
    @Binding var value: TimeInterval
    @State private var text = ""
    @State private var invalid = false

    var body: some View {
        HStack {
            Text(title).frame(width: 40, alignment: .leading)
            TextField("0:00", text: $text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 120)
                .onChange(of: text) { newValue in
                    if let parsed = try? PracticeTime.parse(newValue), parsed.isFinite, parsed >= 0 {
                        invalid = false
                        if abs(parsed - value) > 0.000_5 {
                            value = parsed
                        }
                    } else {
                        invalid = true
                        value = -1
                    }
                }
            if invalid {
                Text("Invalid time").font(.caption).foregroundStyle(.red)
            }
        }
        .onAppear { text = PracticeTime.format(value) }
        .onChange(of: value) { newValue in
            if newValue == -1 && invalid { return }
            if let parsed = try? PracticeTime.parse(text), abs(parsed - newValue) <= 0.000_5 { return }
            text = PracticeTime.format(newValue)
        }
    }
}
