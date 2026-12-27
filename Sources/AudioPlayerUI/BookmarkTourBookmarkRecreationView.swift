import SwiftUI
import AudioPlayerCore

struct BookmarkTourBookmarkRecreationView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var tours: BookmarkTourModel
    @ObservedObject var autoplay: BookmarkTourAutoplayModel
    let recap: BookmarkTourSessionRecap
    let draft: BookmarkTourCheckpointNoteDraft
    let disabled: Bool
    let onSave: (BookmarkTourBookmarkRecreation, BookmarkTourRecreationAction, String?, Bool, [BookmarkTourLinkCandidate]) -> Bool
    let onSaveAndResume: ((BookmarkTourBookmarkRecreation, String?, Bool, [BookmarkTourLinkCandidate]) -> Void)?
    let resumeDisabled: Bool

    @State private var title: String?
    @State private var restoreChoice: Bool?
    @State private var selectedTrackID: UUID?
    @State private var timeText: String?
    @State private var linkSelection = BookmarkTourLinkSelection()

    init(
        player: PlayerViewModel,
        tours: BookmarkTourModel,
        recap: BookmarkTourSessionRecap,
        draft: BookmarkTourCheckpointNoteDraft,
        disabled: Bool = false,
        onSave: @escaping (BookmarkTourBookmarkRecreation, BookmarkTourRecreationAction, String?, Bool, [BookmarkTourLinkCandidate]) -> Bool,
        onSaveAndResume: ((BookmarkTourBookmarkRecreation, String?, Bool, [BookmarkTourLinkCandidate]) -> Void)? = nil,
        resumeDisabled: Bool = false
    ) {
        self.player = player
        self.tours = tours
        self.autoplay = tours.autoplay
        self.recap = recap
        self.draft = draft
        self.disabled = disabled
        self.onSave = onSave
        self.onSaveAndResume = onSaveAndResume
        self.resumeDisabled = resumeDisabled
    }

    private var stop: BookmarkTourRecapStop? {
        recap.stops.first { $0.id == draft.stopID && $0.bookmarkID == draft.bookmarkID }
    }

    private var episodeID: UUID? {
        selectedTrackID ?? tours.suggestedRecreationEpisode(for: recap, draft: draft, player: player)
    }

    private var initialTimeText: String {
        AllBookmarksLog.clock(stop?.bookmarkTime ?? 0)
    }

    private var legacyTime: TimeInterval? {
        guard let timeText else { return stop?.bookmarkTime }
        return BookmarkTourBookmarkRecreation.parseTime(timeText)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("This bookmark was deleted", systemImage: "bookmark.slash")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.orange)
            if let plan = tours.bookmarkRecreation(
                for: recap,
                draft: draft,
                player: player,
                selectedTrackID: episodeID,
                selectedTime: legacyTime
            ) {
                content(plan)
            } else {
                Text("This stop is no longer in the session recap. Copy the draft if you need it.")
                    .font(.caption)
                    .foregroundColor(.red)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.08))
        .cornerRadius(6)
    }

    @ViewBuilder
    private func content(_ plan: BookmarkTourBookmarkRecreation) -> some View {
        let chosenTitle = title ?? plan.originalTitle
        let trimmedTitle = chosenTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let restore = plan.tourName != nil && (restoreChoice ?? plan.tourContainsOriginalStop)
        let invalidTime = plan.requiresEpisodeSelection && legacyTime == nil
        let candidates = tours.otherTourLinks(for: recap, plan: plan)
        let links = linkSelection.ordered(candidates)
        let blocked = disabled || autoplay.isActive || plan.problem != nil || invalidTime
            || linkSelection.blocksSaving(candidates)

        if plan.requiresEpisodeSelection {
            Text("This older recap did not record the original episode. Choose where to save your note.")
                .font(.caption)
                .foregroundColor(.secondary)
            HStack {
                Picker("Episode", selection: Binding<UUID?>(
                    get: { episodeID },
                    set: { selectedTrackID = $0 }
                )) {
                    Text("Choose an episode").tag(UUID?.none)
                    ForEach(tours.recreationEpisodes(player: player)) { track in
                        Text(player.displayTitle(for: track)).tag(Optional(track.id))
                    }
                }
                TextField("Time", text: Binding(
                    get: { timeText ?? initialTimeText },
                    set: { timeText = $0 }
                ))
                .frame(width: 90)
                .accessibilityLabel("Time for new bookmark")
            }
            if invalidTime {
                Text("Enter a time such as 1:20 or 80.")
                    .font(.caption)
                    .foregroundColor(.red)
            }
        } else if plan.trackID != nil {
            Label("Original location: \(plan.location)", systemImage: "mappin.and.ellipse")
                .font(.callout)
        }

        if let problem = plan.problem {
            Text(problem)
                .font(.caption)
                .foregroundColor(.red)
                .fixedSize(horizontal: false, vertical: true)
        }

        if let existing = plan.existingBookmark {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(existing.title) is already bookmarked at this time.")
                    .font(.callout.weight(.semibold))
                Text(existing.note ?? "No note")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if plan.problem == nil {
            TextField("Bookmark title", text: Binding(
                get: { title ?? plan.originalTitle },
                set: { title = $0 }
            ))
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel("New bookmark title")
            if trimmedTitle.isEmpty || trimmedTitle.count > 200 {
                Text("Enter a bookmark title of 1 to 200 characters.")
                    .font(.caption)
                    .foregroundColor(.red)
            }
        }

        if let tourName = plan.tourName {
            Toggle(isOn: Binding(
                get: { restoreChoice ?? plan.tourContainsOriginalStop },
                set: { restoreChoice = $0 }
            )) {
                Text(plan.tourContainsOriginalStop
                     ? "Restore this stop in \(tourName)"
                     : "Add this bookmark back to \(tourName)")
            }
            .toggleStyle(.checkbox)
        } else {
            Text(tours.loadFailed
                 ? "Saved tours could not be read. The bookmark can still be saved to the episode."
                 : "The original tour was deleted. The bookmark can still be saved to the episode.")
                .font(.caption)
                .foregroundColor(.secondary)
        }

        if !candidates.isEmpty || !linkSelection.values.isEmpty {
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Label("Other saved tours use this deleted bookmark", systemImage: "link")
                    .font(.subheadline.weight(.semibold))
                Text("Select any other tours to link to this bookmark. You can also link them later from the session recap.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if plan.requiresEpisodeSelection && plan.problem == nil {
                    Text("Selected tours will play the chosen location: \(plan.location).")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                BookmarkTourLinkSelectionView(
                    candidates: candidates,
                    selection: $linkSelection,
                    targetTitle: plan.existingBookmark?.title
                )
                .disabled(disabled || autoplay.isActive)
            }
        }

        if let existing = plan.existingBookmark {
            HStack {
                Button("Combine with Existing Bookmark") {
                    _ = onSave(plan, .combineWithExisting, nil, restore, links)
                }
                .disabled(!plan.canCombine)
                Button("Replace Existing Note", role: .destructive) {
                    _ = onSave(plan, .replaceExistingNote, nil, restore, links)
                }
                .disabled(plan.trimmedDraft.count > 1000)
                Button("Use Existing Bookmark") {
                    _ = onSave(plan, .keepExisting, nil, restore, links)
                }
                .help("Keep the note in \(existing.title) and finish this draft")
            }
            .disabled(blocked)
            if !plan.canCombine && !plan.trimmedDraft.isEmpty {
                Text("Combining these notes would exceed 1,000 characters.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        } else {
            HStack {
                Button("Create New Bookmark") {
                    _ = onSave(plan, .createNew, chosenTitle, restore, links)
                }
                .buttonStyle(.borderedProminent)
                if let onSaveAndResume {
                    Button("Create Bookmark & Resume") {
                        onSaveAndResume(plan, chosenTitle, restore, links)
                    }
                    .disabled(!restore || resumeDisabled)
                    .help("Create the bookmark, restore this stop to the tour, and resume autoplay")
                }
            }
            .disabled(blocked || trimmedTitle.isEmpty || trimmedTitle.count > 200 || plan.trimmedDraft.count > 1000)
        }
    }
}
