import SwiftUI
import AudioPlayerCore

struct ReviewSmartCollectionBaselineBar: View {
    @ObservedObject var library: ReviewNotesLibraryModel
    let collection: ReviewSmartCollection

    var body: some View {
        let diff = library.smartCollectionDiff(for: collection.id)
        HStack(spacing: 8) {
            if let diff {
                Label(
                    library.smartCollectionDiffSummary(diff),
                    systemImage: diff.hasChanges ? "sparkles" : "checkmark.circle"
                )
                .font(.caption)
                .foregroundColor(diff.addedCount > 0 ? .accentColor : .secondary)
                Spacer()
                Button(library.showingNewOnlyForSmartCollection ? "Show All" : "New Only (\(diff.addedCount))") {
                    _ = library.toggleShowNewOnlyForActiveCollection()
                }
                .disabled(library.activeSmartCollectionHasChanges)
                .accessibilityIdentifier("reviewSmartCollectionToggleNewOnlyButton")
                if diff.addedCount > 0 {
                    Button {
                        _ = library.createPlaylistFromNewSmartCollectionClips(collection.id, play: true)
                    } label: {
                        Label("Play New", systemImage: "play.fill")
                    }
                    .disabled(!library.canChange)
                    .accessibilityIdentifier("reviewSmartCollectionPlayNewButton")
                }
                Button("Mark Checked") {
                    _ = library.markSmartCollectionChecked(collection.id)
                }
                .disabled(!library.canChange)
                .accessibilityIdentifier("reviewSmartCollectionMarkCheckedButton")
                Button("Clear Baseline") {
                    _ = library.clearSmartCollectionSnapshot(collection.id)
                }
                .disabled(!library.canChange)
                .accessibilityIdentifier("reviewSmartCollectionClearBaselineButton")
            } else {
                Text("Track which clips are new the next time you review this collection.")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Spacer()
                Button("Track New Clips") {
                    _ = library.markSmartCollectionChecked(collection.id)
                }
                .disabled(!library.canChange)
                .accessibilityIdentifier("reviewSmartCollectionTrackNewButton")
            }
        }
        .controlSize(.small)
    }
}
