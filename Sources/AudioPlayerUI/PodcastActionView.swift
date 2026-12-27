import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

private enum PodcastActionTab: String, CaseIterable, Identifiable {
    case actions = "Action Items"
    case transcripts = "Transcripts"
    var id: String { rawValue }
}

public struct PodcastActionView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var actions: PodcastActionModel
    private let onClose: () -> Void

    @State private var tab: PodcastActionTab = .actions
    @State private var captureTrack: UUID?
    @State private var quickTitle = ""
    @State private var confirmsRecovery = false
    @State private var confirmsBulkDelete = false
    @State private var chosenSuggestions: Set<UUID> = []
    @State private var transcriptSearch = ""
    @State private var showsWeeklyReview = false

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.actions = model.podcastActions
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let error = actions.errorText {
                errorBanner(error)
            }
            Divider()
            if let draft = actions.draft {
                ScrollView {
                    PodcastActionEditor(actions: actions)
                        .id(draft.id)
                        .padding(8)
                }
            } else {
                HStack(alignment: .top, spacing: 0) {
                    sidebar.frame(width: 260)
                    Divider()
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            Picker("View", selection: $tab) {
                                ForEach(PodcastActionTab.allCases) { item in
                                    Text(item.rawValue).tag(item)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            switch tab {
                            case .actions: actionContent
                            case .transcripts: transcriptContent
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                    }
                }
            }
            if let status = actions.statusText {
                Text(status).font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(18)
        .frame(minWidth: 940, idealWidth: 1080, minHeight: 640, idealHeight: 740)
        .onAppear {
            actions.open(player: model)
            if captureTrack == nil {
                captureTrack = model.currentTrack?.id ?? actions.tracks.first?.id
            }
        }
        .interactiveDismissDisabled(actions.draft != nil)
        .confirmationDialog("Recover the saved action items?", isPresented: $confirmsRecovery) {
            Button("Recover", role: .destructive) { _ = actions.recover() }
        } message: {
            Text("The previous backup will be restored if available. Unreadable data will be kept in a separate backup file.")
        }
        .confirmationDialog("Delete the selected actions?", isPresented: $confirmsBulkDelete) {
            Button("Delete Selected Actions", role: .destructive) {
                _ = actions.delete(actions.selectedVisible)
            }
        } message: {
            Text("You can undo this deletion while the app remains open.")
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Label("Podcast Action Items", systemImage: "checklist").font(.title2.bold())
                Text("Turn ideas from your episodes into tasks, schedule them and track what you finish")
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
            Button("Undo") { _ = actions.undo() }
                .disabled(actions.undoStack.isEmpty || !actions.canEdit)
            Button("Done", action: onClose)
                .keyboardShortcut(.cancelAction)
                .disabled(actions.draft != nil)
        }
    }

    private func errorBanner(_ error: String) -> some View {
        HStack {
            Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
            Spacer()
            if actions.loadFailed {
                Button("Retry") { actions.reload() }
                Button("Recover") { confirmsRecovery = true }
            } else {
                Button("Dismiss") { actions.dismissError() }
            }
        }
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Capture an Action").font(.headline)
                TextField("What will you do?", text: $quickTitle)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { quickAdd() }
                    .accessibilityIdentifier("podcastActionQuickTitle")
                Button("Quick Add at Current Moment") { quickAdd() }
                    .disabled(model.currentTrack == nil || !actions.canEdit || PodcastGlossaryText.clean(quickTitle).isEmpty)
                Button {
                    _ = actions.beginCurrent()
                } label: {
                    Label("Detailed Action at Current Moment", systemImage: "plus.circle")
                }
                .disabled(model.currentTrack == nil || !actions.canEdit)
                .accessibilityIdentifier("podcastActionSaveCurrent")

                Picker("Episode", selection: $captureTrack) {
                    Text("Choose an episode").tag(UUID?.none)
                    ForEach(actions.tracks) { track in
                        Text(track.title).tag(Optional(track.id))
                    }
                }
                Button("Add Action from Episode") {
                    _ = actions.beginNew(trackID: captureTrack)
                }
                .disabled(captureTrack == nil || !actions.canEdit)

                Divider()
                Button {
                    showsWeeklyReview = true
                } label: {
                    Label("Weekly Action Review", systemImage: "calendar.badge.checkmark")
                }
                .sheet(isPresented: $showsWeeklyReview) {
                    WeeklyActionReviewView(model: model) { showsWeeklyReview = false }
                }
                Text("Filters").font(.headline)
                TextField("Search actions, notes and episodes", text: $actions.filter.search)
                    .accessibilityIdentifier("podcastActionSearch")
                filters
                Button("Clear Filters") {
                    let grouping = actions.filter.grouping
                    let sort = actions.filter.sort
                    actions.filter = PodcastActionFilter()
                    actions.filter.grouping = grouping
                    actions.filter.sort = sort
                }

                Divider()
                Menu("Export Markdown") {
                    Button("All Actions as Markdown") { export(filteredOnly: false) }
                    Button("Filtered Actions as Markdown") { export(filteredOnly: true) }
                }
                .disabled(actions.loadFailed || actions.saved.items.isEmpty)
            }
            .padding(.trailing, 12)
        }
    }

    private func quickAdd() {
        guard model.currentTrack != nil, actions.canEdit else { return }
        if actions.quickAdd(quickTitle) {
            quickTitle = ""
        }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Show", selection: $actions.filter.scope) {
                ForEach(PodcastActionScope.allCases) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            Picker("Due", selection: $actions.filter.due) {
                ForEach(PodcastActionDueFilter.allCases) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            Picker("Priority", selection: $actions.filter.priority) {
                Text("All priorities").tag(PodcastActionPriority?.none)
                ForEach(PodcastActionPriority.allCases) { value in
                    Text(value.rawValue).tag(Optional(value))
                }
            }
            Picker("Episode", selection: $actions.filter.episodeID) {
                Text("All episodes").tag(UUID?.none)
                ForEach(actions.saved.episodes) { episode in
                    Text(episode.title).tag(Optional(episode.id))
                }
            }
            Picker("Tag", selection: $actions.filter.tag) {
                Text("All tags").tag(String?.none)
                ForEach(actions.saved.tags, id: \.self) { tag in
                    Text(tag).tag(Optional(tag))
                }
            }
            Picker("Group by", selection: $actions.filter.grouping) {
                ForEach(PodcastActionGrouping.allCases) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            Picker("Sort", selection: $actions.filter.sort) {
                ForEach(PodcastActionSort.allCases) { value in
                    Text(value.rawValue).tag(value)
                }
            }
        }
    }

    private var summary: some View {
        let today = actions.today
        let items = actions.saved.items
        let overdue = items.filter { $0.isOverdue(today: today) }.count
        let dueToday = items.filter { $0.status.isOpen && $0.due == today }.count
        let open = items.filter { $0.status.isOpen }.count
        let completed = items.filter { $0.status == .completed }.count
        return HStack(spacing: 10) {
            summaryButton("Open", count: open) {
                actions.filter.scope = .open
                actions.filter.due = .any
            }
            summaryButton("Overdue", count: overdue) {
                actions.filter.scope = .open
                actions.filter.due = .overdue
            }
            summaryButton("Due Today", count: dueToday) {
                actions.filter.scope = .open
                actions.filter.due = .today
            }
            summaryButton("Completed", count: completed) {
                actions.filter.scope = .completed
                actions.filter.due = .any
            }
        }
    }

    private func summaryButton(_ title: String, count: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(count)").font(.title2.bold())
                Text(title).font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(Color.secondary.opacity(0.06))
            .cornerRadius(6)
        }
        .buttonStyle(.plain)
    }

    private var actionContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            summary
            if !actions.visibleItems.isEmpty {
                bulkControls
            }
            if actions.visibleItems.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(actions.saved.items.isEmpty ? "No action items yet" : "No actions match these filters")
                        .font(.headline)
                    Text("Capture an action while listening or find practical advice in episode transcripts.")
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 20)
            } else {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(actions.groups) { group in
                        Text("\(group.title) (\(group.items.count))")
                            .font(.headline)
                        ForEach(group.items) { item in
                            PodcastActionCard(actions: actions, item: item)
                        }
                    }
                }
            }
        }
    }

    private var bulkControls: some View {
        let selected = actions.selectedVisible
        return HStack {
            Button("Select Visible") {
                actions.selection = Set(actions.visibleItems.map(\.id))
            }
            if !selected.isEmpty {
                Text("\(selected.count) selected").font(.caption).foregroundColor(.secondary)
                Menu("Selected Actions") {
                    Button("Mark Completed") { _ = actions.setStatus(.completed, for: selected) }
                    Button("Mark In Progress") { _ = actions.setStatus(.inProgress, for: selected) }
                    Button("Mark To Do") { _ = actions.setStatus(.todo, for: selected) }
                    Button("Dismiss") { _ = actions.setStatus(.dismissed, for: selected) }
                    Divider()
                    Button("Postpone by 1 Day") { _ = actions.postpone(selected, days: 1) }
                    Button("Postpone by 7 Days") { _ = actions.postpone(selected, days: 7) }
                    Menu("Set Priority") {
                        ForEach(PodcastActionPriority.allCases) { priority in
                            Button(priority.rawValue) { _ = actions.setPriority(priority, for: selected) }
                        }
                    }
                    Divider()
                    Button("Delete Selected", role: .destructive) { confirmsBulkDelete = true }
                }
                .disabled(!actions.canEdit)
                Button("Clear Selection") { actions.selection = [] }
            }
            Spacer()
        }
    }

    private var transcriptContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("Find Actions in Selected Episode") {
                    chosenSuggestions = []
                    _ = actions.scanTranscripts(trackID: captureTrack)
                }
                .disabled(captureTrack == nil || !actions.canEdit)
                Button("Find Actions in All Episodes") {
                    chosenSuggestions = []
                    _ = actions.scanTranscripts(trackID: nil)
                }
                .disabled(actions.tracks.isEmpty || !actions.canEdit)
            }
            if !actions.suggestions.isEmpty {
                HStack {
                    Text("Suggested Actions").font(.headline)
                    Spacer()
                    Button("Select All Suggestions") {
                        chosenSuggestions = Set(actions.suggestions.map(\.id))
                    }
                    Button("Add Selected Suggestions") {
                        let ids = chosenSuggestions.intersection(Set(actions.suggestions.map(\.id)))
                        if actions.importSuggestions(ids) { chosenSuggestions = [] }
                    }
                    .disabled(chosenSuggestions.intersection(Set(actions.suggestions.map(\.id))).isEmpty || !actions.canEdit)
                }
                ForEach(actions.suggestions) { suggestion in
                    suggestionRow(suggestion)
                }
                Divider()
            }
            Text("Browse Transcript").font(.headline)
            TextField("Search transcript", text: $transcriptSearch)
                .textFieldStyle(.roundedBorder)
            transcriptLines
        }
    }

    private func suggestionRow(_ suggestion: PodcastActionSuggestion) -> some View {
        HStack(alignment: .top) {
            Toggle(isOn: Binding<Bool>(
                get: { chosenSuggestions.contains(suggestion.id) },
                set: { selected in
                    if selected { chosenSuggestions.insert(suggestion.id) }
                    else { chosenSuggestions.remove(suggestion.id) }
                }
            )) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(suggestion.item.title)
                    Text("\(suggestion.item.source.episodeTitle) at \(PodcastGlossaryText.timestamp(suggestion.item.source.timestamp))")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            .toggleStyle(.checkbox)
            Spacer()
            Button("Review") { _ = actions.reviewSuggestion(suggestion.id) }
                .disabled(!actions.canEdit)
            Button("Ignore") {
                actions.dismissSuggestion(suggestion.id)
                chosenSuggestions.remove(suggestion.id)
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(6)
    }

    @ViewBuilder
    private var transcriptLines: some View {
        if let captureTrack {
            let query = PodcastGlossaryText.clean(transcriptSearch)
            let cues = actions.transcriptCues(for: captureTrack).filter {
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
                            Button("Save Action") {
                                _ = actions.beginNew(trackID: captureTrack, timestamp: cue.startTime, quote: cue.text)
                            }
                            .disabled(!actions.canEdit)
                        }
                    }
                }
            }
        } else {
            Text("Choose an episode to browse its transcript").foregroundColor(.secondary)
        }
    }

    private func export(filteredOnly: Bool) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = "Podcast Action Items.md"
        if panel.runModal() == .OK, let url = panel.url {
            _ = actions.export(to: url, filteredOnly: filteredOnly)
        }
    }
}
