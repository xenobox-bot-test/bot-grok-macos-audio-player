import AppKit
import SwiftUI
import AudioPlayerCore

struct BookmarkTourRecapNoteView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var tours: BookmarkTourModel
    @ObservedObject var autoplay: BookmarkTourAutoplayModel
    @ObservedObject var editor: BookmarkTourRecapNoteEditor
    let recap: BookmarkTourSessionRecap

    @State private var confirmsDiscard = false

    var body: some View {
        if recap.unsavedNote != nil || recap.recoveredNoteDraft != nil
            || editor.sessionID == recap.id
            || (editor.statusSessionID == recap.id && editor.statusText != nil)
            || (editor.errorSessionID == recap.id && editor.errorText != nil) {
            VStack(alignment: .leading, spacing: 8) {
                if editor.sessionID == recap.id, let draft = editor.draft {
                    editing(draft)
                } else if let unsaved = recap.unsavedNote {
                    summary(unsaved.bookmarkID, text: unsaved.text)
                } else if let recovered = recap.recoveredNoteDraft {
                    summary(recovered.bookmarkID, text: recovered.text)
                }
                if editor.errorSessionID == recap.id, let error = editor.errorText,
                   !(error == BookmarkTourModel.recoveredNoteConflictMessage
                     && editor.sessionID == recap.id
                     && editor.conflict(player: player) != nil) {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if editor.sessionID == recap.id && editor.changedElsewhere {
                    HStack {
                        Button("Copy My Draft") {
                            copy(editor.draft?.text ?? "")
                        }
                        Button("Reload Latest Draft") {
                            editor.discardLocalEditsAndClose()
                            editor.open(sessionID: recap.id, tours: tours)
                        }
                        Button("Close Editor") {
                            editor.discardLocalEditsAndClose()
                        }
                    }
                }
                if editor.statusSessionID == recap.id, let status = editor.statusText {
                    HStack {
                        Label(status, systemImage: "checkmark.circle")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        if let restored = recap.restoredBookmark,
                           let bookmark = player.bookmarkStore.bookmark(id: restored.bookmarkID) {
                            Spacer()
                            Button {
                                _ = tours.playRecapStop(bookmark.id, from: recap, player: player)
                            } label: {
                                Label("Play Restored Bookmark", systemImage: "play.fill")
                            }
                            .disabled(autoplay.isActive || tours.recapPlaybackProblem(bookmark.id, player: player) != nil)
                        }
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.07))
            .cornerRadius(6)
            .confirmationDialog("Discard this unsaved note?", isPresented: $confirmsDiscard) {
                Button("Discard Draft", role: .destructive) {
                    editor.discard()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The current bookmark note will remain unchanged.")
            }
        }
    }

    private func title(for bookmarkID: UUID) -> String {
        recap.stops.first { $0.bookmarkID == bookmarkID }?.title ?? "Bookmark"
    }

    private func summary(_ bookmarkID: UUID, text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Unsaved note for \(title(for: bookmarkID))", systemImage: "square.and.pencil")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.orange)
                Spacer()
                Button("Review Unsaved Note") {
                    editor.open(sessionID: recap.id, tours: tours)
                }
            }
            Text(text.isEmpty ? "The note was cleared." : text)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func editing(_ draft: BookmarkTourCheckpointNoteDraft) -> some View {
        let bookmark = player.bookmarkStore.bookmark(id: draft.bookmarkID)
        let conflict = editor.conflict(player: player)
        let count = draft.text.trimmingCharacters(in: .whitespacesAndNewlines).count
        let tourItem = tours.saved.tour(recap.tourID)?.items.first { $0.id == draft.stopID }
        return VStack(alignment: .leading, spacing: 8) {
            Label("Edit unsaved note for \(title(for: draft.bookmarkID))", systemImage: "square.and.pencil")
                .font(.headline)
            TextEditor(text: Binding(
                get: { editor.draft?.text ?? "" },
                set: { editor.edit($0) }
            ))
            .frame(height: 90)
            .border(Color.secondary.opacity(0.3))
            .accessibilityLabel("Unsaved recap note")
            HStack {
                Text("Your edits stay in this recap until you save or discard the note.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Text("\(count) / 1,000")
                    .font(.caption)
                    .foregroundColor(count > 1000 ? .red : .secondary)
            }
            if let bookmark {
                if conflict == nil {
                    noteColumn("Current bookmark note", bookmark.note ?? "")
                }
            } else {
                BookmarkTourBookmarkRecreationView(
                    player: player,
                    tours: tours,
                    recap: tours.recaps.allSessions.first(where: { $0.id == recap.id }) ?? recap,
                    draft: draft,
                    disabled: editor.changedElsewhere,
                    onSave: { plan, action, title, restore, links in
                        editor.recreateBookmark(
                            plan,
                            action: action,
                            title: title,
                            restoreToTour: restore,
                            otherTours: links,
                            player: player
                        )
                    }
                )
                .id(draft.bookmarkID)
            }
            if let tourItem, tourItem.reflection != draft.originalTourNote {
                VStack(alignment: .leading, spacing: 3) {
                    Text("The tour note changed separately and will be kept.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(tourItem.reflection.isEmpty ? "No tour note" : tourItem.reflection)
                        .font(.caption)
                        .textSelection(.enabled)
                }
            }
            if let conflict {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Bookmark note conflict", systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.orange)
                    Text(BookmarkTourModel.recoveredNoteConflictMessage)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .top, spacing: 12) {
                        noteColumn("When drafting started", conflict.originalNote)
                        noteColumn("Current bookmark note", conflict.currentNote)
                        noteColumn("Unsaved draft", conflict.draftNote)
                    }
                    HStack {
                        Button("Overwrite with Draft", role: .destructive) {
                            editor.resolve(conflict, with: .overwriteWithDraft, player: player)
                        }
                        Button("Keep Current Note") {
                            editor.resolve(conflict, with: .keepCurrentNote, player: player)
                        }
                        Button("Combine Both Notes") {
                            editor.resolve(conflict, with: .combineNotes, player: player)
                        }
                        .disabled(!conflict.canCombine)
                    }
                    .disabled(autoplay.isActive || editor.changedElsewhere)
                    if !conflict.canCombine {
                        Text("Combining both notes would exceed 1,000 characters. Shorten the draft to combine them.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(8)
                .background(Color.orange.opacity(0.1))
                .cornerRadius(6)
            }
            if autoplay.isActive {
                Text("Stop the current autoplay before saving this note.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            HStack {
                if conflict == nil && bookmark != nil {
                    Button("Save Note") {
                        editor.save(player: player)
                    }
                    .disabled(count > 1000 || autoplay.isActive || editor.changedElsewhere)
                }
                Button("Keep for Later") {
                    editor.close()
                }
                Button("Copy Draft") {
                    copy(draft.text)
                }
                Spacer()
                Button("Discard Draft", role: .destructive) {
                    confirmsDiscard = true
                }
                .disabled(editor.changedElsewhere)
            }
        }
    }

    private func noteColumn(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption.weight(.semibold))
            Text(text.isEmpty ? "No note" : text)
                .font(.caption)
                .foregroundColor(text.isEmpty ? .secondary : .primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
