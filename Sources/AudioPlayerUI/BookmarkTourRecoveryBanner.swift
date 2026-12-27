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

    private func conflictContent(_ conflict: BookmarkTourNoteConflict) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Bookmark note conflict", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.orange)
            Text(BookmarkTourModel.recoveredNoteConflictMessage)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 12) {
                conflictNote("When drafting started", conflict.originalNote)
                conflictNote("Current bookmark note", conflict.currentNote)
                conflictNote("Recovered draft", conflict.draftNote)
            }
            HStack {
                Button("Overwrite with Draft", role: .destructive) {
                    resolve(conflict, .overwriteWithDraft)
                }
                .help("Replace the current bookmark note with the recovered draft")
                Button("Keep Current Note") {
                    resolve(conflict, .keepCurrentNote)
                }
                .help("Keep the current bookmark and tour notes and discard the recovered draft")
                Button("Combine Both Notes") {
                    resolve(conflict, .combineNotes)
                }
                .disabled(!conflict.canCombine)
                .help("Save the current bookmark note followed by the recovered draft")
            }
            .disabled(autoplay.isActive)
            if !conflict.canCombine {
                Text("Combining both notes would exceed 1,000 characters. Shorten the draft to combine them.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.1))
        .cornerRadius(6)
    }

    private func conflictNote(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption.weight(.semibold))
            ScrollView {
                Text(text.isEmpty ? "No note" : text)
                    .font(.caption)
                    .foregroundColor(text.isEmpty ? .secondary : .primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 54)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func resolve(_ conflict: BookmarkTourNoteConflict, _ resolution: BookmarkTourNoteConflictResolution) {
        resumeError = nil
        tours.resolveRecoveredNoteConflict(conflict, with: resolution, player: player)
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
                    let conflict = recovered.noteConflict(with: player.bookmarkStore.bookmark(id: draft.bookmarkID))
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
                        Text(player.bookmarkStore.bookmark(id: draft.bookmarkID) == nil
                             ? "Save this draft to a new bookmark or to the bookmark at the original time."
                             : (conflict == nil ? "Saving updates this bookmark's note." : "Choose how to resolve the conflicting notes below."))
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("\(draft.text.trimmingCharacters(in: .whitespacesAndNewlines).count) / 1,000")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    if player.bookmarkStore.bookmark(id: draft.bookmarkID) == nil {
                        BookmarkTourBookmarkRecreationView(
                            player: player,
                            tours: tours,
                            recap: recap,
                            draft: draft,
                            onSave: { plan, action, title, restore, links in
                                resumeError = nil
                                return tours.recreateRecoveredBookmark(
                                    plan,
                                    action: action,
                                    title: title,
                                    restoreToTour: restore,
                                    otherTours: links,
                                    player: player
                                )
                            },
                            onSaveAndResume: { plan, title, restore, links in
                                resumeError = nil
                                guard tours.recreateRecoveredBookmark(
                                    plan,
                                    action: .createNew,
                                    title: title,
                                    restoreToTour: restore,
                                    otherTours: links,
                                    player: player
                                ) else { return }
                                if tours.resumeRecoveredSession(player: player) {
                                    onResumed(recap.tourID)
                                } else {
                                    resumeError = "The bookmark was created, but autoplay could not resume: "
                                        + (autoplay.continuationError ?? tours.checkpointError ?? "Unknown error")
                                }
                            },
                            resumeDisabled: blocked != nil
                        )
                        .id(draft.bookmarkID)
                    }
                    if let conflict {
                        conflictContent(conflict)
                    }
                    HStack {
                        if conflict == nil && player.bookmarkStore.bookmark(id: draft.bookmarkID) != nil {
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
                        }
                        Button("Discard Draft", role: .destructive) {
                            resumeError = nil
                            tours.discardRecoveredNoteDraft()
                        }
                    }
                }
                .padding(.vertical, 4)
            } else if let restored = recap.restoredBookmark,
                      let bookmark = player.bookmarkStore.bookmark(id: restored.bookmarkID) {
                HStack {
                    Label("Saved to bookmark \(bookmark.title)", systemImage: "checkmark.circle")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Button("Play Restored Bookmark") {
                        if !tours.playRecapStop(bookmark.id, from: recap, player: player) {
                            resumeError = tours.recaps.errorText ?? "Could not play the restored bookmark"
                        }
                    }
                    .disabled(autoplay.isActive || tours.recapPlaybackProblem(bookmark.id, player: player) != nil)
                }
            } else if let note = recap.unsavedNote {
                Text("Unsaved note: \(note.text)")
                    .font(.caption)
                    .lineLimit(2)
                    .foregroundColor(.secondary)
            }
            if let noteError = tours.recoveredNoteError,
               !(noteError == BookmarkTourModel.recoveredNoteConflictMessage
                 && recovered.noteDraft != nil) {
                Text(noteError)
                    .font(.caption)
                    .foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            BookmarkTourRestorationChainsView(
                player: player,
                tours: tours,
                recap: recap
            )
            .id(recap.id)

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
                .disabled(blocked != nil)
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
