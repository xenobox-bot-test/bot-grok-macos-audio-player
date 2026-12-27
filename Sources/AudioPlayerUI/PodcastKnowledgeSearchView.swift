import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

struct PodcastKnowledgeSearchLauncherButton: View {
    @ObservedObject var player: PlayerViewModel
    @State private var presented = false

    var body: some View {
        Button {
            player.chapterPlaylists.knowledgeSearch.connect(player: player)
            presented = true
        } label: {
            Label("Search Library", systemImage: "text.magnifyingglass")
        }
        .help("Search episodes, chapters, notes, transcripts, and saved clips")
        .accessibilityIdentifier("openPodcastKnowledgeSearch")
        .sheet(isPresented: $presented) {
            PodcastKnowledgeSearchView(
                player: player,
                model: player.chapterPlaylists.knowledgeSearch,
                close: { presented = false }
            )
        }
    }
}

struct PodcastKnowledgeSearchView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastKnowledgeSearchModel
    let close: () -> Void

    @State private var savingSearch = false
    @State private var searchName = ""
    @State private var renaming: KnowledgeSavedSearch?
    @State private var notebookPresented = false
    @State private var confirmingRecovery = false
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Search Library").font(.title2.weight(.semibold))
                Spacer()
                Button {
                    model.rebuildIndex(refreshTranscripts: true)
                    model.searchNow()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                exportMenu
                Button("Done") {
                    if !model.loadFailed && !model.recordSearch() { return }
                    close()
                }
                .keyboardShortcut(.cancelAction)
            }
            searchBar
            filters
            messages
            HSplitView {
                sidebar.frame(minWidth: 190, idealWidth: 220, maxWidth: 290)
                resultList.frame(minWidth: 300, idealWidth: 380)
                details.frame(minWidth: 270, idealWidth: 320)
            }
            HStack {
                if model.isSearching {
                    ProgressView().controlSize(.small)
                    Text("Searching…")
                } else {
                    Text("\(model.results.count) results · \(model.indexedCount) indexed items")
                }
                Spacer()
                if let status = model.statusText {
                    Text(status).lineLimit(1)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(minWidth: 900, minHeight: 600)
        .onAppear {
            model.rebuildIndex()
            model.searchNow()
            searchFocused = true
        }
        .onChange(of: model.query) { _ in
            model.scheduleSearch()
        }
        .onDisappear { model.cancelSearch() }
        .sheet(isPresented: $notebookPresented, onDismiss: {
            model.rebuildIndex()
            model.searchNow()
        }) {
            ChapterNotebookView(
                player: player,
                model: player.chapterPlaylists.notebook,
                close: { notebookPresented = false }
            )
        }
        .alert("Save Search", isPresented: $savingSearch) {
            TextField("Search name", text: $searchName)
            Button("Cancel", role: .cancel) {}
            Button("Save") { model.saveCurrentSearch(name: searchName) }
        }
        .alert(
            "Rename Saved Search",
            isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
            presenting: renaming
        ) { saved in
            TextField("Search name", text: $searchName)
            Button("Cancel", role: .cancel) { renaming = nil }
            Button("Save") {
                model.renameSavedSearch(saved.id, to: searchName)
                renaming = nil
            }
        }
        .alert("Recover saved searches?", isPresented: $confirmingRecovery) {
            Button("Cancel", role: .cancel) {}
            Button("Recover", role: .destructive) { model.recoverUnreadableSearches() }
        } message: {
            Text("The unreadable file will be backed up and saved searches will be reset.")
        }
    }

    private var searchBar: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search words, \"exact phrases\", #tags, or -excluded words", text: $model.query.text)
                .textFieldStyle(.roundedBorder)
                .focused($searchFocused)
                .onSubmit {
                    model.showingQuotes = false
                    model.searchNow(record: true)
                }
            if !model.query.text.isEmpty {
                Button {
                    model.query.text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.borderless)
                .help("Clear search text")
            }
            Button {
                searchName = String(model.query.text.prefix(120))
                savingSearch = true
            } label: {
                Label("Save Search", systemImage: "pin")
            }
            .disabled(model.query.isEmpty || model.loadFailed)
        }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Button("All") { model.query.kinds = [] }
                        .disabled(model.query.kinds.isEmpty)
                    ForEach(KnowledgeKind.allCases) { kind in
                        Toggle(isOn: Binding(
                            get: { model.query.kinds.contains(kind) },
                            set: { _ in model.toggleKind(kind) }
                        )) {
                            Label(kind.title, systemImage: kind.systemImage)
                        }
                        .toggleStyle(.button)
                    }
                }
            }
            HStack {
                Picker("Episode", selection: $model.query.trackID) {
                    Text("All Episodes").tag(UUID?.none)
                    ForEach(model.episodes) { episode in
                        Text(episode.title).tag(Optional(episode.id))
                    }
                }
                Picker("Show", selection: $model.query.show) {
                    Text("All Shows").tag("")
                    ForEach(model.shows, id: \.self) { Text($0).tag($0) }
                }
                Picker("Tag", selection: $model.query.tag) {
                    Text("All Tags").tag("")
                    ForEach(model.tags, id: \.self) { Text($0).tag($0) }
                }
                Picker("Sort", selection: $model.query.sort) {
                    ForEach(KnowledgeSort.allCases) { Text($0.title).tag($0) }
                }
            }
            HStack(spacing: 14) {
                Toggle("Allow spelling mistakes", isOn: $model.query.fuzzy)
                Toggle("Match any word", isOn: $model.query.matchAny)
                Toggle("Include archived episodes", isOn: $model.query.includeArchived)
                Toggle("Unresolved questions only", isOn: $model.query.unresolvedOnly)
                Spacer()
                Button("Reset Filters") { model.clearQuery() }
            }
            .toggleStyle(.checkbox)
        }
        .controlSize(.small)
    }

    @ViewBuilder
    private var messages: some View {
        if let error = model.errorText {
            HStack {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                Spacer()
                Button("Dismiss") { model.dismissError() }
            }
        }
        if model.loadFailed {
            Button("Recover Saved Searches") { confirmingRecovery = true }
        }
        if !model.warnings.isEmpty {
            DisclosureGroup("\(model.warnings.count) indexing warnings") {
                ForEach(Array(model.warnings.enumerated()), id: \.offset) { item in
                    Text(item.element).font(.caption).foregroundStyle(.orange)
                }
            }
            .font(.caption)
        }
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    model.showingQuotes = false
                } label: {
                    Label("Search Results", systemImage: "magnifyingglass")
                }
                Button {
                    model.showingQuotes = true
                    model.selectedID = nil
                } label: {
                    Label("Saved Quotes (\(model.state.quotes.count))", systemImage: "quote.bubble")
                }
                Divider()
                Text("Saved Searches").font(.headline)
                if model.savedSearches.isEmpty {
                    Text("No saved searches").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(model.savedSearches) { saved in
                    Button {
                        model.useSavedSearch(saved.id)
                    } label: {
                        Label(saved.name, systemImage: saved.pinned ? "pin.fill" : "magnifyingglass")
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(saved.pinned ? "Unpin" : "Pin") { model.togglePin(saved.id) }
                        Button("Rename…") {
                            searchName = saved.name
                            renaming = saved
                        }
                        Button("Replace with Current Search") { model.updateSavedSearch(saved.id) }
                        Divider()
                        Button("Delete", role: .destructive) { model.deleteSavedSearch(saved.id) }
                    }
                }
                Divider()
                HStack {
                    Text("Recent Searches").font(.headline)
                    Spacer()
                    if !model.state.recent.isEmpty {
                        Button("Clear") { model.clearHistory() }
                            .buttonStyle(.borderless)
                    }
                }
                ForEach(model.state.recent) { recent in
                    Button {
                        model.useRecent(recent.id)
                    } label: {
                        Text(recentLabel(recent.query))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Remove") { model.removeRecent(recent.id) }
                    }
                }
                Toggle("Remember search history", isOn: Binding(
                    get: { model.state.rememberHistory },
                    set: { model.setRememberHistory($0) }
                ))
                .toggleStyle(.checkbox)
                .font(.caption)
                .disabled(model.loadFailed)
            }
            .padding(.trailing, 8)
        }
    }

    private func recentLabel(_ query: KnowledgeQuery) -> String {
        let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { return text }
        if !query.tag.isEmpty { return "#" + query.tag }
        if !query.show.isEmpty { return query.show }
        if !query.kinds.isEmpty { return query.kinds.map { $0.title }.joined(separator: ", ") }
        return "Filtered search"
    }

    @ViewBuilder
    private var resultList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 5) {
                if model.showingQuotes {
                    if model.state.quotes.isEmpty {
                        Text("Save quotes to collect passages from different episodes.")
                            .foregroundStyle(.secondary).padding()
                    }
                    ForEach(model.state.quotes) { quote in
                        resultRow(KnowledgeResult(
                            document: quote.document,
                            score: 0,
                            excerpt: KnowledgeSearch.excerpt(
                                quote.document.text.isEmpty ? quote.document.title : quote.document.text,
                                terms: []
                            ),
                            matchedTerms: []
                        ))
                    }
                } else {
                    if model.results.isEmpty && !model.isSearching {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("No results").font(.headline)
                            Text("Try fewer filters, enable spelling mistakes, or refresh the index.")
                                .foregroundStyle(.secondary)
                        }
                        .padding()
                    }
                    ForEach(model.results) { result in
                        resultRow(result)
                    }
                }
            }
            .padding(.horizontal, 8)
        }
    }

    private func resultRow(_ result: KnowledgeResult) -> some View {
        HStack(alignment: .top, spacing: 6) {
            if !model.showingQuotes {
                Toggle("", isOn: Binding(
                    get: { model.selectedForExport.contains(result.id) },
                    set: { selected in
                        if selected { model.selectedForExport.insert(result.id) }
                        else { model.selectedForExport.remove(result.id) }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .help("Select for export")
            }
            Button {
                model.selectedID = result.id
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Image(systemName: result.document.kind.systemImage)
                        Text(result.document.title).fontWeight(.medium).lineLimit(2)
                        Spacer()
                    }
                    Text(location(result.document))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if !result.document.text.isEmpty {
                        Text(highlighted(result.excerpt, terms: result.matchedTerms))
                            .font(.callout)
                            .lineLimit(3)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(model.selectedID == result.id ? Color.accentColor.opacity(0.16) : Color.clear)
        )
    }

    @ViewBuilder
    private var details: some View {
        if let result = model.selectedResult {
            let document = result.document
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Group {
                        Label(document.kind.title, systemImage: document.kind.systemImage)
                            .font(.caption).foregroundStyle(.secondary)
                        Text(document.title).font(.title3.weight(.semibold))
                        Text(location(document)).foregroundStyle(.secondary)
                        if document.archived {
                            Label("Archived or hidden episode", systemImage: "archivebox")
                                .font(.caption).foregroundStyle(.orange)
                    }
                    if !document.text.isEmpty {
                        Text(highlighted(document.text, terms: result.matchedTerms))
                            .textSelection(.enabled)
                    }
                    if !document.tags.isEmpty {
                        Text(document.tags.map { "#" + $0 }.joined(separator: " "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    }
                    Divider()
                    Group {
                        Button {
                            model.play(document)
                        } label: {
                            Label("Play from This Time", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canPlay(document))
                    if !model.canPlay(document) {
                        Text("The audio for this result is not available.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if document.noteID != nil {
                        Button {
                            if model.openNote(document) { notebookPresented = true }
                        } label: {
                            Label("Open in Notebook", systemImage: "note.text")
                        }
                    } else if document.trackID != nil {
                        Button {
                            if model.createNote(from: document) { notebookPresented = true }
                        } label: {
                            Label("Save as Notebook Highlight", systemImage: "highlighter")
                        }
                    }
                    Button {
                        model.toggleQuote(document)
                    } label: {
                        Label(
                            model.isSavedQuote(document) ? "Remove Saved Quote" : "Save Quote",
                            systemImage: model.isSavedQuote(document) ? "bookmark.slash" : "bookmark"
                        )
                    }
                    .disabled(model.loadFailed)
                    Button {
                        model.copyCitation(document)
                    } label: {
                        Label("Copy Quote", systemImage: "doc.on.doc")
                    }
                    }
                    if let quote = model.state.quotes.first(where: { $0.document.id == document.id }) {
                        KnowledgeQuoteComment(model: model, quote: quote)
                            .id(quote.id)
                    }
                }
                .padding(.leading, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack {
                Spacer()
                Text("Select a result to read, play, or save it.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var exportMenu: some View {
        Menu {
            ForEach(KnowledgeExportFormat.allCases) { format in
                Button("Export as \(format.title)…") { export(format) }
            }
        } label: {
            Label(
                !model.showingQuotes && !model.selectedForExport.isEmpty
                    ? "Export Selected (\(model.selectedForExport.count))"
                    : "Export",
                systemImage: "square.and.arrow.up"
            )
        }
        .fixedSize()
        .disabled(model.showingQuotes ? model.state.quotes.isEmpty : model.results.isEmpty)
    }

    private func location(_ document: KnowledgeDocument) -> String {
        var parts: [String] = []
        if !document.episodeTitle.isEmpty { parts.append(document.episodeTitle) }
        if let position = document.position { parts.append(PracticeTime.format(position)) }
        return parts.joined(separator: " · ")
    }

    private func highlighted(_ text: String, terms: [String]) -> AttributedString {
        var result = AttributedString(text)
        for term in terms where !term.isEmpty {
            var start = text.startIndex
            while start < text.endIndex,
                  let range = text.range(
                    of: term,
                    options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                    range: start..<text.endIndex
                  ) {
                if let lower = AttributedString.Index(range.lowerBound, within: result),
                   let upper = AttributedString.Index(range.upperBound, within: result) {
                    result[lower..<upper].backgroundColor = Color.yellow.opacity(0.35)
                }
                start = range.upperBound
            }
        }
        return result
    }

    private func export(_ format: KnowledgeExportFormat) {
        let panel = NSSavePanel()
        if let type = UTType(filenameExtension: format.fileExtension) {
            panel.allowedContentTypes = [type]
        }
        panel.nameFieldStringValue = (model.showingQuotes ? "Saved Quotes" : "Podcast Search Results") + "." + format.fileExtension
        if panel.runModal() == .OK, let url = panel.url {
            if !model.loadFailed { model.setExportFormat(format) }
            model.export(to: url, format: format)
        }
    }
}

private struct KnowledgeQuoteComment: View {
    @ObservedObject var model: PodcastKnowledgeSearchModel
    let quote: KnowledgeSavedQuote
    @State private var comment = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Comment").font(.headline)
            TextEditor(text: $comment)
                .frame(minHeight: 60)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
            Button("Save Comment") {
                model.setQuoteComment(quote.id, comment: comment)
            }
            .disabled(comment == quote.comment || model.loadFailed)
        }
        .onAppear { comment = quote.comment }
    }
}
