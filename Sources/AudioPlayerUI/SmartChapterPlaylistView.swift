import AppKit
import SwiftUI
import AudioPlayerCore

struct SmartChapterPlaylistMonitoring: ViewModifier {
    let player: PlayerViewModel

    func body(content: Content) -> some View {
        content
            .onAppear {
                player.chapterPlaylists.smartChapters.startMonitoring(player: player)
            }
            .onDisappear {
                player.chapterPlaylists.smartChapters.stopMonitoring()
            }
    }
}

struct SmartChapterPlaylistLauncherButton: View {
    @ObservedObject var player: PlayerViewModel
    @State private var presented = false

    var body: some View {
        Button {
            player.chapterPlaylists.smartChapters.connect(player: player)
            presented = true
        } label: {
            Label("Smart Chapters", systemImage: "line.3.horizontal.decrease.circle")
        }
        .help("Collect chapters automatically with saved rules")
        .accessibilityIdentifier("openSmartChapterPlaylists")
        .sheet(isPresented: $presented) {
            SmartChapterPlaylistView(
                player: player,
                model: player.chapterPlaylists.smartChapters,
                close: { presented = false }
            )
        }
    }
}

struct SmartChapterPlaylistView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: SmartChapterPlaylistModel
    let close: () -> Void

    @State private var draft: SmartChapterPlaylist?
    @State private var query = ""
    @State private var showingLibrary = false
    @State private var showingSnapshot = false
    @State private var snapshotName = ""
    @State private var confirmingDelete = false
    @State private var confirmingRecovery = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Smart Chapter Playlists").font(.title2.weight(.semibold))
                Spacer()
                if player.chapterPlaylists.isLoadingChapters {
                    ProgressView().controlSize(.small)
                }
                Button("Done", action: close).keyboardShortcut(.cancelAction)
            }
            messages
            HSplitView {
                sidebar.frame(minWidth: 190, idealWidth: 220, maxWidth: 280)
                Group {
                    if draft != nil {
                        SmartChapterPlaylistEditor(
                            model: model,
                            draft: Binding(
                                get: { draft ?? SmartChapterPlaylist() },
                                set: { draft = $0 }
                            ),
                            cancel: { draft = nil },
                            saved: { draft = nil }
                        )
                    } else if let selected = model.state.selected {
                        details(selected)
                    } else {
                        VStack(spacing: 12) {
                            Text("Create a smart playlist to collect chapters by topic, length, listening progress, or notes.")
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Button("New Smart Playlist") { beginNew() }
                                .disabled(model.loadFailed)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding()
                    }
                }
                .frame(minWidth: 540, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(16)
        .frame(minWidth: 800, idealWidth: 960, minHeight: 540, idealHeight: 680)
        .onAppear {
            model.connect(player: player)
            model.readCatalog()
            model.automaticRefresh()
        }
        .task {
            await player.chapterPlaylists.loadEmbeddedChapters(player: player)
            model.readCatalog()
            model.automaticRefresh()
        }
        .onReceive(player.chapterPlaylists.$catalogRevision) { _ in
            model.readCatalog()
        }
        .confirmationDialog("Delete this smart chapter playlist?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { model.deleteSelected() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Copies saved as regular chapter playlists will be kept.")
        }
        .confirmationDialog("Reset unreadable smart chapter playlists?", isPresented: $confirmingRecovery, titleVisibility: .visible) {
            Button("Back Up and Reset", role: .destructive) { model.recoverUnreadableData() }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $showingSnapshot) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Save as Regular Chapter Playlist").font(.headline)
                Text("The copy keeps the current chapters and does not change when the rules change.")
                    .foregroundStyle(.secondary)
                TextField("Playlist name", text: $snapshotName)
                if let error = model.errorText {
                    Text(error).foregroundStyle(.red).font(.caption)
                }
                HStack {
                    Spacer()
                    Button("Cancel") { showingSnapshot = false }.keyboardShortcut(.cancelAction)
                    Button("Save Copy") {
                        if model.saveSnapshot(name: snapshotName) != nil {
                            showingSnapshot = false
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(width: 420)
        }
    }

    @ViewBuilder
    private var messages: some View {
        if let error = model.errorText {
            HStack {
                Text(error).foregroundStyle(.red)
                Spacer()
                if model.loadFailed {
                    Button("Retry Reading") { model.reload() }
                    Button("Back Up and Reset…") { confirmingRecovery = true }
                } else {
                    Button("Dismiss") { model.dismissError() }
                }
            }
            .font(.caption)
        }
        if let status = model.statusText {
            Text(status).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            List {
                ForEach(model.state.playlists) { playlist in
                    Button {
                        model.select(playlist.id)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(playlist.name).lineLimit(1)
                                Text("\(playlist.items.count) chapters")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if model.state.selected?.id == playlist.id {
                                Image(systemName: "checkmark")
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(draft != nil)
                }
            }
            HStack {
                Button {
                    beginNew()
                } label: {
                    Label("New", systemImage: "plus")
                }
                if model.deleted != nil {
                    Button("Undo Delete") { model.undoDelete() }
                }
            }
            .disabled(model.loadFailed || draft != nil)
        }
        .padding(.trailing, 8)
    }

    private func beginNew() {
        model.readCatalog()
        var playlist = SmartChapterPlaylist(name: "Unheard Chapters")
        var number = 2
        while model.state.playlists.contains(where: { SmartChapterPlaylist.fold($0.name) == SmartChapterPlaylist.fold(playlist.name) }) {
            playlist.name = "Unheard Chapters \(number)"
            number += 1
        }
        playlist.conditions = [SmartChapterCondition(kind: .unheard)]
        draft = playlist
    }

    private func details(_ playlist: SmartChapterPlaylist) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(playlist.name).font(.headline)
                    Text("\(playlist.items.count) chapters, \(ChapterInsights.duration(playlist.duration))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Play") { model.play() }
                    .disabled(playlist.items.isEmpty || model.loadFailed)
                Button("Edit Rules") {
                    model.readCatalog()
                    draft = playlist
                }
                .disabled(model.loadFailed)
                Menu("More") {
                    Button("Duplicate") { model.duplicateSelected() }
                    Button("Refresh All") { model.refresh(all: true) }
                    Divider()
                    Button("Delete…", role: .destructive) { confirmingDelete = true }
                }
                .fixedSize()
                .disabled(model.loadFailed)
            }
            HStack {
                Toggle("Refresh Automatically", isOn: Binding(
                    get: { playlist.automaticRefresh },
                    set: { model.setAutomaticRefresh($0) }
                ))
                .disabled(model.loadFailed)
                Spacer()
                Button("Refresh") { model.refresh() }
                    .disabled(model.loadFailed)
                Button("Save Copy…") {
                    snapshotName = player.chapterPlaylists.uniqueName(playlist.name)
                    model.dismissError()
                    showingSnapshot = true
                }
                .disabled(playlist.items.isEmpty || model.loadFailed)
            }
            if let date = playlist.refreshedAt {
                Text("Updated \(date.formatted(date: .abbreviated, time: .shortened)). Added \(playlist.lastAdded), removed \(playlist.lastRemoved).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Picker("Show", selection: $showingLibrary) {
                    Text("Playlist").tag(false)
                    Text("All Chapters").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 240)
                TextField("Search chapters", text: $query)
                    .textFieldStyle(.roundedBorder)
            }
            if !playlist.excluded.isEmpty || playlist.pinned.contains(where: { key in !playlist.items.contains(where: { $0.key == key }) }) {
                overrides(playlist)
            }
            let items = visibleItems(playlist)
            if items.isEmpty {
                VStack(spacing: 8) {
                    Text(query.isEmpty ? "No chapters match these rules." : "No chapters match your search.")
                        .foregroundStyle(.secondary)
                    if query.isEmpty {
                        Button("Choose Chapters Manually") { showingLibrary = true }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(items) { item in
                    row(item, playlist: playlist)
                }
            }
        }
        .padding(.leading, 10)
    }

    private func visibleItems(_ playlist: SmartChapterPlaylist) -> [SmartChapterItem] {
        let source = showingLibrary ? model.availableCatalog(includeMusic: playlist.includeMusic) : playlist.items
        let words = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        return source.filter { item in
            words.allSatisfy { word in
                SmartChapterPlaylist.contains(item.title, word)
                    || SmartChapterPlaylist.contains(item.episodeTitle, word)
                    || SmartChapterPlaylist.contains(item.show, word)
            }
        }
    }

    private func row(_ item: SmartChapterItem, playlist: SmartChapterPlaylist) -> some View {
        let pinned = playlist.pinned.contains(item.key)
        let excluded = playlist.excluded.contains(item.key)
        let included = playlist.items.contains(where: { $0.key == item.key })
        return HStack(spacing: 10) {
            Button {
                model.play(from: item.key)
            } label: {
                Image(systemName: "play.fill")
            }
            .buttonStyle(.borderless)
            .disabled(!included || model.loadFailed)
            .help("Play from this chapter")
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    if pinned { Image(systemName: "pin.fill").foregroundStyle(.secondary) }
                    Text(item.title).lineLimit(1)
                }
                Text(item.episodeTitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 10) {
                    Text(ChapterInsights.duration(item.duration))
                    Text("\(Int((item.coverage * 100).rounded()))% heard")
                    if item.noteCount > 0 { Text("\(item.noteCount) notes") }
                    if item.openQuestionCount > 0 { Text("\(item.openQuestionCount) open questions") }
                    if excluded { Text("Excluded") }
                }
                .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            if pinned {
                Button {
                    model.movePin(item.key, by: -1)
                } label: {
                    Image(systemName: "arrow.up")
                }
                .buttonStyle(.borderless)
                .disabled(playlist.pinned.first == item.key || model.loadFailed)
                .help("Move pinned chapter up")
                Button {
                    model.movePin(item.key, by: 1)
                } label: {
                    Image(systemName: "arrow.down")
                }
                .buttonStyle(.borderless)
                .disabled(playlist.pinned.last == item.key || model.loadFailed)
                .help("Move pinned chapter down")
            }
            if pinned || excluded {
                Button("Use Rules") { model.setOverride(.automatic, for: item.key) }
                    .disabled(model.loadFailed)
            } else {
                Button("Pin") { model.setOverride(.pin, for: item.key) }
                    .disabled(model.loadFailed)
                Button("Exclude") { model.setOverride(.exclude, for: item.key) }
                    .disabled(model.loadFailed)
            }
        }
        .padding(.vertical, 3)
    }

    private func overrides(_ playlist: SmartChapterPlaylist) -> some View {
        DisclosureGroup("Excluded and Unavailable Chapters") {
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(playlist.excluded + playlist.pinned.filter { key in !playlist.items.contains(where: { $0.key == key }) }) { key in
                        HStack {
                            Text(model.catalog.first(where: { $0.key == key })?.title ?? "Unavailable chapter")
                            Spacer()
                            Text(playlist.excluded.contains(key) ? "Excluded" : "Pinned")
                                .foregroundStyle(.secondary)
                            Button("Use Rules") { model.setOverride(.automatic, for: key) }
                                .disabled(model.loadFailed)
                        }
                    }
                }
            }
            .frame(maxHeight: 100)
        }
        .font(.caption)
    }
}

private struct SmartChapterPlaylistEditor: View {
    @ObservedObject var model: SmartChapterPlaylistModel
    @Binding var draft: SmartChapterPlaylist
    let cancel: () -> Void
    let saved: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Smart playlist name", text: $draft.name)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        Text("Match")
                        Picker("Match", selection: $draft.matchAll) {
                            Text("All Conditions").tag(true)
                            Text("Any Condition").tag(false)
                        }
                        .labelsHidden()
                        .frame(width: 170)
                        Spacer()
                        Button("Add Condition") {
                            draft.conditions.append(SmartChapterCondition(kind: .titleContains))
                        }
                        .disabled(draft.conditions.count >= 20)
                    }
                    if draft.conditions.isEmpty {
                        Text("Without conditions, every available chapter is included.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach($draft.conditions) { $condition in
                        HStack {
                            Picker("Condition", selection: $condition.kind) {
                                ForEach(SmartChapterConditionKind.allCases) { kind in
                                    Text(kind.title).tag(kind)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 245)
                            if condition.kind.usesText {
                                TextField("Separate alternatives with commas", text: $condition.text)
                                    .textFieldStyle(.roundedBorder)
                            } else if condition.kind.usesMinutes {
                                TextField("Minutes", value: $condition.minutes, format: .number)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 90)
                            }
                            Spacer(minLength: 0)
                            Button {
                                let id = condition.id
                                draft.conditions.removeAll { $0.id == id }
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                            .help("Remove condition")
                        }
                    }
                    Divider()
                    Picker("Sort", selection: $draft.sort) {
                        ForEach(SmartChapterSort.allCases) { sort in
                            Text(sort.title).tag(sort)
                        }
                    }
                    HStack {
                        Text("Maximum chapters")
                        TextField("50", value: $draft.maximumChapters, format: .number)
                            .frame(width: 70)
                        Text("Maximum minutes")
                        TextField("0", value: $draft.maximumMinutes, format: .number)
                            .frame(width: 70)
                        Text("Per episode")
                        TextField("0", value: $draft.maximumPerEpisode, format: .number)
                            .frame(width: 70)
                    }
                    .textFieldStyle(.roundedBorder)
                    Text("Use 0 for no time limit or no limit per episode. Pinned chapters come first.")
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle("Include music", isOn: $draft.includeMusic)
                    Toggle("Refresh automatically", isOn: $draft.automaticRefresh)
                    Divider()
                    preview
                }
                .padding(.trailing, 4)
            }
            HStack {
                Spacer()
                Button("Cancel", action: cancel)
                Button("Save Smart Playlist") {
                    if model.save(draft) != nil { saved() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.loadFailed)
            }
        }
        .padding(.leading, 10)
    }

    @ViewBuilder
    private var preview: some View {
        switch Result(catching: { try model.preview(draft) }) {
        case .success(let items):
            VStack(alignment: .leading, spacing: 6) {
                Text("Preview: \(items.count) chapters, \(ChapterInsights.duration(items.reduce(0) { $0 + $1.duration }))")
                    .font(.headline)
                ForEach(items.prefix(30)) { item in
                    HStack {
                        Text(item.title)
                        Spacer()
                        Text(item.episodeTitle).foregroundStyle(.secondary)
                    }
                    .font(.caption)
                    .lineLimit(1)
                }
                if items.count > 30 {
                    Text("And \(items.count - 30) more").font(.caption).foregroundStyle(.secondary)
                }
            }
        case .failure(let error):
            Text(error.localizedDescription).font(.caption).foregroundStyle(.orange)
        }
    }
}
