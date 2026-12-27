import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

struct PLSPlaylistLauncherButton: View {
    @ObservedObject var player: PlayerViewModel
    @State private var presented = false

    var body: some View {
        Button {
            player.chapterPlaylists.plsPlaylists.connect(player: player)
            presented = true
        } label: {
            Label("PLS Playlists", systemImage: "list.bullet.rectangle.portrait")
        }
        .help("Import, organize, play, and export PLS playlists")
        .accessibilityIdentifier("openPLSPlaylists")
        .sheet(isPresented: $presented) {
            PLSPlaylistView(player: player, model: player.chapterPlaylists.plsPlaylists, close: { presented = false })
        }
    }
}

private struct PLSTitleDraft: Identifiable {
    let id: UUID
    let playlistID: UUID
    var title: String
}

struct PLSPlaylistView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PLSPlaylistModel
    let close: () -> Void

    @State private var newName = ""
    @State private var playlistName = ""
    @State private var addingTrackID: UUID?
    @State private var showingPaste = false
    @State private var pasted = ""
    @State private var unresolvedOnly = false
    @State private var omitUnresolved = false
    @State private var titleDraft: PLSTitleDraft?
    @State private var confirmingRecovery = false
    @State private var confirmingDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("PLS Playlists").font(.title2.weight(.semibold))
                Spacer()
                Button("Undo") { model.undo() }.disabled(!model.canUndo)
                Button("Import PLS…") { openFile() }.disabled(model.loadFailed)
                Button("Paste PLS") { showingPaste.toggle() }.disabled(model.loadFailed)
                Button("Done", action: close).keyboardShortcut(.cancelAction)
            }
            messages
            if showingPaste {
                VStack(alignment: .leading, spacing: 8) {
                    TextEditor(text: $pasted)
                        .font(.system(.body, design: .monospaced))
                        .frame(height: 110)
                        .border(Color.secondary.opacity(0.3))
                        .accessibilityLabel("PLS playlist text")
                    HStack {
                        Spacer()
                        Button("Cancel") {
                            showingPaste = false
                            pasted = ""
                        }
                        Button("Review Playlist") {
                            let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                            if model.prepareImport(pasted, name: model.uniqueName(name)) {
                                showingPaste = false
                                pasted = ""
                            }
                        }
                        .disabled(pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.loadFailed)
                    }
                }
            }
            if let preview = model.preview {
                importPreview(preview)
            } else {
                HSplitView {
                    sidebar.frame(minWidth: 200, idealWidth: 230, maxWidth: 290)
                    detail.frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            if model.isActive {
                Divider()
                playbackBar
            }
        }
        .padding(16)
        .frame(minWidth: 800, idealWidth: 900, minHeight: 540, idealHeight: 640)
        .onAppear { playlistName = model.state.selected?.name ?? "" }
        .onChange(of: model.state.selectedID) { _ in playlistName = model.state.selected?.name ?? "" }
        .onChange(of: model.state.selected?.name) { value in playlistName = value ?? "" }
        .sheet(item: $titleDraft) { draft in
            PLSTitleEditor(draft: draft, model: model, close: { titleDraft = nil })
        }
        .confirmationDialog("Reset unreadable PLS playlists?", isPresented: $confirmingRecovery) {
            Button("Back Up and Reset", role: .destructive) { model.recoverUnreadableData() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The unreadable file will be kept as a backup.")
        }
        .confirmationDialog("Delete this PLS playlist?", isPresented: $confirmingDelete) {
            Button("Delete Playlist", role: .destructive) {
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

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            List {
                ForEach(model.state.playlists) { playlist in
                    Button {
                        model.select(playlist.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(playlist.name)
                                .fontWeight(model.state.selectedID == playlist.id ? .semibold : .regular)
                            Text("\(playlist.entries.count) entries").font(.caption).foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Divider()
            TextField("New playlist name", text: $newName).textFieldStyle(.roundedBorder)
            HStack {
                Button("Create") {
                    if model.create(name: newName) != nil { newName = "" }
                }
                Button("From Queue") {
                    if model.create(name: newName, fromQueue: true) != nil { newName = "" }
                }
                .disabled(player.controller.queue.isEmpty)
            }
            .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.loadFailed)
        }
        .padding(.trailing, 8)
    }

    private func importPreview(_ preview: PLSPlaylist) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Playlist name", text: Binding<String>(
                get: { model.preview?.name ?? "" },
                set: { model.renamePreview($0) }
            ))
            .textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(preview.entries) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.title).font(.headline)
                            Text(entry.location).font(.caption).foregroundColor(.secondary).lineLimit(2)
                            trackPicker(Binding<UUID?>(
                                get: { model.preview?.entries.first(where: { $0.id == entry.id })?.trackID },
                                set: { model.mapPreview(entry.id, to: $0) }
                            ))
                        }
                        Divider()
                    }
                }
            }
            Toggle("Leave out entries that are not matched to the library", isOn: $omitUnresolved)
                .toggleStyle(.checkbox)
            HStack {
                Button("Cancel Import") { model.cancelImport() }
                Spacer()
                if let selected = model.state.selected {
                    Button("Append to \(selected.name)") {
                        model.savePreview(appendingTo: selected.id, omitUnresolved: omitUnresolved)
                    }
                    .disabled(model.loadFailed)
                }
                Button("Save as New Playlist") {
                    model.savePreview(omitUnresolved: omitUnresolved)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.loadFailed)
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let playlist = model.state.selected {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    TextField("Playlist name", text: $playlistName).textFieldStyle(.roundedBorder)
                    Button("Rename") { model.rename(playlist.id, to: playlistName) }
                        .disabled(model.loadFailed || playlistName == playlist.name)
                    Button("Delete…", role: .destructive) { confirmingDelete = true }
                        .disabled(model.loadFailed)
                }
                HStack {
                    Button(playlist.currentEntryID == nil ? "Play" : "Resume") { model.resume(playlist.id) }
                        .disabled(playlist.entries.isEmpty || model.loadFailed)
                    Button("Add to Queue") { model.addToQueue(playlist.id) }
                        .disabled(playlist.entries.isEmpty)
                    Spacer()
                    Menu("Organize") {
                        Button("Match Unresolved Entries") { model.rematch(playlist.id) }
                        Button("Match Using Folder…") { chooseMatchingFolder(playlist.id) }
                        Button("Remove Duplicates") { model.removeDuplicates(playlist.id) }
                    }
                    .fixedSize()
                    .disabled(model.loadFailed)
                }
                HStack {
                    Toggle("Repeat Playlist", isOn: Binding<Bool>(
                        get: { model.state.playlists.first(where: { $0.id == playlist.id })?.repeats ?? false },
                        set: { value in
                            if let current = model.state.playlists.first(where: { $0.id == playlist.id }) {
                                model.setOptions(playlist.id, repeats: value, skipUnavailable: current.skipUnavailable)
                            }
                        }
                    ))
                    Toggle("Skip Unavailable Audio", isOn: Binding<Bool>(
                        get: { model.state.playlists.first(where: { $0.id == playlist.id })?.skipUnavailable ?? false },
                        set: { value in
                            if let current = model.state.playlists.first(where: { $0.id == playlist.id }) {
                                model.setOptions(playlist.id, repeats: current.repeats, skipUnavailable: value)
                            }
                        }
                    ))
                }
                .toggleStyle(.checkbox)
                .disabled(model.loadFailed)

                HStack {
                    Picker("Add Audio", selection: $addingTrackID) {
                        Text("Choose Audio").tag(UUID?.none)
                        ForEach(player.library) { track in
                            Text(track.title).tag(Optional(track.id))
                        }
                    }
                    Button("Add") {
                        if let addingTrackID { model.add(addingTrackID, to: playlist.id) }
                    }
                    .disabled(addingTrackID == nil || model.loadFailed)
                }
                Toggle("Show Only Unavailable Entries", isOn: $unresolvedOnly)
                    .toggleStyle(.checkbox)
                Divider()
                if playlist.entries.isEmpty {
                    Text("This playlist is empty. Add audio from your library.")
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(playlist.entries.enumerated()), id: \.element.id) { index, entry in
                                if !unresolvedOnly || model.unavailableReason(entry) != nil {
                                    row(playlist: playlist, entry: entry, index: index)
                                    Divider()
                                }
                            }
                        }
                    }
                }
                Divider()
                HStack {
                    Picker("Export Paths", selection: Binding<PLSPathStyle>(
                        get: { model.state.exportStyle },
                        set: { model.setExportStyle($0) }
                    )) {
                        ForEach(PLSPathStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .frame(maxWidth: 280)
                    Spacer()
                    Button("Export PLS…") { saveFile(playlist) }
                }
                .disabled(model.loadFailed)
            }
            .padding(.leading, 10)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "list.bullet.rectangle.portrait")
                    .font(.largeTitle).foregroundColor(.secondary)
                Text("No PLS Playlist Selected").font(.headline)
                Text("Import a PLS file, create a playlist, or save your current queue.")
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func row(playlist: PLSPlaylist, entry: PLSEntry, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Button {
                    model.play(playlist.id, entryID: entry.id)
                } label: {
                    Image(systemName: model.activeEntryID == entry.id ? "speaker.wave.2.fill" : "play.fill")
                }
                .accessibilityLabel("Play \(entry.title)")
                .disabled(model.loadFailed || (model.unavailableReason(entry) != nil && !playlist.skipUnavailable))
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(index + 1). \(entry.title)")
                    Text(entry.location).font(.caption).foregroundColor(.secondary).lineLimit(1)
                }
                Spacer()
                Text(entry.length < 0 ? "Unknown length" : timeText(Double(entry.length)))
                    .font(.caption).monospacedDigit().foregroundColor(.secondary)
                Menu {
                    Button("Edit Title…") {
                        titleDraft = PLSTitleDraft(id: entry.id, playlistID: playlist.id, title: entry.title)
                    }
                    Button("Move Up") { model.move(entry.id, in: playlist.id, by: -1) }
                        .disabled(index == 0)
                    Button("Move Down") { model.move(entry.id, in: playlist.id, by: 1) }
                        .disabled(index + 1 >= playlist.entries.count)
                    Button("Remove", role: .destructive) { model.remove(entry.id, from: playlist.id) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(model.loadFailed)
            }
            if let reason = model.unavailableReason(entry) {
                Label(reason, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundColor(.orange)
            }
            trackPicker(Binding<UUID?>(
                get: {
                    model.state.playlists.first(where: { $0.id == playlist.id })?
                        .entries.first(where: { $0.id == entry.id })?.trackID
                },
                set: { model.map(entry.id, in: playlist.id, to: $0) }
            ))
            .disabled(model.loadFailed)
        }
    }

    private func trackPicker(_ selection: Binding<UUID?>) -> some View {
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

    @ViewBuilder
    private var playbackBar: some View {
        let playlist = model.state.playlists.first(where: { $0.id == model.activePlaylistID })
        let entry = playlist?.entries.first(where: { $0.id == model.activeEntryID })
        VStack(alignment: .leading, spacing: 6) {
            Text(entry?.title ?? "PLS Playback").font(.headline)
            if player.duration.isFinite && player.duration > 0 {
                HStack {
                    Slider(
                        value: Binding<Double>(
                            get: { min(max(0, model.position), max(0, player.duration)) },
                            set: { model.seek(to: min(max(0, $0), max(0, player.duration - 0.01))) }
                        ),
                        in: 0...player.duration
                    )
                    .accessibilityLabel("PLS playback position")
                    Text("\(timeText(model.position)) / \(timeText(player.duration))")
                        .font(.caption).monospacedDigit()
                }
            }
            HStack {
                Button { model.previous() } label: { Image(systemName: "backward.end.fill") }
                    .accessibilityLabel("Previous PLS entry")
                Button(player.isPlaying ? "Pause" : "Resume") { model.togglePause() }
                Button { model.next() } label: { Image(systemName: "forward.end.fill") }
                    .accessibilityLabel("Next PLS entry")
                Button("Stop") { model.stop() }
                Spacer()
            }
        }
    }

    private func timeText(_ time: TimeInterval) -> String {
        let seconds = time.isFinite ? Int(min(max(0, time), 10_000_000)) : 0
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func openFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "pls") ?? .plainText, .plainText, .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            if model.prepareImport(from: url) { showingPaste = false }
        }
    }

    private func chooseMatchingFolder(_ id: UUID) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Match"
        if panel.runModal() == .OK, let url = panel.url {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            model.rematch(id, directory: url)
        }
    }

    private func saveFile(_ playlist: PLSPlaylist) {
        let panel = NSSavePanel()
        if let type = UTType(filenameExtension: "pls") {
            panel.allowedContentTypes = [type]
        }
        let safe = playlist.name.components(separatedBy: CharacterSet(charactersIn: "/:")).joined(separator: "-")
        panel.nameFieldStringValue = "\(safe).pls"
        if panel.runModal() == .OK, let url = panel.url {
            model.export(playlist.id, to: url)
        }
    }
}

private struct PLSTitleEditor: View {
    @State var draft: PLSTitleDraft
    @ObservedObject var model: PLSPlaylistModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit Entry Title").font(.title2.weight(.semibold))
            TextField("Title", text: $draft.title).textFieldStyle(.roundedBorder)
            if let error = model.errorText {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save") {
                    if model.updateTitle(draft.title, entryID: draft.id, in: draft.playlistID) {
                        close()
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
