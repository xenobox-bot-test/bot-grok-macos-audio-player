import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

private enum PodcastReadingTab: String, CaseIterable, Identifiable {
    case library = "Reading List"
    case transcripts = "Transcripts"
    var id: String { rawValue }
}

public struct PodcastReadingListView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var reading: PodcastReadingListModel
    private let onClose: () -> Void

    @State private var tab: PodcastReadingTab = .library
    @State private var captureTrack: UUID?
    @State private var confirmsRecovery = false
    @State private var chosenSuggestions: Set<UUID> = []
    @State private var transcriptSearch = ""

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.reading = model.podcastReadingList
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let error = reading.errorText {
                errorBanner(error)
            }
            Divider()
            if let draft = reading.draft {
                ScrollView {
                    PodcastReadingEditor(reading: reading, initial: draft)
                        .id(draft.id)
                        .padding(8)
                }
            } else {
                HStack(alignment: .top, spacing: 0) {
                    sidebar.frame(width: 245)
                    Divider()
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            Picker("View", selection: $tab) {
                                ForEach(PodcastReadingTab.allCases) { item in
                                    Text(item.rawValue).tag(item)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            switch tab {
                            case .library:
                                libraryContent
                            case .transcripts:
                                transcriptContent
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                    }
                }
            }
            if let status = reading.statusText {
                Text(status).font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(18)
        .frame(minWidth: 940, idealWidth: 1080, minHeight: 640, idealHeight: 740)
        .onAppear {
            reading.open(player: model)
            if captureTrack == nil {
                captureTrack = model.currentTrack?.id ?? reading.tracks.first?.id
            }
        }
        .interactiveDismissDisabled(reading.draft != nil)
        .confirmationDialog("Recover the saved reading list?", isPresented: $confirmsRecovery) {
            Button("Recover", role: .destructive) { _ = reading.recover() }
        } message: {
            Text("The previous backup will be restored if available. Unreadable data will be kept in a separate backup file.")
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Label("Podcast Reading List", systemImage: "books.vertical").font(.title2.bold())
                Text("Collect books, papers and articles recommended in your episodes and track what you read")
                    .font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            if model.currentTrack != nil {
                Button {
                    _ = model.togglePlayPause()
                } label: {
                    Label(model.isPlaying ? "Pause Audio" : "Play Audio", systemImage: model.isPlaying ? "pause.fill" : "play.fill")
                }
            }
            Button("Undo") { _ = reading.undo() }
                .disabled(reading.undoStack.isEmpty || !reading.canEdit)
            Button("Done", action: onClose)
                .keyboardShortcut(.cancelAction)
                .disabled(reading.draft != nil)
        }
    }

    private func errorBanner(_ error: String) -> some View {
        HStack {
            Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
            Spacer()
            if reading.loadFailed {
                Button("Retry") { reading.reload() }
                Button("Recover") { confirmsRecovery = true }
            } else {
                Button("Dismiss") { reading.dismissError() }
            }
        }
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Save Reading").font(.headline)
                Button {
                    _ = reading.beginCurrent()
                } label: {
                    Label("Save at Current Moment", systemImage: "book.closed")
                }
                .disabled(model.currentTrack == nil || !reading.canEdit)
                .accessibilityIdentifier("podcastReadingSaveCurrent")

                Picker("Episode", selection: $captureTrack) {
                    Text("Choose an episode").tag(UUID?.none)
                    ForEach(reading.tracks) { track in
                        Text(track.title).tag(Optional(track.id))
                    }
                }
                Button("Add Reading from Episode") {
                    _ = reading.beginNew(trackID: captureTrack)
                }
                .disabled(captureTrack == nil || !reading.canEdit)

                Divider()
                Text("Filters").font(.headline)
                TextField("Search titles, authors and notes", text: $reading.filter.search)
                    .accessibilityIdentifier("podcastReadingSearch")
                filters
                Button("Clear Filters") { reading.filter = ReadingFilter() }

                Divider()
                Menu("Export") {
                    Button("All Reading as Markdown") { export("md", filteredOnly: false) }
                    Button("All Reading as CSV") { export("csv", filteredOnly: false) }
                    Divider()
                    Button("Filtered Reading as Markdown") { export("md", filteredOnly: true) }
                    Button("Filtered Reading as CSV") { export("csv", filteredOnly: true) }
                }
                .disabled(reading.loadFailed || reading.saved.items.isEmpty)
            }
            .padding(.trailing, 12)
        }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Status", selection: $reading.filter.status) {
                Text("All statuses").tag(ReadingStatus?.none)
                ForEach(ReadingStatus.allCases) { status in
                    Text(status.rawValue).tag(Optional(status))
                }
            }
            Picker("Category", selection: $reading.filter.category) {
                Text("All categories").tag(ReadingCategory?.none)
                ForEach(ReadingCategory.allCases) { category in
                    Text(category.rawValue).tag(Optional(category))
                }
            }
            Picker("Type", selection: $reading.filter.kind) {
                Text("All types").tag(ReadingKind?.none)
                ForEach(ReadingKind.allCases) { kind in
                    Text(kind.rawValue).tag(Optional(kind))
                }
            }
            Picker("Rating", selection: $reading.filter.rating) {
                ForEach(ReadingRatingFilter.allCases) { rating in
                    Text(rating.rawValue).tag(rating)
                }
            }
            Picker("Episode", selection: $reading.filter.episodeID) {
                Text("All episodes").tag(UUID?.none)
                ForEach(reading.saved.episodes) { episode in
                    Text(episode.title).tag(Optional(episode.id))
                }
            }
            Picker("Sort", selection: $reading.filter.sort) {
                ForEach(ReadingSort.allCases) { sort in
                    Text(sort.rawValue).tag(sort)
                }
            }
        }
    }

    private var libraryContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                ForEach(ReadingStatus.allCases) { status in
                    Button {
                        reading.filter.status = reading.filter.status == status ? nil : status
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(reading.saved.items.filter { $0.status == status }.count)")
                                .font(.title2.bold())
                            Text(status.rawValue).font(.caption)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(Color.secondary.opacity(reading.filter.status == status ? 0.18 : 0.06))
                        .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                }
            }
            duplicateContent
            if reading.visibleItems.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(reading.saved.items.isEmpty ? "Your reading list is empty" : "No reading matches these filters")
                        .font(.headline)
                    Text("Save a recommendation at the current moment or find recommendations in episode transcripts.")
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 20)
            } else {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(reading.visibleItems) { item in
                        PodcastReadingCard(reading: reading, item: item)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var duplicateContent: some View {
        let pairs = reading.saved.duplicates
        if !pairs.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label("Possible duplicates", systemImage: "square.on.square").font(.headline)
                ForEach(pairs) { pair in
                    if let first = reading.saved.items.first(where: { $0.id == pair.first }),
                       let second = reading.saved.items.first(where: { $0.id == pair.second }) {
                        HStack {
                            Text("\(first.title) and \(second.title)")
                            Spacer()
                            Button("Merge") { _ = reading.merge(second.id, into: first.id) }
                                .disabled(!reading.canEdit)
                        }
                    }
                }
            }
            .padding(12)
            .background(Color.orange.opacity(0.1))
            .cornerRadius(8)
        }
    }

    private var transcriptContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("Find in Selected Episode") {
                    chosenSuggestions = []
                    _ = reading.scanTranscripts(trackID: captureTrack)
                }
                .disabled(captureTrack == nil || !reading.canEdit)
                Button("Find in All Episodes") {
                    chosenSuggestions = []
                    _ = reading.scanTranscripts(trackID: nil)
                }
                .disabled(!reading.canEdit)
                Spacer()
            }
            Text("Find books, papers and articles by looking for titles, authors and recommendations in transcripts.")
                .font(.caption).foregroundColor(.secondary)
            if !reading.suggestions.isEmpty {
                suggestionActions
                ForEach(reading.suggestions) { suggestion in
                    suggestionRow(suggestion)
                }
            }
            Divider()
            Text("Browse the selected episode's transcript").font(.headline)
            TextField("Search transcript", text: $transcriptSearch)
            transcriptLines
        }
    }

    private var suggestionActions: some View {
        HStack {
            Button("Select All") { chosenSuggestions = Set(reading.suggestions.map(\.id)) }
            Button("Select None") { chosenSuggestions = [] }
            Spacer()
            Button("Add Selected") {
                if reading.importSuggestions(chosenSuggestions) {
                    chosenSuggestions = []
                }
            }
            .disabled(!reading.canEdit || !reading.suggestions.contains(where: { chosenSuggestions.contains($0.id) }))
            Button("Add All") {
                if reading.importSuggestions(Set(reading.suggestions.map(\.id))) {
                    chosenSuggestions = []
                }
            }
            .disabled(!reading.canEdit)
        }
    }

    private func suggestionRow(_ suggestion: ReadingSuggestion) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Toggle(isOn: Binding<Bool>(
                    get: { chosenSuggestions.contains(suggestion.id) },
                    set: { selected in
                        if selected {
                            chosenSuggestions.insert(suggestion.id)
                        } else {
                            chosenSuggestions.remove(suggestion.id)
                        }
                    }
                )) {
                    Label(suggestion.item.title, systemImage: suggestion.item.kind.systemImage)
                        .font(.headline)
                }
                .toggleStyle(.checkbox)
                Spacer()
                Button("Review") { _ = reading.reviewSuggestion(suggestion.id) }
                    .disabled(!reading.canEdit)
                Button("Dismiss") {
                    reading.dismissSuggestion(suggestion.id)
                    chosenSuggestions.remove(suggestion.id)
                }
            }
            Text(details(for: suggestion.item)).font(.caption).foregroundColor(.secondary)
            if reading.saved.matchingIndex(for: suggestion.item) != nil {
                Text("Adds another episode mention to saved reading").font(.caption).foregroundColor(.secondary)
            }
            if let mention = suggestion.item.mentions.first {
                Text(mention.quote).textSelection(.enabled)
                HStack {
                    Button {
                        _ = reading.play(mention)
                    } label: {
                        Label("\(mention.source.episodeTitle) at \(PodcastGlossaryText.timestamp(mention.source.timestamp))", systemImage: "play.circle")
                    }
                    .buttonStyle(.link)
                    .disabled(!reading.isAvailable(mention.source))
                    if !mention.recommender.isEmpty {
                        Text("Recommended by \(mention.recommender)").font(.caption).foregroundColor(.secondary)
                    }
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.07))
        .cornerRadius(8)
    }

    private func details(for item: ReadingItem) -> String {
        [item.kind.rawValue, item.author, item.category.rawValue].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    @ViewBuilder
    private var transcriptLines: some View {
        if let captureTrack {
            let query = ReadingText.clean(transcriptSearch)
            let cues = reading.transcriptCues(for: captureTrack).filter {
                query.isEmpty || $0.text.localizedCaseInsensitiveContains(query)
            }
            if cues.isEmpty {
                Text("No transcript lines available").foregroundColor(.secondary)
            } else {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(cues) { cue in
                        HStack(alignment: .top) {
                            Text(PodcastGlossaryText.timestamp(cue.startTime))
                                .font(.caption.monospacedDigit()).foregroundColor(.secondary)
                                .frame(width: 58, alignment: .leading)
                            Text(cue.text).frame(maxWidth: .infinity, alignment: .leading)
                            Button("Save Reading") {
                                _ = reading.beginNew(trackID: captureTrack, timestamp: cue.startTime, quote: cue.text)
                            }
                            .disabled(!reading.canEdit)
                        }
                    }
                }
            }
        } else {
            Text("Choose an episode to browse its transcript").foregroundColor(.secondary)
        }
    }

    private func export(_ ext: String, filteredOnly: Bool) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: ext) ?? .plainText]
        panel.nameFieldStringValue = "Podcast Reading List.\(ext)"
        if panel.runModal() == .OK, let url = panel.url {
            _ = reading.export(to: url, filteredOnly: filteredOnly)
        }
    }
}
