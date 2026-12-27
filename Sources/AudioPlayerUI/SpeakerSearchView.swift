import SwiftUI
import AudioPlayerCore

public struct SpeakerSearchView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var search: SpeakerSearchModel
    @ObservedObject private var speakerMap: SpeakerMapModel
    private let onClose: () -> Void

    @State private var searchName = ""
    @State private var aliasDraft: SpeakerAliasGroup?
    @State private var aliasesText = ""
    @State private var renaming: SavedSpeakerSearch?
    @State private var renamed = ""

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.search = model.speakerSearch
        self.speakerMap = model.speakerMap
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            SpeakerToolMessages(storage: search.storage, speakerMap: speakerMap) {
                _ = search.recover()
            }
            Divider()
            HStack(alignment: .top, spacing: 14) {
                sidebar.frame(width: 260)
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    filters
                    resultsList
                }
            }
            Divider()
            SpeakerSequenceControls(playback: search.playback, tracks: search.tracks)
            if let status = search.storage.statusText {
                Text(status).font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(18)
        .frame(minWidth: 900, idealWidth: 1040, minHeight: 640, idealHeight: 740)
        .onAppear { search.open(player: model) }
        .onDisappear { search.close() }
        .sheet(item: $aliasDraft) { group in
            aliasEditor(group)
        }
        .sheet(item: $renaming) { item in
            VStack(alignment: .leading, spacing: 12) {
                Text("Rename Saved Search").font(.headline)
                TextField("Name", text: $renamed)
                if let error = search.storage.errorText {
                    Text(error).foregroundColor(.red)
                }
                HStack {
                    Spacer()
                    Button("Cancel") { renaming = nil }
                    Button("Save") {
                        if search.renameSearch(item.id, to: renamed) { renaming = nil }
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(width: 400)
        }
    }

    private var header: some View {
        HStack {
            Label("Speaker Search Across Episodes", systemImage: "person.2.wave.2").font(.title2.bold())
            Spacer()
            Button("Undo") { _ = search.undo() }
                .disabled(search.storage.undoStack.isEmpty || search.storage.loadFailed)
            Button("Export Markdown…") {
                if let url = SpeakerToolExportPanel.choose(name: "Speaker Search") {
                    _ = search.export(to: url)
                }
            }
            .disabled(search.results.isEmpty || search.storage.loadFailed)
            Button("Done") {
                search.close()
                onClose()
            }
            .keyboardShortcut(.cancelAction)
        }
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Speakers").font(.headline)
                    Spacer()
                    Button("All") { search.query.speakers = [] }
                        .disabled(search.query.speakers.isEmpty)
                }
                if search.summaries.isEmpty {
                    Text("Add or import speaker turns in Speaker Map to search across episodes.")
                        .foregroundColor(.secondary)
                }
                ForEach(search.summaries) { summary in
                    Toggle(isOn: Binding(
                        get: { search.isSelected(summary.name) },
                        set: { _ in search.toggleSpeaker(summary.name) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(summary.name)
                            Text("\(summary.episodeCount) episodes · \(summary.turnCount) turns · \(SpeakerMapTime.format(summary.duration))")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                    .toggleStyle(.checkbox)
                }
                Divider()
                HStack {
                    Text("Alternative Names").font(.headline)
                    Spacer()
                    Button("Add…") {
                        aliasesText = ""
                        search.storage.dismissError()
                        aliasDraft = SpeakerAliasGroup(name: "", aliases: [])
                    }
                    .disabled(search.storage.loadFailed)
                }
                ForEach(search.storage.saved.aliases) { group in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(group.name).bold()
                        Text(group.aliases.joined(separator: ", ")).font(.caption).foregroundColor(.secondary)
                        HStack {
                            Button("Edit") {
                                aliasesText = group.aliases.joined(separator: "\n")
                                search.storage.dismissError()
                                aliasDraft = group
                            }
                            Button("Remove") { _ = search.deleteAlias(group.id) }
                        }
                        .disabled(search.storage.loadFailed)
                    }
                }
                Divider()
                savedSearches
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var savedSearches: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Saved Searches").font(.headline)
            TextField("Search name", text: $searchName)
            HStack {
                Button("Save Search") {
                    if search.saveSearch(name: searchName) { searchName = "" }
                }
                Button("Replace") {
                    if search.saveSearch(name: searchName, replacing: true) { searchName = "" }
                }
                .disabled(!search.storage.saved.searches.contains {
                    SpeakerToolText.key($0.name) == SpeakerToolText.key(searchName)
                })
            }
            .disabled(search.storage.loadFailed || search.searchError != nil)
            ForEach(search.storage.saved.searches) { item in
                VStack(alignment: .leading, spacing: 3) {
                    Button(item.name) { search.applySearch(item.id) }
                        .buttonStyle(.link)
                    HStack {
                        Button("Rename") {
                            renamed = item.name
                            search.storage.dismissError()
                            renaming = item
                        }
                        Button("Delete") { _ = search.deleteSearch(item.id) }
                    }
                    .font(.caption)
                    .disabled(search.storage.loadFailed)
                }
            }
        }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Search words, phrases in quotes, or -excluded words", text: $search.query.text)
                    .textFieldStyle(.roundedBorder)
                Button("Reset") { search.query = SpeakerSearchQuery() }
            }
            HStack {
                Picker("Episode", selection: $search.query.episodeID) {
                    Text("All episodes").tag(UUID?.none)
                    ForEach(search.tracks) { track in
                        Text(track.title).tag(Optional(track.id))
                    }
                    if let episode = search.query.episodeID, !search.tracks.contains(where: { $0.id == episode }) {
                        Text("Missing episode").tag(Optional(episode))
                    }
                }
                TextField("Show or artist", text: $search.query.show)
                    .textFieldStyle(.roundedBorder)
            }
            HStack {
                Picker("Order", selection: $search.query.order) {
                    ForEach(SpeakerSearchOrder.allCases) { order in
                        Text(order.title).tag(order)
                    }
                }
                Stepper(
                    "Minimum \(Int(search.query.minimumDuration)) sec",
                    value: $search.query.minimumDuration,
                    in: 0...3600,
                    step: 5
                )
            }
            Toggle("Include the preceding speaker's turn for context", isOn: $search.query.includeContext)
            if let error = search.searchError {
                Text(error).foregroundColor(.red)
            }
            playbackActions
        }
    }

    private var playbackActions: some View {
        HStack {
            let results = search.results
            let duration = results.reduce(0.0) { $0 + $1.turn.duration }
            Text("\(results.count) turns · \(SpeakerMapTime.format(min(duration, 1_000_000)))")
                .foregroundColor(.secondary)
            Spacer()
            if search.storage.saved.checkpoint != nil && search.playback.active == nil {
                Button("Resume Saved Position") { _ = search.resume() }
                    .disabled(search.sourceFailed || search.storage.loadFailed)
                Button("Forget Position") { _ = search.discardCheckpoint() }
                    .disabled(search.storage.loadFailed)
            }
            Button("Play All Results") { _ = search.play() }
                .disabled(results.isEmpty)
        }
    }

    private var resultsList: some View {
        let results = search.results
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if results.isEmpty {
                    Text(search.map.turns.isEmpty ? "No speaker turns have been saved yet" : "No speaker turns match these filters")
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                }
                ForEach(results) { result in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(result.speaker).font(.headline)
                            if SpeakerToolText.key(result.speaker) != result.turn.speakerKey {
                                Text("as \(result.turn.speaker)").font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            Text("\(SpeakerMapTime.format(result.turn.start))–\(SpeakerMapTime.format(result.turn.end))")
                                .monospacedDigit()
                        }
                        Text(result.episodeTitle).font(.caption).foregroundColor(.secondary)
                        if !result.turn.text.isEmpty {
                            Text(result.turn.text).textSelection(.enabled)
                        }
                        HStack {
                            if let reason = result.unavailableReason {
                                Text(reason).font(.caption).foregroundColor(.orange)
                            }
                            Spacer()
                            Button("Play Turn") { _ = search.play(from: result.id, onlyOne: true) }
                                .disabled(result.unavailableReason != nil)
                            Button("Play from Here") { _ = search.play(from: result.id) }
                        }
                    }
                    .padding(10)
                    .background(Color.secondary.opacity(search.playback.active?.id == result.id ? 0.18 : 0.06))
                    .cornerRadius(8)
                }
            }
        }
    }

    private func aliasEditor(_ group: SpeakerAliasGroup) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Combine Names for One Speaker").font(.headline)
            TextField("Display name", text: Binding(
                get: { aliasDraft?.name ?? "" },
                set: { aliasDraft?.name = $0 }
            ))
            Text("Alternative names, one per line")
            TextEditor(text: $aliasesText)
                .frame(height: 140)
                .border(Color.secondary.opacity(0.3))
            Text("The original speaker map stays unchanged.").font(.caption).foregroundColor(.secondary)
            if let error = search.storage.errorText {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") {
                    aliasDraft = nil
                    search.storage.dismissError()
                }
                Button("Save") {
                    if search.saveAlias(id: group.id, name: aliasDraft?.name ?? "", aliasesText: aliasesText) {
                        aliasDraft = nil
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}
