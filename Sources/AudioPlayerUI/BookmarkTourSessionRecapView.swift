import SwiftUI
import AudioPlayerCore

struct BookmarkTourSessionRecapView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var tours: BookmarkTourModel
    @ObservedObject var recaps: BookmarkTourRecapModel
    let tourID: UUID
    let onClose: () -> Void
    let onFollowUpCreated: () -> Void
    let onResumed: () -> Void
    let resumeBlockedReason: String?

    @State private var selectedID: UUID?
    @State private var includeNotes = true
    @State private var deleteID: UUID?
    @State private var confirmsDelete = false
    @State private var confirmsClear = false
    @State private var confirmsRecover = false
    @State private var showsFollowUp = false
    @State private var followUpName = ""
    @State private var followUpIDs: Set<UUID> = []
    @State private var copyNotes = true
    @StateObject private var noteEditor = BookmarkTourRecapNoteEditor()

    init(
        player: PlayerViewModel,
        tours: BookmarkTourModel,
        tourID: UUID,
        onClose: @escaping () -> Void,
        onFollowUpCreated: @escaping () -> Void,
        initialSessionID: UUID? = nil,
        onResumed: @escaping () -> Void = {},
        resumeBlockedReason: String? = nil
    ) {
        self.player = player
        self.tours = tours
        self.recaps = tours.recaps
        self.tourID = tourID
        self.onClose = onClose
        self.onFollowUpCreated = onFollowUpCreated
        self.onResumed = onResumed
        self.resumeBlockedReason = resumeBlockedReason
        _selectedID = State(initialValue: initialSessionID)
    }

    private var history: [BookmarkTourSessionRecap] {
        recaps.history(for: tourID)
    }

    private var selected: BookmarkTourSessionRecap? {
        history.first { $0.id == selectedID } ?? history.first
    }

    private var tourName: String {
        tours.saved.tour(tourID)?.name ?? history.first?.tourName ?? "Bookmark Tour"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Session Recap: \(tourName)").font(.title2)
                Spacer()
                Button("Close") {
                    if noteEditor.close() {
                        onClose()
                    }
                }
                    .keyboardShortcut(.cancelAction)
            }

            if let error = recaps.errorText {
                HStack(alignment: .top) {
                    Text(error).foregroundColor(.red)
                    Spacer()
                    if recaps.loadFailed {
                        Button("Try Again") { recaps.reload() }
                        Button("Recover…") { confirmsRecover = true }
                    } else {
                        if !recaps.unsaved.isEmpty {
                            Button("Retry Saving") { recaps.retrySaving() }
                        }
                        Button("Dismiss") { recaps.errorText = nil }
                    }
                }
            } else if let status = recaps.statusText {
                Text(status).font(.caption).foregroundColor(.secondary)
            }

            if let recap = selected {
                historyControls(recap)
                if showsFollowUp {
                    followUpEditor(recap)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            overview(recap)
                            BookmarkTourRecapNoteView(
                                player: player,
                                tours: tours,
                                autoplay: tours.autoplay,
                                editor: noteEditor,
                                recap: recap
                            )
                            .id(recap.id)
                            Group {
                                BookmarkTourRemainingLinksView(
                                    player: player,
                                    tours: tours,
                                    recap: recap
                                )
                                .id(recap.id)
                                BookmarkTourRestorationChainsView(
                                    player: player,
                                    tours: tours,
                                    recap: recap,
                                    editingNote: noteEditor.sessionID != nil
                                )
                                .id(recap.id)
                            }
                            BookmarkTourResumeRemainingView(
                                player: player,
                                tours: tours,
                                recap: recap,
                                showsStops: true,
                                blockedReason: resumeBlockedReason,
                                onResumed: onResumed
                            )
                            .id(recap.id)
                            notes(recap)
                            listenAgain(recap)
                            stopSection("Listened stops", stops: recap.listenedStops, recap: recap, showListening: true)
                            stopSection("Reviewed", stops: recap.reviewedStops, recap: recap)
                            stopSection("Skipped", stops: recap.skippedStops, recap: recap)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.trailing, 4)
                    }
                }
            } else {
                Spacer()
                Text(recaps.loadFailed
                     ? "Session history is unavailable until the saved recaps are recovered."
                     : "No session recaps yet. A recap is saved when autoplay finishes or stops.")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity)
                Spacer()
            }
        }
        .padding(20)
        .frame(minWidth: 680, minHeight: 560)
        .confirmationDialog("Delete this session recap?", isPresented: $confirmsDelete) {
            Button("Delete Recap", role: .destructive) {
                if let deleteID, recaps.delete(deleteID) {
                    if noteEditor.sessionID == deleteID {
                        noteEditor.discardLocalEditsAndClose()
                    }
                    selectedID = nil
                    showsFollowUp = false
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete all session recaps for this tour?", isPresented: $confirmsClear) {
            Button("Delete All Recaps", role: .destructive) {
                if recaps.clear(tourID: tourID) {
                    noteEditor.discardLocalEditsAndClose()
                    selectedID = nil
                    showsFollowUp = false
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The tour and its bookmarks will remain.")
        }
        .confirmationDialog("Recover session history?", isPresented: $confirmsRecover) {
            Button("Back Up and Recover", role: .destructive) { recaps.recover() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("If the saved history cannot be read, a backup will be kept and any unsaved recaps will be saved to a new history.")
        }
    }

    private func historyControls(_ recap: BookmarkTourSessionRecap) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("Session", selection: Binding<UUID?>(
                    get: { selected?.id },
                    set: { value in
                        guard value == selected?.id || noteEditor.close() else { return }
                        selectedID = value
                        showsFollowUp = false
                    }
                )) {
                    ForEach(history) { session in
                        Text(historyTitle(session)).tag(Optional(session.id))
                    }
                }
                Button("Delete Recap…", role: .destructive) {
                    deleteID = recap.id
                    confirmsDelete = true
                }
                .disabled(recaps.loadFailed)
                Button("Clear History…", role: .destructive) {
                    confirmsClear = true
                }
                .disabled(recaps.loadFailed)
            }
            HStack {
                Text("The latest \(BookmarkTourRecapHistory.retainedPerTour) sessions are kept for each tour.")
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                Toggle("Include notes", isOn: $includeNotes)
                    .toggleStyle(.checkbox)
                Button("Copy Markdown") {
                    recaps.copy(recap, includeNotes: includeNotes)
                }
                Button("Export Markdown…") {
                    if let url = SpeakerToolExportPanel.choose(name: "Bookmark Tour Session Recap") {
                        tours.exportRecap(recap, to: url, includeNotes: includeNotes, player: player)
                    }
                }
            }
        }
    }

    private func historyTitle(_ session: BookmarkTourSessionRecap) -> String {
        let date = session.endedAt.formatted(date: .abbreviated, time: .shortened)
        let unsaved = recaps.unsaved.contains(where: { $0.id == session.id }) ? ", not saved" : ""
        let note = session.recapNoteDraft != nil ? ", unsaved note" : ""
        return "\(date), \(session.outcome.title), \(AllBookmarksLog.clock(session.totalListeningSeconds))\(unsaved)\(note)"
    }

    private func overview(_ recap: BookmarkTourSessionRecap) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(recap.outcome.title)
                .font(.headline)
                .foregroundColor(recap.outcome == .interrupted ? .orange : .primary)
            Text(recap.reason)
            if recap.resumedFromSessionID != nil {
                Text("Continued from an earlier session")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Text("Listened for \(AllBookmarksLog.clock(recap.totalListeningSeconds)) across \(recap.listenedStops.count) \(recap.listenedStops.count == 1 ? "stop" : "stops"). Reviewed: \(recap.reviewedStops.count). Skipped: \(recap.skippedStops.count). Listen again: \(recap.listenAgainStops.count).")
                .foregroundColor(.secondary)
            if recaps.unsaved.contains(where: { $0.id == recap.id }) {
                Text("This recap has not been saved to disk. You can still copy or export it.")
                    .font(.caption).foregroundColor(.red)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(6)
    }

    private func notes(_ recap: BookmarkTourSessionRecap) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Notes from this session").font(.headline)
            if recap.noteChanges.isEmpty && recap.unsavedNote == nil {
                Text("No notes were written or changed.").foregroundColor(.secondary)
            }
            ForEach(recap.noteChanges) { stop in
                VStack(alignment: .leading, spacing: 4) {
                    stopHeader(stop, recap: recap)
                    if stop.noteChanged {
                        noteText(
                            title: stop.note.isEmpty ? "Tour note deleted" : (stop.initialNote.isEmpty ? "Tour note added" : "Tour note edited"),
                            current: stop.note,
                            previous: stop.initialNote
                        )
                    }
                    if stop.bookmarkNoteChanged {
                        noteText(
                            title: stop.bookmarkNote.isEmpty ? "Bookmark note deleted" : "Bookmark note changed",
                            current: stop.bookmarkNote,
                            previous: stop.initialBookmarkNote
                        )
                    }
                }
                Divider()
            }
        }
    }

    private func noteText(title: String, current: String, previous: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundColor(.secondary)
            if !current.isEmpty {
                Text(current).textSelection(.enabled)
            }
            if !previous.isEmpty {
                Text("Previously: \(previous)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .textSelection(.enabled)
            }
        }
    }

    private func listenAgain(_ recap: BookmarkTourSessionRecap) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Listen again").font(.headline)
                Spacer()
                Button("Create Follow-up Tour from Listen Again…") {
                    followUpName = tours.suggestedRecapFollowUpName(for: recap)
                    followUpIDs = Set(recap.listenAgainStops.filter {
                        tours.recapPlaybackProblem($0.id, player: player) == nil
                    }.map { $0.id })
                    copyNotes = true
                    showsFollowUp = true
                }
                .disabled(tours.loadFailed || !recap.listenAgainStops.contains {
                    tours.recapPlaybackProblem($0.id, player: player) == nil
                })
            }
            if recap.listenAgainStops.isEmpty {
                Text("No stops were marked to listen again.").foregroundColor(.secondary)
            }
            ForEach(recap.listenAgainStops) { stop in
                stopRow(stop, recap: recap, showListening: false)
            }
        }
    }

    private func stopSection(
        _ title: String,
        stops: [BookmarkTourRecapStop],
        recap: BookmarkTourSessionRecap,
        showListening: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            if stops.isEmpty {
                Text("None").foregroundColor(.secondary)
            }
            ForEach(stops) { stop in
                stopRow(stop, recap: recap, showListening: showListening)
            }
        }
    }

    private func playbackBookmarkID(_ stop: BookmarkTourRecapStop, recap: BookmarkTourSessionRecap) -> UUID {
        var bookmarkID = stop.id
        if let restored = recap.restoredBookmark, restored.originalBookmarkID == stop.id {
            bookmarkID = restored.bookmarkID
        }
        return tours.latestRestoredBookmark(for: bookmarkID, player: player)?.id ?? bookmarkID
    }

    private func stopRow(
        _ stop: BookmarkTourRecapStop,
        recap: BookmarkTourSessionRecap,
        showListening: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            stopHeader(stop, recap: recap)
            if showListening {
                Text("\(AllBookmarksLog.clock(stop.listeningSeconds)) listened, \(stop.playback.title.lowercased())")
                    .font(.caption).foregroundColor(.secondary)
                if let description = stop.savedPositionDescription {
                    Text(description)
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            if let problem = tours.recapPlaybackProblem(playbackBookmarkID(stop, recap: recap), player: player) {
                Text(problem).font(.caption).foregroundColor(.red)
            }
        }
    }

    private func stopHeader(_ stop: BookmarkTourRecapStop, recap: BookmarkTourSessionRecap) -> some View {
        let bookmarkID = playbackBookmarkID(stop, recap: recap)
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(stop.title)
                if !stop.episode.isEmpty {
                    Text("\(stop.episode) at \(AllBookmarksLog.clock(stop.bookmarkTime))")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            Spacer()
            Button {
                _ = tours.playRecapStop(bookmarkID, from: recap, player: player)
            } label: {
                Label("Play", systemImage: "play.fill")
            }
            .disabled(tours.recapPlaybackProblem(bookmarkID, player: player) != nil)
            .accessibilityLabel("Play \(stop.title)")
        }
    }

    private func followUpEditor(_ recap: BookmarkTourSessionRecap) -> some View {
        let chosen = recap.listenAgainStops.filter { followUpIDs.contains($0.id) }.map { $0.id }
        let cleaned = BookmarkTour.clean(followUpName)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Follow-up Tour").font(.headline)
            TextField("Follow-up tour name", text: $followUpName)
                .textFieldStyle(.roundedBorder)
            Toggle("Keep notes from this session", isOn: $copyNotes)
                .toggleStyle(.checkbox)
            List(recap.listenAgainStops) { stop in
                let problem = tours.recapPlaybackProblem(stop.id, player: player)
                Toggle(isOn: Binding(
                    get: { followUpIDs.contains(stop.id) },
                    set: { value in
                        if value {
                            followUpIDs.insert(stop.id)
                        } else {
                            followUpIDs.remove(stop.id)
                        }
                    }
                )) {
                    VStack(alignment: .leading) {
                        Text(stop.title)
                        if let problem {
                            Text(problem).font(.caption).foregroundColor(.red)
                        }
                    }
                }
                .toggleStyle(.checkbox)
                .disabled(problem != nil)
            }
            HStack {
                Button("Back to Recap") { showsFollowUp = false }
                Spacer()
                Button("Create Follow-up Tour") {
                    if tours.createRecapFollowUp(
                        from: recap,
                        name: followUpName,
                        bookmarkIDs: chosen,
                        copyNotes: copyNotes,
                        player: player
                    ) != nil {
                        onFollowUpCreated()
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(tours.loadFailed || chosen.isEmpty || cleaned.isEmpty || cleaned.count > 80)
            }
        }
    }
}
