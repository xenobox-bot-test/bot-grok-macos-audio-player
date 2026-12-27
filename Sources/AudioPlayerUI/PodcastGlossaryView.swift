import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

public struct PodcastGlossaryView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var glossary: PodcastGlossaryModel
    private let onClose: () -> Void
    @State private var referenceTrackID: UUID?
    @State private var referenceTime = "0:00"
    @State private var mergeTarget: UUID?
    @State private var exportFormat: PodcastGlossaryExportFormat = .markdown
    @State private var confirmsDelete = false
    @State private var confirmsRecovery = false

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.glossary = model.podcastGlossary
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Pronunciation & Glossary").font(.title2.bold())
                Spacer()
                Button("Undo") { _ = glossary.undo() }
                    .disabled(glossary.undoStack.isEmpty || glossary.loadFailed)
                Button("Import Backup") { importBackup() }
                    .disabled(glossary.loadFailed || glossary.draft != nil)
                Button("New Term") { glossary.beginNew() }
                    .disabled(glossary.loadFailed || glossary.draft != nil)
                Button("Done") {
                    glossary.stopSpeaking()
                    onClose()
                }
                .keyboardShortcut(.cancelAction)
                .disabled(glossary.draft != nil)
            }
            if let error = glossary.errorText {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundColor(.red)
                    Spacer()
                    if glossary.loadFailed {
                        Button("Retry") { glossary.reload() }
                        Button("Recover") { confirmsRecovery = true }
                    } else {
                        Button("Dismiss") { glossary.dismissError() }
                    }
                }
            }
            filters
            Divider()
            HSplitView {
                entryList
                    .frame(minWidth: 230, idealWidth: 280)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if glossary.draft != nil {
                            editor
                        } else if let entry = glossary.selected {
                            detail(entry)
                        } else {
                            Text("Save unfamiliar words, names and places you hear in podcasts")
                                .foregroundColor(.secondary)
                                .padding()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                }
                .frame(minWidth: 380)
            }
            Divider()
            HStack {
                Text("\(glossary.visibleEntries.count) of \(glossary.saved.entries.count) terms")
                    .foregroundColor(.secondary)
                if let status = glossary.statusText {
                    Text(status).foregroundColor(.secondary).lineLimit(1)
                }
                Spacer()
                Picker("Export", selection: $exportFormat) {
                    ForEach(PodcastGlossaryExportFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                .frame(width: 210)
                Button("Export…") { exportGlossary() }
                    .disabled(glossary.loadFailed)
            }
        }
        .padding(16)
        .frame(minWidth: 760, idealWidth: 900, minHeight: 540, idealHeight: 650)
        .onAppear {
            glossary.open(player: model)
            if referenceTrackID == nil {
                referenceTrackID = model.currentTrack?.id ?? model.portableToolTracks.first?.id
            }
        }
        .onDisappear { glossary.stopSpeaking() }
        .interactiveDismissDisabled(glossary.draft != nil)
        .confirmationDialog("Delete this glossary entry?", isPresented: $confirmsDelete) {
            Button("Delete", role: .destructive) {
                if let id = glossary.selectedID { _ = glossary.delete(id) }
            }
        }
        .confirmationDialog("Recover the glossary?", isPresented: $confirmsRecovery) {
            Button("Preserve Unreadable Data and Recover", role: .destructive) { _ = glossary.recover() }
        } message: {
            Text("If the saved glossary cannot be read, it will be copied to a backup and a new glossary will be started")
        }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Search terms, pronunciations, definitions or episodes", text: $glossary.filter.query)
                    .textFieldStyle(.roundedBorder)
                Button("Clear Filters") { glossary.filter = PodcastGlossaryFilter() }
            }
            HStack {
                Picker("Show", selection: $glossary.filter.show) {
                    Text("All Shows").tag(String?.none)
                    ForEach(glossary.saved.shows, id: \.self) { show in
                        Text(show).tag(Optional(show))
                    }
                }
                Picker("Category", selection: $glossary.filter.category) {
                    Text("All Categories").tag(PodcastGlossaryCategory?.none)
                    ForEach(PodcastGlossaryCategory.allCases) { category in
                        Text(category.title).tag(Optional(category))
                    }
                }
                Picker("Sort", selection: $glossary.filter.sort) {
                    ForEach(PodcastGlossarySort.allCases) { sort in
                        Text(sort.title).tag(sort)
                    }
                }
            }
            HStack {
                Toggle("Favorites", isOn: $glossary.filter.favoritesOnly)
                Toggle("Missing Pronunciation", isOn: $glossary.filter.missingPronunciation)
                Toggle("Current Episode", isOn: Binding(
                    get: { glossary.filter.trackID != nil },
                    set: { glossary.filter.trackID = $0 ? model.currentTrack?.id : nil }
                ))
                .disabled(model.currentTrack == nil && glossary.filter.trackID == nil)
            }
            .toggleStyle(.checkbox)
        }
    }

    private var entryList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                if glossary.visibleEntries.isEmpty {
                    Text(glossary.saved.entries.isEmpty ? "No terms saved yet" : "No terms match these filters")
                        .foregroundColor(.secondary)
                        .padding(8)
                }
                ForEach(glossary.visibleEntries) { entry in
                    Button {
                        glossary.select(entry.id)
                        mergeTarget = nil
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(entry.term).font(.headline)
                                Spacer()
                                if entry.favorite {
                                    Image(systemName: "star.fill").foregroundColor(.yellow)
                                }
                            }
                            if !entry.phonetic.isEmpty {
                                Text(entry.phonetic).font(.subheadline).foregroundColor(.secondary)
                            }
                            Text(entry.definition).lineLimit(2).font(.caption)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(glossary.selectedID == entry.id ? Color.accentColor.opacity(0.15) : Color.clear)
                        .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                    .disabled(glossary.draft != nil)
                }
            }
        }
    }

    private func field<Value>(_ keyPath: WritableKeyPath<PodcastGlossaryEntry, Value>, fallback: Value) -> Binding<Value> {
        Binding(
            get: { glossary.draft?[keyPath: keyPath] ?? fallback },
            set: { value in glossary.draft?[keyPath: keyPath] = value }
        )
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Term or name", text: field(\.term, fallback: ""))
            TextField("Phonetic spelling, for example SOH-kruh-teez", text: field(\.phonetic, fallback: ""))
            HStack {
                Picker("Category", selection: field(\.category, fallback: .term)) {
                    ForEach(PodcastGlossaryCategory.allCases) { category in
                        Text(category.title).tag(category)
                    }
                }
                TextField("Language code", text: field(\.language, fallback: "en-US"))
                    .frame(width: 130)
            }
            Text("Definition").font(.headline)
            TextEditor(text: field(\.definition, fallback: ""))
                .frame(minHeight: 90)
                .border(Color.secondary.opacity(0.3))
            Text("Context").font(.headline)
            TextEditor(text: field(\.context, fallback: ""))
                .frame(minHeight: 65)
                .border(Color.secondary.opacity(0.3))
            TextField("Show tags, separated by commas", text: $glossary.draftShows)
            Toggle("Favorite", isOn: field(\.favorite, fallback: false))
            if let draft = glossary.draft {
                references(draft)
                referenceControls(draft.id)
            }
            HStack {
                Button("Speak Term") {
                    if let draft = glossary.draft { _ = glossary.speak(draft) }
                }
                Spacer()
                Button("Cancel") { glossary.cancelDraft() }
                Button("Save") { _ = glossary.saveDraft() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(glossary.loadFailed)
            }
        }
        .textFieldStyle(.roundedBorder)
    }

    private func detail(_ entry: PodcastGlossaryEntry) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(entry.term).font(.title.bold()).textSelection(.enabled)
                Spacer()
                Button {
                    _ = glossary.toggleFavorite(entry.id)
                } label: {
                    Image(systemName: entry.favorite ? "star.fill" : "star")
                }
                .help(entry.favorite ? "Remove from favorites" : "Add to favorites")
            }
            if !entry.phonetic.isEmpty {
                Text(entry.phonetic).font(.title3).textSelection(.enabled)
            }
            HStack {
                Text("\(entry.category.title), \(entry.language)").foregroundColor(.secondary)
                Spacer()
                Button("Speak Term") { _ = glossary.speak(entry) }
                Button("Stop Speech") { glossary.stopSpeaking() }
            }
            Text(entry.definition).textSelection(.enabled)
            if !entry.context.isEmpty {
                GroupBox("Context") {
                    Text(entry.context).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                }
            }
            if !entry.allShows.isEmpty {
                Text("Shows: " + entry.allShows.joined(separator: ", ")).foregroundColor(.secondary)
            }
            Divider()
            references(entry)
            referenceControls(entry.id)
            Divider()
            HStack {
                Button("Edit") { glossary.beginEditing(entry.id) }
                Button("Delete", role: .destructive) { confirmsDelete = true }
            }
            if glossary.saved.entries.count > 1 {
                HStack {
                    Picker("Merge this term into", selection: $mergeTarget) {
                        Text("Choose a term").tag(UUID?.none)
                        ForEach(glossary.saved.entries.filter { $0.id != entry.id }) { other in
                            Text(other.term).tag(Optional(other.id))
                        }
                    }
                    Button("Merge") {
                        if let target = mergeTarget, glossary.merge(entry.id, into: target) {
                            mergeTarget = nil
                        }
                    }
                    .disabled(mergeTarget == nil)
                }
            }
        }
    }

    private func references(_ entry: PodcastGlossaryEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Episode References").font(.headline)
            if entry.sources.isEmpty {
                Text("No episode references").foregroundColor(.secondary)
            }
            ForEach(entry.sources) { source in
                HStack {
                    VStack(alignment: .leading) {
                        Text(source.episodeTitle)
                        Text("\(source.show), \(PodcastGlossaryText.timestamp(source.timestamp))")
                            .font(.caption).foregroundColor(.secondary)
                        if !glossary.isAvailable(source) {
                            Text("Episode unavailable").font(.caption).foregroundColor(.orange)
                        }
                    }
                    Spacer()
                    Button {
                        _ = glossary.play(source)
                    } label: {
                        Image(systemName: "play.circle")
                    }
                    .help("Play from this moment")
                    .disabled(!glossary.isAvailable(source))
                    Button {
                        _ = glossary.removeReference(source.id, from: entry.id)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .help("Remove reference")
                }
            }
        }
    }

    private func referenceControls(_ id: UUID) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Episode", selection: $referenceTrackID) {
                Text("Choose an episode").tag(UUID?.none)
                ForEach(glossary.tracks) { track in
                    Text(track.title).tag(Optional(track.id))
                }
            }
            HStack {
                TextField("Time", text: $referenceTime)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 100)
                Button("Add Reference") {
                    _ = glossary.addReference(to: id, trackID: referenceTrackID, timeText: referenceTime)
                }
                .disabled(referenceTrackID == nil)
                Button("Add Current Moment") {
                    _ = glossary.addReference(to: id, trackID: model.currentTrack?.id, timeText: nil)
                }
                .disabled(model.currentTrack == nil)
            }
        }
    }

    private func importBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            _ = glossary.importBackup(from: url)
        }
    }

    private func exportGlossary() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Podcast Glossary." + exportFormat.fileExtension
        if let type = UTType(filenameExtension: exportFormat.fileExtension) {
            panel.allowedContentTypes = [type]
        }
        if panel.runModal() == .OK, let url = panel.url {
            _ = glossary.export(to: url, format: exportFormat)
        }
    }
}
