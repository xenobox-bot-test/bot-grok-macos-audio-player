import SwiftUI
import AudioPlayerCore

struct BookmarkTourRecoveryBanner: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var tours: BookmarkTourModel
    @ObservedObject var autoplay: BookmarkTourAutoplayModel
    let openRecap: (BookmarkTourSessionRecap) -> Void
    let onResumed: (UUID) -> Void
    let resumeBlockedReason: String?

    @State private var resumeError: String?
    @State private var confirmsClear = false

    init(
        player: PlayerViewModel,
        tours: BookmarkTourModel,
        resumeBlockedReason: String? = nil,
        openRecap: @escaping (BookmarkTourSessionRecap) -> Void,
        onResumed: @escaping (UUID) -> Void
    ) {
        self.player = player
        self.tours = tours
        self.autoplay = tours.autoplay
        self.resumeBlockedReason = resumeBlockedReason
        self.openRecap = openRecap
        self.onResumed = onResumed
    }

    var body: some View {
        if tours.recoveredSession != nil || tours.checkpointError != nil {
            VStack(alignment: .leading, spacing: 8) {
                if let recovered = tours.recoveredSession {
                    recoveredContent(recovered)
                }
                if let error = tours.checkpointError {
                    HStack(alignment: .top) {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundColor(.red)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        if !autoplay.isActive {
                            Button("Try Again") { tours.retryCheckpointRecovery() }
                            if tours.canClearCheckpoint {
                                Button("Clear Checkpoint", role: .destructive) {
                                    confirmsClear = true
                                }
                            }
                        }
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.08))
            .cornerRadius(8)
            .confirmationDialog("Clear the autoplay checkpoint?", isPresented: $confirmsClear) {
                Button("Clear Checkpoint", role: .destructive) {
                    tours.clearCheckpoint()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The checkpoint file will be removed. Session recaps already saved in your history will remain.")
            }
        }
    }

    private func recoveredContent(_ recovered: BookmarkTourRecoveredSession) -> some View {
        let recap = tours.recaps.allSessions.first(where: { $0.id == recovered.id }) ?? recovered.recap
        let plan = recap.remainingStops(in: tours.saved.tour(recap.tourID))
        let title = recovered.currentStop?.title ?? "Bookmark"
        let blocked: String? = resumeBlockedReason
            ?? (autoplay.isActive ? "Stop the current autoplay before resuming this session" : nil)
            ?? (tours.loadFailed ? "Recover saved bookmark tours before starting autoplay" : nil)
            ?? plan.unavailableReason
        return VStack(alignment: .leading, spacing: 6) {
            Label("Recovered autoplay: \(recap.tourName)", systemImage: "arrow.counterclockwise.circle")
                .font(.headline)
            if recovered.wasOnBreak {
                Text("Stopped during a note break after \(title) at \(AllBookmarksLog.clock(recovered.audioPosition))")
                if let next = plan.stops.first {
                    Text("Next stop: \(next.title)").foregroundColor(.secondary)
                }
            } else {
                Text("\(title): stopped at \(AllBookmarksLog.clock(recovered.audioPosition)), \(AllBookmarksLog.clock(max(0, recovered.remainingSeconds).rounded(.up))) remaining")
            }
            if let draft = recovered.noteDraft {
                VStack(alignment: .leading, spacing: 6) {
                    let stopTitle = recap.stops.first(where: { $0.id == draft.stopID })?.title ?? "Bookmark"
                    Text("Unsaved note for \(stopTitle)")
                        .font(.subheadline.weight(.semibold))
                    TextEditor(text: Binding(
                        get: { tours.recoveredSession?.noteDraft?.text ?? "" },
                        set: { tours.editRecoveredNoteDraft($0) }
                    ))
                    .frame(height: 70)
                    .border(Color.secondary.opacity(0.3))
                    .accessibilityLabel("Recovered note draft")
                    HStack {
                        Text("Saving updates this bookmark's note.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("\(draft.text.trimmingCharacters(in: .whitespacesAndNewlines).count) / 1,000")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    if player.bookmarkStore.bookmark(id: draft.bookmarkID) == nil && tours.recoveredNoteError == nil {
                        Text("This bookmark was deleted, so the note cannot be saved. Copy the text if you need it, or choose Discard Draft.")
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                    HStack {
                        Button("Save Note") {
                            resumeError = nil
                            tours.saveRecoveredNoteDraft(player: player)
                        }
                        Button("Save & Resume") {
                            resumeError = nil
                            if tours.saveRecoveredNoteDraftAndResume(player: player) {
                                onResumed(recap.tourID)
                            }
                        }
                        .disabled(blocked != nil)
                        Button("Discard Draft", role: .destructive) {
                            resumeError = nil
                            tours.discardRecoveredNoteDraft()
                        }
                    }
                }
                .padding(.vertical, 4)
            } else if let note = recap.unsavedNote {
                Text("Unsaved note: \(note.text)")
                    .font(.caption)
                    .lineLimit(2)
                    .foregroundColor(.secondary)
            }
            if let noteError = tours.recoveredNoteError {
                Text(noteError)
                    .font(.caption)
                    .foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let missing = plan.missingDescription {
                Text(missing).font(.caption).foregroundColor(.secondary)
            }
            if let blocked {
                Text(blocked).font(.caption).foregroundColor(.secondary)
            }
            if let resumeError {
                Text(resumeError).font(.caption).foregroundColor(.red)
            }
            HStack {
                Button("Resume from Saved Position") {
                    resumeError = nil
                    if tours.resumeRecoveredSession(player: player) {
                        onResumed(recap.tourID)
                    } else {
                        resumeError = autoplay.continuationError ?? tours.checkpointError ?? "Could not resume autoplay"
                    }
                }
                .disabled(blocked != nil || recovered.noteDraft != nil)
                Button("Open Recap") { openRecap(recap) }
                Spacer()
                Button("Dismiss") {
                    resumeError = nil
                    tours.dismissRecoveredSession()
                }
                .help(recovered.noteDraft != nil ? "Keep this unsaved note in the session recap and close the banner" : "Close the recovered session banner")
            }
        }
    }
}
