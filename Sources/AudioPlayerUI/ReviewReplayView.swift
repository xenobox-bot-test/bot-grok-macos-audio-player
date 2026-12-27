import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

public struct ReviewReplayView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var replay: ReviewReplayModel
    private let initialSource: ReviewReplaySource?
    private let onClose: () -> Void

    @State private var showsBuilder = false
    @State private var showsRecall = false
    @State private var showsReminders = false
    @State private var showsInsights = false
    @State private var showsNotesLibrary = false
    @State private var recallFromReminder = false
    @State private var source: ReviewReplaySource = .month(ReviewMonth(Date()))
    @State private var options = ReviewReplayOptions()
    @State private var newTitle = ""
    @State private var renameTitle = ""
    @State private var showsRename = false
    @State private var showsAdd = false
    @State private var confirmsRecovery = false
    @State private var confirmsDelete = false
    @State private var deletionPreview: ReviewDeletionModel?
    @State private var draggedClip: UUID?

    private let speeds: [Double] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]

    public init(
        model: PlayerViewModel,
        initialSource: ReviewReplaySource? = nil,
        startsInRecall: Bool = false,
        startsInReminders: Bool = false,
        onClose: @escaping () -> Void
    ) {
        self.model = model
        self.replay = model.reviewReplay
        self.initialSource = initialSource
        self.onClose = onClose
        _showsRecall = State(initialValue: startsInRecall)
        _showsReminders = State(initialValue: startsInReminders)
        _recallFromReminder = State(initialValue: startsInRecall)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let error = replay.errorText {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                    Spacer()
                    if replay.loadFailed {
                        Button("Retry") { replay.reload() }
                        Button("Recover") { confirmsRecovery = true }
                    } else {
                        Button("Dismiss") { replay.dismissError() }
                    }
                }
            }
            if !showsRecall && !showsReminders && !showsInsights && !showsNotesLibrary {
                ReviewReminderBanner(
                    replay: replay,
                    onStart: { startReminderReview() },
                    onSettings: {
                        showsInsights = false
                        showsBuilder = false
                        showsRecall = false
                        showsReminders = true
                        showsNotesLibrary = false
                    }
                )
            }
            Divider()
            if let draft = replay.draft {
                ReviewReplayClipEditor(replay: replay, clip: draft)
            } else {
                HStack(alignment: .top, spacing: 0) {
                    sidebar.frame(width: 225)
                    Divider()
                    VStack(alignment: .leading, spacing: 12) {
                        if showsNotesLibrary {
                            ReviewNotesLibraryView(replay: replay) {
                                showsNotesLibrary = false
                            }
                        } else if showsInsights {
                            ReviewInsightsView(replay: replay) {
                                showsInsights = false
                            }
                        } else if showsReminders {
                            ReviewReminderSettingsView(
                                replay: replay,
                                onClose: { showsReminders = false },
                                onStart: { startReminderReview() }
                            )
                        } else if showsRecall {
                            ReviewRecallView(
                                replay: replay,
                                initialMinutes: recallFromReminder ? replay.reminders.state.preferences.listeningMinutes : 0,
                                initialPlaylistOnly: recallFromReminder && replay.reminders.state.preferences.playlistID != nil,
                                excludeNewClips: recallFromReminder && !replay.reminders.state.preferences.includeNewClips,
                                onInsights: {
                                    showsRecall = false
                                    recallFromReminder = false
                                    showsInsights = true
                                }
                            ) {
                                showsRecall = false
                                recallFromReminder = false
                            }
                        } else if showsBuilder {
                            builder
                        } else if let playlist = replay.playlist {
                            playlistContent(playlist)
                        } else {
                            VStack(spacing: 12) {
                                Image(systemName: "text.line.first.and.arrowtriangle.forward")
                                    .font(.largeTitle).foregroundColor(.secondary)
                                Text("Build a playlist from the moments that mattered").font(.title3)
                                Text("Collect high-impact moments from your monthly and weekly reviews, or capture what you are listening to now.")
                                    .foregroundColor(.secondary)
                                    .multilineTextAlignment(.center)
                                Button("Build from a Review") { openBuilder() }
                                    .disabled(!replay.canEdit)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .padding(.leading, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            if !replay.playbackWarnings.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(replay.playbackWarnings.enumerated()), id: \.offset) { item in
                        Label(item.element, systemImage: "exclamationmark.circle")
                            .font(.caption).foregroundColor(.orange)
                    }
                }
                .lineLimit(2)
            }
            if let status = replay.statusText {
                Text(status).font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(18)
        .frame(minWidth: 940, idealWidth: 1080, minHeight: 640, idealHeight: 740)
        .onAppear {
            replay.open(player: model)
            options = replay.saved.options
            source = initialSource ?? .month(replay.currentMonth)
            showsBuilder = initialSource != nil
        }
        .onDisappear { replay.close() }
        .interactiveDismissDisabled(replay.draft != nil)
        .confirmationDialog("Recover the saved review playlists?", isPresented: $confirmsRecovery) {
            Button("Recover", role: .destructive) { _ = replay.recover() }
        } message: {
            Text("The previous backup will be restored if available. Unreadable data will be kept in a separate backup file.")
        }
        .confirmationDialog("Delete this review playlist?", isPresented: $confirmsDelete) {
            Button("Delete Playlist", role: .destructive) { _ = replay.deletePlaylist() }
        } message: {
            Text("The original audio stays in your library. You can undo this change.")
        }
        .sheet(isPresented: $showsAdd) {
            ReviewReplayAddClipView(replay: replay) { showsAdd = false }
        }
        .sheet(item: $deletionPreview) { deletion in
            ReviewDeletionView(model: deletion) { deletionPreview = nil }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Label("Review Replay Playlist", systemImage: "play.square.stack").font(.title2.bold())
                Text("Listen through saved review moments in your own order")
                    .font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            Button {
                _ = replay.captureCurrentPlayback(options: showsBuilder ? options : replay.saved.options)
                showsBuilder = false
                showsRecall = false
                showsReminders = false
                showsInsights = false
                showsNotesLibrary = false
            } label: {
                Label("Capture Current Moment", systemImage: "plus.circle")
            }
            .disabled(!replay.canEdit || (model.currentTrack == nil && !replay.isPlaying))
            .accessibilityIdentifier("reviewReplayCaptureButton")
            Button("Undo") { _ = replay.undo() }
                .disabled(replay.undoStack.isEmpty || !replay.canEdit)
                .help("Undo changes to review playlists")
            Button("Done") {
                replay.close()
                onClose()
            }
            .keyboardShortcut(.cancelAction)
            .disabled(replay.draft != nil)
        }
    }

    private func openDeletion(_ id: UUID) {
        do {
            deletionPreview = try replay.makeDeletionPreview(.playlist(id))
        } catch {
            replay.reportDeletionError(error.localizedDescription)
        }
    }

    private func startReminderReview() {
        guard replay.reminders.openReview() else { return }
        showsBuilder = false
        showsReminders = false
        showsInsights = false
        showsNotesLibrary = false
        recallFromReminder = true
        showsRecall = true
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    showsReminders = false
                    showsInsights = false
                    showsNotesLibrary = false
                    openBuilder()
                } label: {
                    Label("Build from a Review", systemImage: "wand.and.stars")
                }
                .disabled(!replay.canEdit)
                .accessibilityIdentifier("reviewReplayBuildButton")
                Button {
                    replay.pause()
                    showsBuilder = false
                    showsReminders = false
                    showsInsights = false
                    showsNotesLibrary = false
                    recallFromReminder = false
                    showsRecall = true
                } label: {
                    Label("Spaced Repetition (\(dueRecallCount) due)", systemImage: "brain")
                }
                .disabled(!replay.canEdit || replay.saved.playlists.allSatisfy { $0.clips.isEmpty })
                .accessibilityIdentifier("reviewRecallOpenButton")
                Button {
                    replay.endRecallPlayback()
                    showsBuilder = false
                    showsRecall = false
                    showsReminders = true
                    showsNotesLibrary = false
                } label: {
                    Label("Review Reminders", systemImage: "bell")
                }
                .accessibilityIdentifier("reviewRemindersOpenButton")
                Button {
                    replay.endRecallPlayback()
                    showsBuilder = false
                    showsRecall = false
                    showsReminders = false
                    showsInsights = true
                } label: {
                    Label("Weekly Review Insights", systemImage: "chart.bar.xaxis")
                }
                .accessibilityIdentifier("reviewInsightsOpenButton")
                Button {
                    replay.endRecallPlayback()
                    showsBuilder = false
                    showsRecall = false
                    showsReminders = false
                    showsInsights = false
                    showsNotesLibrary = true
                } label: {
                    Label("Review Notes Library", systemImage: "note.text")
                }
                .accessibilityIdentifier("reviewNotesLibraryOpenButton")
                Divider()
                Text("New Playlist").font(.headline)
                TextField("Playlist name", text: $newTitle)
                    .onSubmit { create() }
                Button("Create Playlist") { create() }
                    .disabled(!replay.canEdit || PodcastGlossaryText.clean(newTitle).isEmpty)
                Divider()
                Text("Saved Playlists").font(.headline)
                if replay.saved.playlists.isEmpty {
                    Text("Your review playlists will appear here")
                        .font(.caption).foregroundColor(.secondary)
                }
                ForEach(replay.saved.playlists) { playlist in
                    Button {
                        if replay.select(playlist.id) {
                            showsBuilder = false
                            showsRecall = false
                            showsReminders = false
                            showsInsights = false
                            showsNotesLibrary = false
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(playlist.title)
                                .fontWeight(playlist.id == replay.saved.selectedID ? .bold : .regular)
                                .lineLimit(2)
                            Text("\(playlist.completedCount) of \(playlist.clips.count) completed")
                                .font(.caption).foregroundColor(.secondary)
                            ProgressView(value: playlist.progress)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                        .background(playlist.id == replay.saved.selectedID ? Color.accentColor.opacity(0.12) : Color.clear)
                        .cornerRadius(5)
                    }
                    .buttonStyle(.plain)
                    .disabled(!replay.canEdit)
                    .contextMenu {
                        Button("Delete Playlist…", role: .destructive) {
                            openDeletion(playlist.id)
                        }
                        .disabled(!replay.canEdit || replay.annotationDraft != nil)
                    }
                }
            }
            .padding(.trailing, 12)
        }
    }

    private var dueRecallCount: Int {
        let date = replay.now
        return replay.recallItems().filter { $0.isDue(at: date) }.count
    }

    private func create() {
        guard replay.canEdit else { return }
        if replay.createPlaylist(title: newTitle) {
            newTitle = ""
            showsBuilder = false
            showsRecall = false
            showsReminders = false
            showsInsights = false
            showsNotesLibrary = false
        }
    }

    private func openBuilder() {
        showsNotesLibrary = false
        replay.endRecallPlayback()
        showsRecall = false
        options = replay.saved.options
        if !showsBuilder {
            source = initialSource ?? .month(replay.currentMonth)
        }
        showsBuilder = true
    }

    private var isWeekly: Bool {
        if case .week = source { return true }
        return false
    }

    private var canMoveForward: Bool {
        switch source {
        case .month(let month): return month < replay.currentMonth
        case .week(let week): return week < replay.currentWeek
        }
    }

    private func shiftSource(_ amount: Int) {
        switch source {
        case .month(let month):
            let next = month.offset(by: amount)
            if next.isValid && next <= replay.currentMonth { source = .month(next) }
        case .week(let week):
            let next = week.offset(by: amount)
            if next.isValid && next <= replay.currentWeek { source = .week(next) }
        }
    }

    private var builder: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Build a Review Playlist").font(.title3.bold())
                    Spacer()
                    Button("Cancel") { showsBuilder = false }
                }
                Picker("Review", selection: Binding<Bool>(
                    get: { isWeekly },
                    set: { weekly in
                        if weekly {
                            if case .month(let month) = source {
                                let day = month == replay.currentMonth ? PodcastActionDay(replay.now) : month.end
                                source = .week(ReviewWeek(day.date()))
                            }
                        } else if case .week(let week) = source {
                            let month = ReviewMonth(week.end)
                            source = .month(min(month, replay.currentMonth))
                        }
                    }
                )) {
                    Text("Monthly Review").tag(false)
                    Text("Weekly Review").tag(true)
                }
                .pickerStyle(.segmented)

                HStack {
                    Button { shiftSource(-1) } label: { Image(systemName: "chevron.left") }
                        .help("Earlier review")
                    Text(replay.sourceName(source)).font(.headline)
                    Button { shiftSource(1) } label: { Image(systemName: "chevron.right") }
                        .help("Later review")
                        .disabled(!canMoveForward)
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Stepper(value: $options.before, in: 0...600, step: 5) {
                            Text("Start \(Int(options.before)) seconds before each moment")
                        }
                        Stepper(value: $options.after, in: 5...1_800, step: 5) {
                            Text("End \(Int(options.after)) seconds after each moment")
                        }
                        Picker("Minimum impact", selection: $options.minimumImpact) {
                            ForEach(1...5, id: \.self) { value in
                                Text("\(value) or higher").tag(value)
                            }
                        }
                        Picker("Order", selection: $options.order) {
                            ForEach(ReviewReplayOrder.allCases) { order in
                                Text(order.rawValue).tag(order)
                            }
                        }
                        Picker("Listening limit", selection: $options.maximumMinutes) {
                            Text("No Limit").tag(0)
                            ForEach([5, 10, 15, 20, 30, 45, 60, 90, 120], id: \.self) { minutes in
                                Text("\(minutes) minutes").tag(minutes)
                            }
                        }
                        Toggle("Include moments saved with action items", isOn: $options.includeActions)
                        Toggle("Merge overlapping moments from the same episode", isOn: $options.mergeOverlapping)
                    }
                    .padding(6)
                }

                previewContent
            }
        }
    }

    @ViewBuilder
    private var previewContent: some View {
        switch previewResult {
        case .success(let result):
            VStack(alignment: .leading, spacing: 10) {
                Text("Preview: \(result.clips.count) clips, \(ReviewReplayTime.format(result.clips.reduce(0) { $0 + $1.duration }))")
                    .font(.headline)
                if result.merged > 0 || result.unavailable > 0 || result.excludedByLimit > 0 {
                    Text("Merged: \(result.merged), unavailable: \(result.unavailable), beyond limit: \(result.excludedByLimit)")
                        .font(.caption).foregroundColor(.secondary)
                }
                HStack {
                    Button("Create Review Playlist") {
                        if replay.build(from: source, options: options) { showsBuilder = false }
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("reviewReplayCreateFromReviewButton")
                    if replay.playlist != nil {
                        Button("Add to Selected Playlist") {
                            if replay.build(from: source, options: options, appending: true) { showsBuilder = false }
                        }
                    }
                }
                .disabled(result.clips.isEmpty || !replay.canEdit)
                if result.clips.isEmpty {
                    Text("No clips match these settings. Try a lower impact rating or include action items.")
                        .foregroundColor(.secondary)
                }
                ForEach(result.clips) { clip in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(clip.title).fontWeight(.medium)
                            Spacer()
                            if let impact = clip.impact {
                                Text("Impact \(impact)/5").font(.caption)
                            }
                        }
                        Text("\(clip.source.episodeTitle), \(ReviewReplayTime.format(clip.start)) to \(ReviewReplayTime.format(clip.end))")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.secondary.opacity(0.05))
                    .cornerRadius(5)
                }
            }
        case .failure(let error):
            Text(error.localizedDescription).foregroundColor(.orange)
        }
    }

    private var previewResult: Result<ReviewReplayBuild, Error> {
        Result { try replay.preview(source, options: options) }
    }

    private func playlistContent(_ playlist: ReviewReplayPlaylist) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if showsRename {
                    TextField("Playlist name", text: $renameTitle)
                        .onSubmit { saveRename() }
                    Button("Save") { saveRename() }
                    Button("Cancel") { showsRename = false }
                } else {
                    Text(playlist.title).font(.title3.bold()).lineLimit(1)
                }
                Spacer()
                Button { showsAdd = true } label: { Label("Add Clip", systemImage: "plus") }
                Menu("Arrange") {
                    Button("Highest Impact First") { _ = replay.sort(.impact) }
                    Button("Episode and Time") { _ = replay.sort(.episode) }
                }
                .disabled(playlist.clips.count < 2)
                Menu {
                    Button("Rename") {
                        renameTitle = playlist.title
                        showsRename = true
                    }
                    Button("Duplicate") { _ = replay.duplicatePlaylist() }
                    Button("Reset Progress") { _ = replay.resetProgress() }
                    Button("Export Markdown") { export() }
                    Divider()
                    Button("Delete Playlist", role: .destructive) {
                        if replay.saved.smartCollectionsAffected(by: .playlist(playlist.id)).isEmpty {
                            confirmsDelete = true
                        } else {
                            openDeletion(playlist.id)
                        }
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
            .disabled(!replay.canEdit)

            transport(playlist)

            if playlist.clips.isEmpty {
                VStack(spacing: 10) {
                    Text("This playlist has no clips").font(.headline)
                    Text("Add a clip from your library, capture the current moment, or add moments from a review.")
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(Array(playlist.clips.enumerated()), id: \.element.id) { item in
                        clipRow(item.element, index: item.offset, count: playlist.clips.count, current: item.element.id == playlist.currentClipID)
                    }
                    .onMove { offsets, destination in
                        _ = replay.moveClips(from: offsets, to: destination)
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    private func transport(_ playlist: ReviewReplayPlaylist) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let clip = playlist.currentClip {
                HStack {
                    Text(clip.title).font(.headline).lineLimit(1)
                    Spacer()
                    Text("Clip \((playlist.currentIndex ?? 0) + 1) of \(playlist.clips.count)")
                        .font(.caption).foregroundColor(.secondary)
                    if playlist.repetitions > 1 {
                        Text("Play \(min(replay.repetition, playlist.repetitions)) of \(playlist.repetitions)")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
                HStack {
                    Text(ReviewReplayTime.format(clip.position)).monospacedDigit().font(.caption)
                    Slider(
                        value: Binding(
                            get: { min(clip.end, max(clip.start, clip.position)) },
                            set: { _ = replay.seek(to: $0) }
                        ),
                        in: clip.start...clip.end
                    )
                    .accessibilityLabel("Position in current clip")
                    Text(ReviewReplayTime.format(clip.end)).monospacedDigit().font(.caption)
                }
            }
            HStack(spacing: 12) {
                Button { _ = replay.previous() } label: {
                    Label("Previous", systemImage: "backward.end.fill")
                }
                Button { _ = replay.togglePlayback() } label: {
                    Label(replay.isPlaying ? "Pause" : (playlist.isFinished ? "Play Again" : "Play"), systemImage: replay.isPlaying ? "pause.fill" : "play.fill")
                }
                .accessibilityIdentifier("reviewReplayPlayButton")
                Button { _ = replay.next() } label: {
                    Label("Next", systemImage: "forward.end.fill")
                }
                Button("Start Over") { _ = replay.play(fromBeginning: true) }
                Spacer()
                Picker("Speed", selection: Binding<Double>(
                    get: { playlist.speed ?? 0 },
                    set: { _ = replay.setSpeed($0 == 0 ? nil : $0) }
                )) {
                    Text("Main Player Speed").tag(0.0)
                    ForEach(speeds, id: \.self) { speed in
                        Text(ReviewReplayTime.speed(speed)).tag(speed)
                    }
                }
                .frame(width: 230)
            }
            .disabled(playlist.clips.isEmpty || !replay.canEdit)

            HStack {
                Stepper(
                    "Plays per clip: \(playlist.repetitions)",
                    value: Binding(
                        get: { playlist.repetitions },
                        set: { _ = replay.setPlaybackOptions(repetitions: $0, repeatsPlaylist: playlist.repeatsPlaylist, skipUnavailable: playlist.skipUnavailable) }
                    ),
                    in: 1...5
                )
                Toggle("Repeat Playlist", isOn: Binding(
                    get: { playlist.repeatsPlaylist },
                    set: { _ = replay.setPlaybackOptions(repetitions: playlist.repetitions, repeatsPlaylist: $0, skipUnavailable: playlist.skipUnavailable) }
                ))
                Toggle("Skip Unavailable Clips", isOn: Binding(
                    get: { playlist.skipUnavailable },
                    set: { _ = replay.setPlaybackOptions(repetitions: playlist.repetitions, repeatsPlaylist: playlist.repeatsPlaylist, skipUnavailable: $0) }
                ))
            }
            .font(.caption)
            .disabled(!replay.canEdit)

            ProgressView(value: playlist.progress)
            Text("\(playlist.completedCount) of \(playlist.clips.count) completed, about \(ReviewReplayTime.format(replay.remainingTime.rounded(.up))) remaining at \(ReviewReplayTime.speed(replay.effectiveSpeed))")
                .font(.caption).foregroundColor(.secondary)
        }
        .padding(12)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(8)
    }

    private func clipRow(_ clip: ReviewReplayClip, index: Int, count: Int, current: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .foregroundColor(.secondary)
                .padding(.top, 4)
                .help("Drag to reorder")
                .onDrag {
                    draggedClip = clip.id
                    return NSItemProvider(object: clip.id.uuidString as NSString)
                }
            Button {
                _ = replay.play(clipID: clip.id)
            } label: {
                Image(systemName: current && replay.isPlaying ? "speaker.wave.2.fill" : "play.circle")
            }
            .buttonStyle(.plain)
            .help("Play this clip")
            .disabled(!replay.isAvailable(clip))

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("\(index + 1). \(clip.title)")
                        .fontWeight(current ? .bold : .regular)
                    if let impact = clip.impact {
                        Text("Impact \(impact)/5").font(.caption).foregroundColor(.secondary)
                    }
                }
                Text("\(clip.source.episodeTitle), \(ReviewReplayTime.format(clip.start)) to \(ReviewReplayTime.format(clip.end))")
                    .font(.caption).foregroundColor(.secondary)
                if !clip.notes.isEmpty {
                    Text(clip.notes).font(.caption).lineLimit(2)
                }
                HStack {
                    Text(clip.status.rawValue)
                    Text(clip.origin)
                    if let speed = clip.speed { Text(ReviewReplayTime.speed(speed)) }
                    if !replay.isAvailable(clip) {
                        Text("Unavailable").foregroundColor(.orange)
                    }
                    if let recall = replay.saved.recallSchedule(for: clip) {
                        if recall.suspended {
                            Text("Recall suspended")
                        } else if let due = recall.dueAt {
                            Text(due <= replay.now ? "Recall due now" : "Next recall " + due.formatted(date: .abbreviated, time: .shortened))
                        }
                    }
                }
                .font(.caption2).foregroundColor(.secondary)
            }
            Spacer()
            Button { _ = replay.moveClip(clip.id, by: -1) } label: {
                Image(systemName: "arrow.up")
            }
            .disabled(index == 0)
            .help("Move clip up")
            Button { _ = replay.moveClip(clip.id, by: 1) } label: {
                Image(systemName: "arrow.down")
            }
            .disabled(index == count - 1)
            .help("Move clip down")
            Button("Edit") { _ = replay.beginEditing(clip.id) }
            Button { _ = replay.removeClip(clip.id) } label: {
                Image(systemName: "trash")
            }
            .help("Remove clip")
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .onDrop(of: [UTType.text], isTargeted: nil) { _ in
            guard let dragged = draggedClip else { return false }
            draggedClip = nil
            return replay.dropClip(dragged, before: clip.id)
        }
        .disabled(!replay.canEdit)
    }

    private func saveRename() {
        if replay.rename(renameTitle) { showsRename = false }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        let name = (replay.playlist?.title ?? "Review Replay")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = name + ".md"
        if panel.runModal() == .OK, let url = panel.url {
            _ = replay.export(to: url)
        }
    }
}

private struct ReviewReplayClipEditor: View {
    @ObservedObject var replay: ReviewReplayModel
    @State private var start: String
    @State private var end: String

    init(replay: ReviewReplayModel, clip: ReviewReplayClip) {
        self.replay = replay
        _start = State(initialValue: ReviewReplayTime.format(clip.start))
        _end = State(initialValue: ReviewReplayTime.format(clip.end))
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<ReviewReplayClip, Value>, fallback: Value) -> Binding<Value> {
        Binding(
            get: { replay.draft?[keyPath: keyPath] ?? fallback },
            set: { value in replay.draft?[keyPath: keyPath] = value }
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Edit Review Clip").font(.title3.bold())
                if let clip = replay.draft {
                    Text(clip.source.episodeTitle).foregroundColor(.secondary)
                    TextField("Title", text: binding(\.title, fallback: ""))
                    HStack {
                        TextField("Start", text: $start)
                        TextField("End", text: $end)
                    }
                    Text("Enter seconds, minutes and seconds, or hours, minutes and seconds.")
                        .font(.caption).foregroundColor(.secondary)
                    HStack {
                        Button("Use Clip Position as Start") {
                            start = ReviewReplayTime.format(clip.position)
                        }
                        Button("Use Main Player Position as Start") {
                            if let time = mainPosition(for: clip) {
                                start = ReviewReplayTime.format(time)
                            }
                        }
                        .disabled(mainPosition(for: clip) == nil)
                        Button("Use Main Player Position as End") {
                            if let time = mainPosition(for: clip) {
                                end = ReviewReplayTime.format(time)
                            }
                        }
                        .disabled(mainPosition(for: clip) == nil)
                    }
                    Picker("Clip speed", selection: Binding<Double>(
                        get: { replay.draft?.speed ?? 0 },
                        set: { value in replay.draft?.speed = value == 0 ? nil : value }
                    )) {
                        Text("Use Playlist Speed").tag(0.0)
                        ForEach([0.5, 0.75, 1, 1.25, 1.5, 1.75, 2], id: \.self) { speed in
                            Text(ReviewReplayTime.speed(speed)).tag(speed)
                        }
                    }
                    Text("Notes").font(.headline)
                    TextEditor(text: binding(\.notes, fallback: ""))
                        .frame(minHeight: 180)
                        .border(Color.secondary.opacity(0.2))
                    HStack {
                        Spacer()
                        Button("Cancel") { replay.cancelDraft() }
                        Button("Save Clip") { _ = replay.saveDraft(start: start, end: end) }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .padding(8)
        }
    }

    private func mainPosition(for clip: ReviewReplayClip) -> TimeInterval? {
        replay.mainPlayerPosition(for: clip.source.trackID)
    }
}

private struct ReviewReplayAddClipView: View {
    @ObservedObject var replay: ReviewReplayModel
    let onClose: () -> Void
    @State private var trackID: UUID?
    @State private var title = ""
    @State private var start = "0:00"
    @State private var end = "1:00"
    @State private var notes = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add a Clip from Your Library").font(.title3.bold())
            Picker("Episode", selection: $trackID) {
                Text("Choose an Episode").tag(UUID?.none)
                ForEach(replay.tracks) { track in
                    Text(track.title).tag(UUID?.some(track.id))
                }
            }
            .onChange(of: trackID) { id in
                guard let id, let track = replay.tracks.first(where: { $0.id == id }) else { return }
                if PodcastGlossaryText.clean(title).isEmpty { title = String(track.title.prefix(300)) }
                start = "0:00"
                end = ReviewReplayTime.format(track.duration > 0 ? min(60, track.duration) : 60)
            }
            TextField("Title", text: $title)
            HStack {
                TextField("Start", text: $start)
                TextField("End", text: $end)
            }
            Text("Notes").font(.headline)
            TextEditor(text: $notes)
                .frame(minHeight: 120)
                .border(Color.secondary.opacity(0.2))
            if let error = replay.errorText {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") {
                    replay.dismissError()
                    onClose()
                }
                .keyboardShortcut(.cancelAction)
                Button("Add Clip") {
                    guard let trackID else { return }
                    if replay.addClip(trackID: trackID, title: title, start: start, end: end, notes: notes) {
                        onClose()
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(trackID == nil || PodcastGlossaryText.clean(title).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 520)
    }
}
