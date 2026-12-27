import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

private enum PodcastTimelineTab: String, CaseIterable, Identifiable {
    case timeline = "Timeline"
    case conflicts = "Conflicting Dates"
    case transcripts = "Transcripts"
    case eras = "Eras"

    var id: String { rawValue }
}

public struct PodcastTimelineView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var timelines: PodcastTimelineModel
    private let onClose: () -> Void

    @State private var newTitle = ""
    @State private var sidebarSearch = ""
    @State private var tab: PodcastTimelineTab = .timeline
    @State private var captureTrack: UUID?
    @State private var confirmsDelete = false
    @State private var confirmsRecovery = false
    @State private var showsDetails = false

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.timelines = model.podcastTimelines
        self.onClose = onClose
    }

    private var filteredTimelines: [PodcastTimeline] {
        let query = PodcastTimelineText.key(sidebarSearch)
        guard !query.isEmpty else { return timelines.saved.timelines }
        return timelines.saved.timelines.filter { timeline in
            PodcastTimelineText.key(timeline.title).contains(query) ||
                PodcastTimelineText.key(timeline.summary).contains(query) ||
                !timeline.filtered(searchFilter(query)).isEmpty
        }
    }

    private func searchFilter(_ query: String) -> PodcastTimelineFilter {
        var filter = PodcastTimelineFilter()
        filter.search = query
        return filter
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let error = timelines.errorText {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                    Spacer()
                    if timelines.loadFailed {
                        Button("Retry") { timelines.reload() }
                        Button("Recover") { confirmsRecovery = true }
                    } else {
                        Button("Dismiss") { timelines.dismissError() }
                    }
                }
            }
            Divider()
            HStack(alignment: .top, spacing: 0) {
                sidebar.frame(width: 230)
                Divider()
                ScrollView {
                    detail
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
            }
            if let status = timelines.statusText {
                Text(status).font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(18)
        .frame(minWidth: 940, idealWidth: 1080, minHeight: 640, idealHeight: 740)
        .onAppear {
            timelines.open(player: model)
            if captureTrack == nil {
                captureTrack = model.currentTrack?.id ?? timelines.tracks.first?.id
            }
        }
        .interactiveDismissDisabled(timelines.draft != nil)
        .confirmationDialog("Delete this timeline and all its entries?", isPresented: $confirmsDelete) {
            Button("Delete Timeline", role: .destructive) { _ = timelines.deleteSelected() }
        }
        .confirmationDialog("Recover saved timelines?", isPresented: $confirmsRecovery) {
            Button("Recover", role: .destructive) { _ = timelines.recover() }
        } message: {
            Text("Unreadable timeline data will be kept in a backup file.")
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Label("Podcast Timeline", systemImage: "clock.arrow.circlepath").font(.title2.bold())
                Text("Put people and events from different episodes in chronological order")
                    .font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            if model.currentTrack != nil {
                Button {
                    timelines.togglePlayback()
                } label: {
                    Label(model.isPlaying ? "Pause Audio" : "Play Audio", systemImage: model.isPlaying ? "pause.fill" : "play.fill")
                }
            }
            Button("Undo") { _ = timelines.undo() }
                .disabled(timelines.undoStack.isEmpty || !timelines.canEdit)
            Button("Done", action: onClose)
                .keyboardShortcut(.cancelAction)
                .disabled(timelines.draft != nil)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("New Timeline").font(.headline)
            TextField("Topic, such as Space Exploration", text: $newTitle)
                .onSubmit { createTimeline() }
                .accessibilityIdentifier("newPodcastTimelineTitle")
            Button {
                createTimeline()
            } label: {
                Label("Create Timeline", systemImage: "plus")
            }
            .disabled(PodcastGlossaryText.clean(newTitle).isEmpty)
            Divider()
            TextField("Search timelines", text: $sidebarSearch)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(filteredTimelines) { timeline in
                        Button {
                            timelines.select(timeline.id)
                            showsDetails = false
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(timeline.title).fontWeight(.medium).lineLimit(2)
                                Text("\(timeline.entries.count) entries, \(timeline.episodes.count) episodes")
                                    .font(.caption).foregroundColor(.secondary)
                                if !timeline.conflicts.isEmpty {
                                    Label("\(timeline.conflicts.count) date conflicts", systemImage: "exclamationmark.triangle")
                                        .font(.caption).foregroundColor(.orange)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(7)
                            .background(timelines.selectedID == timeline.id ? Color.accentColor.opacity(0.16) : Color.clear)
                            .cornerRadius(6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.trailing, 14)
        .disabled(!timelines.canEdit)
    }

    private func createTimeline() {
        if timelines.create(title: newTitle) {
            newTitle = ""
            sidebarSearch = ""
            tab = .timeline
            showsDetails = false
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let draft = timelines.draft {
            PodcastTimelineEditor(timelines: timelines, initial: draft)
                .id(draft.id)
        } else if let timeline = timelines.selected {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(timeline.title).font(.title3.bold())
                        if !timeline.summary.isEmpty {
                            Text(timeline.summary).foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                    Menu("Actions") {
                        Button("Edit Details") { showsDetails.toggle() }
                        Divider()
                        Button("Export Markdown") { export("md", filteredOnly: false) }
                        Button("Export CSV") { export("csv", filteredOnly: false) }
                        Button("Export Filtered Entries as Markdown") { export("md", filteredOnly: true) }
                        Button("Export Filtered Entries as CSV") { export("csv", filteredOnly: true) }
                        Divider()
                        Button("Delete Timeline", role: .destructive) { confirmsDelete = true }
                    }
                    .fixedSize()
                }
                if showsDetails {
                    PodcastTimelineDetailsEditor(timelines: timelines, timeline: timeline) {
                        showsDetails = false
                    }
                    .id(timeline.id)
                }
                Picker("View", selection: $tab) {
                    ForEach(PodcastTimelineTab.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                switch tab {
                case .timeline:
                    captureControls
                    filters(timeline)
                    timelineList(timeline)
                case .conflicts:
                    conflictList(timeline)
                case .transcripts:
                    PodcastTimelineTranscriptView(timelines: timelines, trackID: $captureTrack)
                        .id(timeline.id)
                case .eras:
                    PodcastTimelineErasView(timelines: timelines, timeline: timeline) {
                        tab = .timeline
                    }
                    .id(timeline.id)
                }
            }
            .disabled(timelines.loadFailed)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("Start a timeline").font(.title3.bold())
                Text("Create a timeline for a topic you follow. Save people and events while listening, or find dates in your episode transcripts.")
                    .foregroundColor(.secondary)
            }
        }
    }

    private var captureControls: some View {
        HStack {
            Picker("Episode", selection: $captureTrack) {
                Text("Choose an episode").tag(UUID?.none)
                ForEach(timelines.tracks) { track in
                    Text(track.title).tag(Optional(track.id))
                }
            }
            Menu {
                ForEach(PodcastTimelineKind.allCases) { kind in
                    Button(kind.title) {
                        _ = timelines.beginEntry(trackID: captureTrack, kind: kind)
                    }
                }
            } label: {
                Label("Add Entry", systemImage: "plus")
            }
            .fixedSize()
            .disabled(captureTrack == nil)
            Button("Add from Current Moment") {
                _ = timelines.beginEntry(trackID: model.currentTrack?.id)
            }
            .disabled(model.currentTrack == nil)
        }
    }

    private func filters(_ timeline: PodcastTimeline) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Search events, people, places and dates", text: $timelines.filter.search)
            HStack {
                Picker("Person", selection: $timelines.filter.person) {
                    Text("All people").tag(String?.none)
                    ForEach(timeline.people, id: \.self) { person in
                        Text(person).tag(Optional(person))
                    }
                }
                Picker("Era", selection: $timelines.filter.eraID) {
                    Text("All eras").tag(UUID?.none)
                    ForEach(timeline.allEras) { era in
                        Text(era.name).tag(Optional(era.id))
                    }
                }
            }
            HStack {
                Picker("Episode", selection: $timelines.filter.episodeID) {
                    Text("All episodes").tag(UUID?.none)
                    ForEach(timeline.episodes) { episode in
                        Text(episode.title).tag(Optional(episode.id))
                    }
                }
                Picker("Type", selection: $timelines.filter.kind) {
                    Text("All types").tag(PodcastTimelineKind?.none)
                    ForEach(PodcastTimelineKind.allCases) { kind in
                        Text(kind.title).tag(Optional(kind))
                    }
                }
            }
            HStack {
                Toggle("Conflicts only", isOn: $timelines.filter.conflictsOnly)
                Toggle("Newest first", isOn: $timelines.filter.newestFirst)
                Spacer()
                if timelines.filter.isActive {
                    Button("Clear Filters") {
                        let newest = timelines.filter.newestFirst
                        timelines.filter = PodcastTimelineFilter()
                        timelines.filter.newestFirst = newest
                    }
                }
            }
            HStack {
                Text("Showing \(timelines.visibleEntries.count) of \(timeline.entries.count) entries")
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                Button {
                    _ = timelines.playNext(after: nil)
                } label: {
                    Label("Play First Entry", systemImage: "play.fill")
                }
                .disabled(!timelines.visibleEntries.contains { timelines.isAvailable($0.source) })
                Button {
                    _ = timelines.playNext(after: timelines.lastPlayedID)
                } label: {
                    Label("Play Next Entry", systemImage: "forward.fill")
                }
                .disabled(!hasNextEntry)
            }
        }
    }

    private var hasNextEntry: Bool {
        let entries = timelines.visibleEntries
        guard let last = timelines.lastPlayedID,
              let index = entries.firstIndex(where: { $0.id == last }) else { return false }
        return entries.dropFirst(index + 1).contains { timelines.isAvailable($0.source) }
    }

    @ViewBuilder
    private func timelineList(_ timeline: PodcastTimeline) -> some View {
        let groups = timeline.groups(timelines.filter)
        let conflicting = Set(timeline.conflicts.flatMap { $0.entries.map { $0.id } })
        if timeline.entries.isEmpty {
            Text("No entries yet. Add an event or person, or scan transcripts for dates.")
                .foregroundColor(.secondary)
        } else if groups.isEmpty {
            Text("No entries match these filters").foregroundColor(.secondary)
        } else {
            if !timeline.conflicts.isEmpty {
                Button {
                    tab = .conflicts
                } label: {
                    Label("Some episodes give different dates for the same event. Review conflicting dates.", systemImage: "exclamationmark.triangle")
                }
                .buttonStyle(.link)
            }
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(groups) { group in
                    Text(group.title).font(.headline).padding(.top, 4)
                    ForEach(group.entries) { entry in
                        card(entry, conflicting: conflicting.contains(entry.id))
                    }
                }
            }
        }
    }

    private func card(_ entry: PodcastTimelineEntry, conflicting: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 4) {
                Image(systemName: entry.kind.systemImage)
                    .foregroundColor(conflicting ? .orange : .accentColor)
                    .frame(width: 20)
                Rectangle()
                    .fill(Color.secondary.opacity(0.25))
                    .frame(width: 2)
                    .frame(maxHeight: .infinity)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(entry.dateText).font(.subheadline.monospacedDigit()).fontWeight(.semibold)
                    Text(entry.kind.title).font(.caption).foregroundColor(.secondary)
                    Spacer()
                    if conflicting {
                        Label("Conflicting dates", systemImage: "exclamationmark.triangle")
                            .font(.caption).foregroundColor(.orange)
                    }
                }
                Text(entry.title).font(.headline).textSelection(.enabled)
                if !entry.people.isEmpty {
                    Text("People: \(entry.people.joined(separator: ", "))")
                        .font(.callout)
                }
                if !entry.place.isEmpty {
                    Label(entry.place, systemImage: "mappin.and.ellipse").font(.callout)
                }
                if !entry.notes.isEmpty {
                    Text(entry.notes).foregroundColor(.secondary).textSelection(.enabled)
                }
                HStack {
                    sourceButton(entry.source)
                    Spacer()
                    Button("Edit") { _ = timelines.editEntry(entry.id) }
                    Menu {
                        Button("Add Another Account") {
                            _ = timelines.addAnotherAccount(of: entry.id, trackID: captureTrack ?? entry.source.trackID)
                        }
                        ForEach(entry.allPeople, id: \.self) { person in
                            Button("Show Only \(person)") { timelines.filter.person = person }
                        }
                        Divider()
                        Button("Delete Entry", role: .destructive) { _ = timelines.deleteEntry(entry.id) }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .fixedSize()
                    .accessibilityLabel("More actions for \(entry.title)")
                }
                .controlSize(.small)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(timelines.lastPlayedID == entry.id ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.08))
            .cornerRadius(6)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func sourceButton(_ source: PodcastGlossarySource) -> some View {
        Button {
            _ = timelines.play(source)
        } label: {
            Label(
                "\(source.episodeTitle) at \(PodcastGlossaryText.timestamp(source.timestamp))" +
                    (timelines.isAvailable(source) ? "" : " (unavailable)"),
                systemImage: "play.circle"
            )
        }
        .disabled(!timelines.isAvailable(source))
    }

    @ViewBuilder
    private func conflictList(_ timeline: PodcastTimeline) -> some View {
        let conflicts = timeline.conflicts
        if conflicts.isEmpty {
            Text("No conflicting dates. Entries with the same name are compared across episodes. A year and a more precise date within that year are treated as compatible.")
                .foregroundColor(.secondary)
        } else {
            ForEach(conflicts) { conflict in
                VStack(alignment: .leading, spacing: 10) {
                    Label(conflict.title, systemImage: "exclamationmark.triangle")
                        .font(.headline).foregroundColor(.orange)
                    ForEach(conflict.entries) { entry in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(entry.dateText).fontWeight(.semibold)
                                Spacer()
                                Button("Edit") { _ = timelines.editEntry(entry.id) }
                                Button("Use This Date for All") {
                                    _ = timelines.resolveConflict(key: conflict.key, using: entry.id)
                                }
                            }
                            sourceButton(entry.source)
                            if !entry.notes.isEmpty {
                                Text(entry.notes).font(.callout).foregroundColor(.secondary)
                            }
                        }
                        Divider()
                    }
                    HStack {
                        Text("Using one date keeps every source. You can undo this change.")
                            .font(.caption).foregroundColor(.secondary)
                        Spacer()
                        Button("These Are Separate Events") {
                            _ = timelines.keepSeparate(key: conflict.key)
                        }
                    }
                }
                .padding(12)
                .background(Color.orange.opacity(0.08))
                .cornerRadius(6)
            }
        }
    }

    private func export(_ ext: String, filteredOnly: Bool) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: ext) ?? .plainText]
        panel.nameFieldStringValue = "Podcast Timeline.\(ext)"
        if panel.runModal() == .OK, let url = panel.url {
            _ = timelines.exportSelected(to: url, filteredOnly: filteredOnly)
        }
    }
}

private struct PodcastTimelineDetailsEditor: View {
    @ObservedObject var timelines: PodcastTimelineModel
    let onDone: () -> Void
    @State private var title: String
    @State private var summary: String

    init(timelines: PodcastTimelineModel, timeline: PodcastTimeline, onDone: @escaping () -> Void) {
        self.timelines = timelines
        self.onDone = onDone
        _title = State(initialValue: timeline.title)
        _summary = State(initialValue: timeline.summary)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Timeline name", text: $title)
            TextField("Description (optional)", text: $summary)
            HStack {
                Spacer()
                Button("Cancel", action: onDone)
                Button("Save Details") {
                    if timelines.editDetails(title: title, summary: summary) { onDone() }
                }
            }
        }
    }
}

private struct PodcastTimelineEditor: View {
    @ObservedObject var timelines: PodcastTimelineModel
    let initial: PodcastTimelineEntry
    @State private var kind: PodcastTimelineKind
    @State private var title: String
    @State private var start: String
    @State private var end: String
    @State private var people: String
    @State private var place: String
    @State private var notes: String
    @State private var trackID: UUID?
    @State private var timeText: String

    init(timelines: PodcastTimelineModel, initial: PodcastTimelineEntry) {
        self.timelines = timelines
        self.initial = initial
        _kind = State(initialValue: initial.kind)
        _title = State(initialValue: initial.title)
        _start = State(initialValue: initial.start?.text ?? "")
        _end = State(initialValue: initial.end?.text ?? "")
        _people = State(initialValue: initial.people.joined(separator: ", "))
        _place = State(initialValue: initial.place)
        _notes = State(initialValue: initial.notes)
        _trackID = State(initialValue: initial.source.trackID)
        _timeText = State(initialValue: Self.format(initial.source.timestamp))
    }

    static func format(_ seconds: TimeInterval) -> String {
        let base = PodcastGlossaryText.timestamp(seconds)
        guard seconds.isFinite, seconds >= 0, seconds <= 1_000_000 else { return base }
        let milliseconds = Int(((seconds - floor(seconds)) * 1_000).rounded())
        guard milliseconds > 0, milliseconds < 1_000 else { return base }
        var suffix = String(format: "%03d", milliseconds)
        while suffix.hasSuffix("0") { suffix.removeLast() }
        return base + "." + suffix
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                Text("Timeline Entry").font(.title3.bold())
                Picker("Type", selection: $kind) {
                    ForEach(PodcastTimelineKind.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                TextField(kind == .person ? "Person's name" : "Event or period name", text: $title)
                HStack {
                    TextField(kind == .person ? "Born (optional)" : "Date (optional)", text: $start)
                    TextField(kind == .person ? "Died or ended (optional)" : "End date (required for periods)", text: $end)
                }
                Text("Use 1969, 1969-07, 1969-07-20, July 20, 1969, 1960s or 44 BCE. Leave the date empty if it is unknown.")
                    .font(.caption).foregroundColor(.secondary)
                TextField("Related people, separated by commas", text: $people)
                TextField("Place (optional)", text: $place)
                Text("Notes or quotation").font(.headline)
                TextEditor(text: $notes)
                    .frame(minHeight: 110)
                    .accessibilityLabel("Notes or quotation")
            }
            HStack {
                Picker("Episode", selection: $trackID) {
                    if !timelines.tracks.contains(where: { $0.id == initial.source.trackID }) {
                        Text("\(initial.source.episodeTitle) (unavailable)").tag(Optional(initial.source.trackID))
                    }
                    ForEach(timelines.tracks) { track in
                        Text(track.title).tag(Optional(track.id))
                    }
                }
                TextField("Time", text: $timeText).frame(width: 100)
                Button("Use Current Moment") {
                    if timelines.useCurrentMoment(), let source = timelines.draft?.source {
                        trackID = source.trackID
                        timeText = Self.format(source.timestamp)
                    }
                }
                .disabled(timelines.currentTrack == nil)
            }
            HStack {
                Spacer()
                Button("Cancel") { timelines.cancelDraft() }
                Button("Save Entry") { save() }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func save() {
        guard var entry = timelines.draft else { return }
        entry.kind = kind
        entry.title = title
        entry.place = place
        entry.notes = notes
        timelines.draft = entry
        var timestamp = timeText
        if timeText == Self.format(entry.source.timestamp), trackID == entry.source.trackID {
            timestamp = String(entry.source.timestamp)
        }
        _ = timelines.saveDraft(
            startText: start,
            endText: end,
            peopleText: people,
            trackID: trackID,
            timeText: timestamp
        )
    }
}

private struct PodcastTimelineTranscriptView: View {
    @ObservedObject var timelines: PodcastTimelineModel
    @Binding var trackID: UUID?
    @State private var selected: Set<UUID> = []
    @State private var cues: [TranscriptCue] = []
    @State private var search = ""

    private var filteredCues: [TranscriptCue] {
        let query = PodcastGlossaryText.key(search)
        guard !query.isEmpty else { return cues }
        return cues.filter { PodcastGlossaryText.key($0.text).contains(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Episode", selection: $trackID) {
                Text("Choose an episode").tag(UUID?.none)
                ForEach(timelines.tracks) { track in
                    Text(track.title).tag(Optional(track.id))
                }
            }
            HStack {
                Button("Find Dates in This Episode") {
                    selected = []
                    if let trackID { _ = timelines.scanTranscripts(trackID: trackID) }
                }
                .disabled(trackID == nil)
                Button("Find Dates in All Episodes") {
                    selected = []
                    _ = timelines.scanTranscripts(trackID: nil)
                }
                .disabled(timelines.tracks.isEmpty)
            }
            if !timelines.suggestions.isEmpty {
                HStack {
                    Text("Suggested entries").font(.headline)
                    Spacer()
                    Button("Select All") { selected = Set(timelines.suggestions.map { $0.id }) }
                    Button("Clear Selection") { selected = [] }
                    Button("Add Selected") {
                        let valid = selected.intersection(Set(timelines.suggestions.map { $0.id }))
                        if timelines.importSuggestions(valid) { selected = [] }
                    }
                    .disabled(selected.intersection(Set(timelines.suggestions.map { $0.id })).isEmpty)
                }
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(timelines.suggestions) { suggestion in
                        HStack(alignment: .top) {
                            Toggle(isOn: Binding(
                                get: { selected.contains(suggestion.id) },
                                set: { value in
                                    if value { selected.insert(suggestion.id) } else { selected.remove(suggestion.id) }
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(suggestion.entry.dateText).fontWeight(.semibold)
                                    Text(suggestion.entry.notes)
                                    Text("\(suggestion.entry.source.episodeTitle) at \(PodcastGlossaryText.timestamp(suggestion.entry.source.timestamp))")
                                        .font(.caption).foregroundColor(.secondary)
                                }
                            }
                            Spacer()
                            Button("Review") { _ = timelines.reviewSuggestion(suggestion.id) }
                        }
                        .padding(8)
                        .background(Color.secondary.opacity(0.08))
                        .cornerRadius(6)
                    }
                }
            }
            Divider()
            Text("Browse Transcript").font(.headline)
            TextField("Search this transcript", text: $search)
            if cues.isEmpty {
                Text("No transcript is available for this episode. You can still add entries manually.")
                    .foregroundColor(.secondary)
            }
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(Array(filteredCues.prefix(200))) { cue in
                    HStack(alignment: .top) {
                        Text(PodcastGlossaryText.timestamp(cue.startTime))
                            .font(.caption.monospacedDigit()).foregroundColor(.secondary)
                        Text(cue.text).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("Add Entry") {
                            if let trackID {
                                _ = timelines.beginFromTranscript(trackID: trackID, cue: cue)
                            }
                        }
                        .controlSize(.small)
                    }
                }
            }
            if filteredCues.count > 200 {
                Text("Showing the first 200 lines. Search to narrow the transcript.")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
        .onAppear {
            if let trackID { cues = timelines.transcriptCues(for: trackID) }
        }
        .onChange(of: trackID) { value in
            if let value {
                cues = timelines.transcriptCues(for: value)
            } else {
                cues = []
            }
        }
    }
}

private struct PodcastTimelineErasView: View {
    @ObservedObject var timelines: PodcastTimelineModel
    let timeline: PodcastTimeline
    let onShow: () -> Void
    @State private var name = ""
    @State private var start = ""
    @State private var end = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Create an Era").font(.headline)
            TextField("Era name, such as Apollo program", text: $name)
            HStack {
                TextField("First year", text: $start)
                TextField("Last year", text: $end)
                Button("Add Era") {
                    if timelines.addEra(name: name, start: start, end: end) {
                        name = ""
                        start = ""
                        end = ""
                    }
                }
                .disabled(PodcastGlossaryText.clean(name).isEmpty || PodcastGlossaryText.clean(start).isEmpty || PodcastGlossaryText.clean(end).isEmpty)
            }
            Text("Enter years such as 1961 and 1972, or 500 BCE. Periods that overlap an era are included.")
                .font(.caption).foregroundColor(.secondary)
            Divider()
            ForEach(timeline.allEras) { era in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(era.name).fontWeight(.medium)
                        Text("\(era.rangeText), \(timeline.entries.filter { era.contains($0) }.count) entries")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Show Era") {
                        timelines.filter.eraID = era.id
                        onShow()
                    }
                    if timeline.eras.contains(where: { $0.id == era.id }) {
                        Button("Delete") { _ = timelines.deleteEra(era.id) }
                    }
                }
            }
        }
    }
}
