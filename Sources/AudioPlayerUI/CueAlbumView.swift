import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

struct CueAlbumLauncherButton: View {
    @ObservedObject var player: PlayerViewModel
    @State private var presented = false

    var body: some View {
        Button {
            player.chapterPlaylists.cueAlbums.connect(player: player)
            presented = true
        } label: {
            Label("CUE Albums", systemImage: "opticaldisc")
        }
        .help("Import and play albums divided by CUE sheets")
        .accessibilityIdentifier("openCueAlbums")
        .sheet(isPresented: $presented) {
            CueAlbumView(player: player, model: player.chapterPlaylists.cueAlbums, close: { presented = false })
        }
    }
}

private struct CueEntryDraft: Identifiable {
    let id: UUID
    let albumID: UUID
    var title: String
    var performer: String
    var start: String
}

struct CueAlbumView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: CueAlbumModel
    let close: () -> Void

    @State private var showingImport = false
    @State private var importText = ""
    @State private var creationTrackID: UUID?
    @State private var entryDraft: CueEntryDraft?
    @State private var confirmingRecovery = false
    @State private var confirmingDelete = false
    @State private var albumTitle = ""
    @State private var albumPerformer = ""
    @State private var splitTitle = ""
    @State private var search = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("CUE Albums").font(.title2.weight(.semibold))
                Spacer()
                Button("Undo") { model.undo() }.disabled(!model.canUndo)
                Button("Import CUE…") { openFile() }.disabled(model.loadFailed)
                Button("Paste CUE") { showingImport.toggle() }.disabled(model.loadFailed)
                Button("Done", action: close).keyboardShortcut(.cancelAction)
            }
            messages
            if showingImport {
                importEditor
            }
            if let preview = model.preview {
                previewPanel(preview)
            } else {
                HSplitView {
                    sidebar.frame(minWidth: 190, idealWidth: 220, maxWidth: 280)
                    detail.frame(minWidth: 440, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            if model.isActive {
                Divider()
                playbackControls
            }
        }
        .padding(16)
        .frame(minWidth: 760, idealWidth: 860, minHeight: 540, idealHeight: 640)
        .onAppear { loadAlbumFields() }
        .onChange(of: model.state.selectedID) { _ in loadAlbumFields() }
        .onChange(of: model.state.selected?.title) { _ in loadAlbumFields() }
        .onChange(of: model.state.selected?.performer) { _ in loadAlbumFields() }
        .sheet(item: $entryDraft) { draft in
            CueEntryEditor(draft: draft, model: model, close: { entryDraft = nil })
        }
        .confirmationDialog("Reset unreadable CUE albums?", isPresented: $confirmingRecovery) {
            Button("Back Up and Reset", role: .destructive) { model.recoverUnreadableData() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The unreadable file will be kept as a backup.")
        }
        .confirmationDialog("Delete this CUE album?", isPresented: $confirmingDelete) {
            Button("Delete Album", role: .destructive) {
                if let id = model.state.selectedID { model.delete(id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The original audio files will remain in your library.")
        }
    }

    @ViewBuilder
    private var messages: some View {
        if let error = model.errorText {
            HStack {
                Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                Spacer()
                if model.loadFailed {
                    Button("Retry") { model.reload() }
                    Button("Recover…") { confirmingRecovery = true }
                } else {
                    Button("Dismiss") { model.dismissError() }
                }
            }
        }
        if let status = model.statusText {
            Text(status).font(.caption).foregroundColor(.secondary)
        }
    }

    private var importEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextEditor(text: $importText)
                .font(.system(.body, design: .monospaced))
                .frame(height: 120)
                .border(Color.secondary.opacity(0.3))
                .accessibilityLabel("CUE sheet text")
            HStack {
                Spacer()
                Button("Cancel") {
                    showingImport = false
                    importText = ""
                }
                Button("Review CUE Sheet") {
                    if model.prepareImport(importText) {
                        showingImport = false
                        importText = ""
                    }
                }
                .disabled(importText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.loadFailed)
            }
        }
    }

    private func previewPanel(_ preview: CueAlbum) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Import \(preview.title)").font(.headline)
            Text("\(preview.entries.count) tracks in \(preview.sources.count) audio files")
                .foregroundColor(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(preview.sources) { source in
                        sourcePicker(source, selection: Binding<UUID?>(
                            get: { model.preview?.sources.first(where: { $0.id == source.id })?.trackID },
                            set: { model.mapPreviewSource(source.id, to: $0) }
                        ))
                    }
                    Divider()
                    ForEach(Array(preview.entries.enumerated()), id: \.element.id) { index, entry in
                        HStack {
                            Text("\(index + 1)").monospacedDigit().frame(width: 28, alignment: .trailing)
                            Text(entry.title)
                            Spacer()
                            Text(CueSheet.formatTime(entry.start)).monospacedDigit().foregroundColor(.secondary)
                        }
                    }
                    ForEach(Array(CueSheet.problems(in: preview, library: player.library).enumerated()), id: \.offset) { _, problem in
                        Label(problem, systemImage: "exclamationmark.triangle").foregroundColor(.orange)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Button("Cancel Import") { model.cancelImport() }
                Spacer()
                Button("Save Album") { model.savePreview() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.loadFailed)
            }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Search albums", text: $search).textFieldStyle(.roundedBorder)
            List {
                ForEach(filteredAlbums) { album in
                    Button {
                        model.select(album.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(album.title).fontWeight(model.state.selectedID == album.id ? .semibold : .regular)
                            Text("\(album.entries.count) tracks").font(.caption).foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Divider()
            Picker("Audio", selection: $creationTrackID) {
                Text("Choose Audio").tag(UUID?.none)
                ForEach(player.library) { track in
                    Text(track.title).tag(Optional(track.id))
                }
            }
            Button("Create from Chapters") {
                if let creationTrackID { model.createFromLibrary(creationTrackID) }
            }
            .disabled(creationTrackID == nil || model.loadFailed)
        }
        .padding(.trailing, 8)
    }

    private var filteredAlbums: [CueAlbum] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return model.state.albums }
        return model.state.albums.filter {
            $0.title.localizedCaseInsensitiveContains(query) ||
            $0.performer.localizedCaseInsensitiveContains(query)
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let album = model.state.selected {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        TextField("Album title", text: $albumTitle).textFieldStyle(.roundedBorder)
                        TextField("Performer", text: $albumPerformer).textFieldStyle(.roundedBorder)
                        Button("Save") { model.rename(album.id, title: albumTitle, performer: albumPerformer) }
                            .disabled(model.loadFailed || (albumTitle == album.title && albumPerformer == album.performer))
                    }
                    HStack {
                        Button(album.checkpoint == nil ? "Play Album" : "Resume") {
                            model.resume(album.id)
                        }
                        .disabled(model.loadFailed)
                        Picker("Playback", selection: Binding<CuePlaybackMode>(
                            get: { model.state.albums.first(where: { $0.id == album.id })?.mode ?? .continuous },
                            set: { model.setMode($0, for: album.id) }
                        )) {
                            ForEach(CuePlaybackMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .disabled(model.loadFailed)
                    }
                    HStack {
                        Button("Export CUE…") { saveFile(album) }
                        Button("Reset Progress") { model.resetProgress(album.id) }
                            .disabled(model.loadFailed)
                        Spacer()
                        Button("Delete Album…", role: .destructive) { confirmingDelete = true }
                            .disabled(model.loadFailed)
                    }
                    Divider()
                    Text("Audio Files").font(.headline)
                    ForEach(album.sources) { source in
                        sourcePicker(source, selection: Binding<UUID?>(
                            get: {
                                model.state.albums.first(where: { $0.id == album.id })?
                                    .sources.first(where: { $0.id == source.id })?.trackID
                            },
                            set: { model.mapSource(source.id, in: album.id, to: $0) }
                        ))
                        .disabled(model.loadFailed)
                    }
                    ForEach(Array(CueSheet.problems(in: album, library: player.library).enumerated()), id: \.offset) { _, problem in
                        Label(problem, systemImage: "exclamationmark.triangle")
                            .font(.caption).foregroundColor(.orange)
                    }
                    Divider()
                    Text("Tracks").font(.headline)
                    ForEach(Array(album.entries.enumerated()), id: \.element.id) { index, entry in
                        entryRow(album: album, entry: entry, index: index)
                    }
                }
                .padding(.leading, 10)
            }
        } else {
            VStack(spacing: 10) {
                Image(systemName: "opticaldisc").font(.largeTitle).foregroundColor(.secondary)
                Text("No CUE Album Selected").font(.headline)
                Text("Import a CUE sheet or create an album from the chapters of audio in your library.")
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func sourcePicker(_ source: CueAlbumSource, selection: Binding<UUID?>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(source.reference).font(.caption).foregroundColor(.secondary).lineLimit(2)
            Picker("Library Audio", selection: selection) {
                Text("Not Assigned").tag(UUID?.none)
                if let id = selection.wrappedValue, !player.library.contains(where: { $0.id == id }) {
                    Text("Removed Audio").tag(Optional(id))
                }
                ForEach(player.library) { track in
                    Text(track.title).tag(Optional(track.id))
                }
            }
        }
    }

    private func entryRow(album: CueAlbum, entry: CueAlbumEntry, index: Int) -> some View {
        HStack(spacing: 8) {
            Button {
                model.play(albumID: album.id, entryID: entry.id)
            } label: {
                Image(systemName: model.activeEntryID == entry.id ? "speaker.wave.2.fill" : "play.fill")
            }
            .help("Play \(entry.title)")
            .accessibilityLabel("Play \(entry.title)")
            .disabled(model.loadFailed)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(index + 1). \(entry.title)")
                if !entry.performer.isEmpty || !album.performer.isEmpty {
                    Text(entry.performer.isEmpty ? album.performer : entry.performer)
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            Spacer()
            if album.completedEntryIDs.contains(entry.id) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
                    .accessibilityLabel("Completed")
            }
            Text(CueSheet.formatTime(entry.start)).monospacedDigit().foregroundColor(.secondary)
            Menu {
                Button("Edit…") {
                    entryDraft = CueEntryDraft(
                        id: entry.id,
                        albumID: album.id,
                        title: entry.title,
                        performer: entry.performer,
                        start: CueSheet.formatTime(entry.start)
                    )
                }
                Button("Merge with Next Track") { model.mergeWithNext(entry.id, in: album.id) }
                    .disabled(index + 1 >= album.entries.count || album.entries[index + 1].sourceID != entry.sourceID)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(model.loadFailed)
        }
        .padding(.vertical, 3)
    }

    @ViewBuilder
    private var playbackControls: some View {
        if let album = model.activeAlbum, let entry = model.activeEntry {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(entry.title).font(.headline)
                    Spacer()
                    Text("\(album.title)").foregroundColor(.secondary)
                }
                let length = max(0, (album.endTime(for: entry.id, library: player.library) ?? entry.start) - entry.start)
                if length > 0 {
                    Slider(
                        value: Binding<Double>(
                            get: { min(max(0, model.position - entry.start), length) },
                            set: { value in model.seek(to: min(max(0, value), max(0, length - 0.01))) }
                        ),
                        in: 0...length
                    )
                    .accessibilityLabel("Position in CUE track")
                }
                HStack {
                    Button { model.previous() } label: { Image(systemName: "backward.end.fill") }
                        .accessibilityLabel("Previous CUE track")
                    Button(player.isPlaying ? "Pause" : "Resume") { model.togglePause() }
                    Button { model.next() } label: { Image(systemName: "forward.end.fill") }
                        .accessibilityLabel("Next CUE track")
                    Button("Stop") { model.stop() }
                    Spacer()
                    TextField("New track title", text: $splitTitle)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 180)
                    Button("Split Here") {
                        if model.splitCurrentEntry(title: splitTitle) { splitTitle = "" }
                    }
                    .disabled(splitTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.loadFailed)
                }
            }
        }
    }

    private func loadAlbumFields() {
        albumTitle = model.state.selected?.title ?? ""
        albumPerformer = model.state.selected?.performer ?? ""
    }

    private func openFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: "cue") ?? .plainText, .plainText, .data]
        if panel.runModal() == .OK, let url = panel.url {
            if model.prepareImport(from: url) {
                showingImport = false
            }
        }
    }

    private func saveFile(_ album: CueAlbum) {
        let panel = NSSavePanel()
        if let type = UTType(filenameExtension: "cue") {
            panel.allowedContentTypes = [type]
        }
        let safe = album.title.components(separatedBy: CharacterSet(charactersIn: "/:")).joined(separator: "-")
        panel.nameFieldStringValue = "\(safe).cue"
        if panel.runModal() == .OK, let url = panel.url {
            model.export(album.id, to: url)
        }
    }
}

private struct CueEntryEditor: View {
    @State var draft: CueEntryDraft
    @ObservedObject var model: CueAlbumModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit CUE Track").font(.title2.weight(.semibold))
            TextField("Title", text: $draft.title)
            TextField("Performer", text: $draft.performer)
            TextField("Start (MM:SS:FF)", text: $draft.start)
            Text("Time is minutes, seconds, and frames. There are 75 frames in a second.")
                .font(.caption).foregroundColor(.secondary)
            if let error = model.errorText {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save") {
                    if model.updateEntry(draft.id, in: draft.albumID, title: draft.title, performer: draft.performer, startText: draft.start) {
                        close()
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 440)
    }
}
