import SwiftUI
import AudioPlayerCore

@MainActor
extension SpeakerShadowingModel {
    @discardableResult
    func restoreCoachingRevision(
        _ revision: ShadowingCoachingRevision,
        for key: ShadowingReviewKey,
        expectedTurn: SpeakerTurn,
        expectedNote: ShadowingCoachingNote?
    ) -> Bool {
        guard canUseDailyReview(), let player else { return false }
        guard player.speakerMap.saved.turns.first(where: { $0.id == key.cardID }) == expectedTurn else {
            storage.errorText = "This turn changed or was removed in Speaker Map. Update the practice deck before restoring a coaching note"
            return false
        }
        let date = now()
        let success = storage.change("Restored coaching note", recordUndo: false) { state in
            try state.restoreCoachingRevision(
                revision,
                for: key,
                expectedTurn: expectedTurn,
                expectedNote: expectedNote,
                at: date
            )
        }
        if success { updateCoachingNoteUndoHistory(for: key) }
        return success
    }

    @discardableResult
    func clearCoachingRevisions(
        for key: ShadowingReviewKey,
        expected: [ShadowingCoachingRevision],
        expectedNote: ShadowingCoachingNote?
    ) -> Bool {
        guard canUseDailyReview() else { return false }
        let success = storage.change("Cleared coaching revision history", recordUndo: false) { state in
            try state.clearCoachingRevisions(for: key, expected: expected, expectedNote: expectedNote)
        }
        if success { updateCoachingNoteUndoHistory(for: key) }
        return success
    }
}

private struct ShadowingCoachingClearRequest {
    var revisions: [ShadowingCoachingRevision]
    var note: ShadowingCoachingNote?
}

struct ShadowingCoachingRevisionsView: View {
    @ObservedObject var shadowing: SpeakerShadowingModel
    let entry: ShadowingReviewEntry
    let comparison: ShadowingCoachingRevisionComparison

    @State private var error: String?
    @State private var confirmsClear = false
    @State private var clearRequest: ShadowingCoachingClearRequest?

    private var blocked: Bool {
        shadowing.storage.loadFailed || shadowing.sourceFailed
    }

    private var previous: [ShadowingCoachingRevision] {
        entry.card.coachingRevisions ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if previous.isEmpty {
                if let current = comparison.versions.first {
                    Text("Version \(current.number): \(current.score.description). Edit or delete this coaching note to start keeping revision history.")
                        .font(.caption).foregroundColor(.secondary)
                }
            } else {
                DisclosureGroup("Revision history — \(previous.count) previous \(previous.count == 1 ? "version" : "versions")") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Each version counts only the retained practice recorded while that version was active. Restoring a version starts a new practice period and keeps the current note in history.")
                            .font(.caption).foregroundColor(.secondary)
                        ForEach(Array(comparison.versions.reversed())) { version in
                            versionRow(version)
                        }
                        if comparison.withoutNote.attempts > 0 {
                            Text("Practice after deleting a coaching note: \(comparison.withoutNote.description)")
                                .font(.caption).foregroundColor(.secondary)
                        }
                        if let first = previous.first, first.number > 1 {
                            Text("Only the most recent \(ShadowingCard.maximumCoachingRevisions) previous versions are kept.")
                                .font(.caption).foregroundColor(.secondary)
                        }
                        HStack {
                            Spacer()
                            Button("Clear Revision History…", role: .destructive) {
                                clearRequest = ShadowingCoachingClearRequest(revisions: previous, note: entry.card.coachingNote)
                                confirmsClear = true
                            }
                            .disabled(blocked)
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.callout)
            }
            if let error {
                HStack(alignment: .top) {
                    Text(error).foregroundColor(.red)
                    Spacer()
                    Button("Dismiss") { self.error = nil }
                }
                .font(.callout)
            }
        }
        .confirmationDialog("Clear this card's coaching revision history?", isPresented: $confirmsClear) {
            Button("Clear Revision History", role: .destructive) {
                guard let request = clearRequest else { return }
                if shadowing.clearCoachingRevisions(for: entry.key, expected: request.revisions, expectedNote: request.note) {
                    error = nil
                } else {
                    error = shadowing.storage.errorText ?? "Could not clear coaching revision history"
                }
                clearRequest = nil
            }
            Button("Cancel", role: .cancel) { clearRequest = nil }
        } message: {
            Text("Previous versions will be permanently removed. The current coaching note and practice progress will be kept.")
        }
    }

    private func matchesCurrent(_ version: ShadowingCoachingVersionResult) -> Bool {
        guard let current = entry.card.coachingNote else { return false }
        return current.text == version.note.text
            && current.focus == version.note.focus
            && current.turn == entry.card.turn
    }

    private func versionRow(_ version: ShadowingCoachingVersionResult) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text("Version \(version.number) — \(version.status)")
                    .font(.callout.weight(.semibold))
                Text(version.note.focus.title)
                    .font(.caption).foregroundColor(.secondary)
                if comparison.highestSuccessIDs.contains(version.id) {
                    Label("Highest success rate", systemImage: "checkmark.circle.fill")
                        .font(.caption).foregroundColor(.green)
                }
                Spacer()
            }
            Text(period(version))
                .font(.caption).foregroundColor(.secondary)
            Text(version.note.text)
                .font(.callout)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 10) {
                Text("Success: \(version.score.description)")
                    .font(.callout)
                ProgressView(value: version.score.rate ?? 0)
                    .frame(width: 100)
                    .accessibilityLabel("Version \(version.number) success rate")
                if version.changeFromPrevious != nil {
                    Text(version.changeDescription)
                        .font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                if let revision = version.revision {
                    Button("Restore Version \(version.number)") {
                        if shadowing.restoreCoachingRevision(
                            revision,
                            for: entry.key,
                            expectedTurn: entry.card.turn,
                            expectedNote: entry.card.coachingNote
                        ) {
                            error = nil
                        } else {
                            error = shadowing.storage.errorText ?? "Could not restore this coaching version"
                        }
                    }
                    .disabled(blocked || shadowing.sourceChanged(entry.card) || matchesCurrent(version))
                    .help(matchesCurrent(version)
                          ? "The current coaching note already has this text and focus"
                          : "Use this version as the current coaching note")
                }
            }
            if let restored = version.note.restoredFrom {
                Text("Restored from version \(restored)")
                    .font(.caption).foregroundColor(.secondary)
            }
            if version.outdated {
                Text(version.isCurrent
                     ? "This version was written for a different speaker turn."
                     : "This version was written for a different speaker turn. Restoring it applies its advice to the current turn.")
                    .font(.caption).foregroundColor(.orange)
            }
            if version.ignoredAttempts > 0 {
                Text("Ignored \(version.ignoredAttempts) attempts recorded for a different speaker turn.")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(8)
        .background(version.isCurrent ? Color.accentColor.opacity(0.08) : Color.secondary.opacity(0.06))
        .cornerRadius(6)
    }

    private func period(_ version: ShadowingCoachingVersionResult) -> String {
        let start = version.note.updatedAt.formatted(date: .abbreviated, time: .shortened)
        if let revision = version.revision {
            return "\(start) – \(revision.endedAt.formatted(date: .abbreviated, time: .shortened))"
        }
        return "Since \(start)"
    }
}
