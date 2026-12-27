import SwiftUI
import AudioPlayerCore

struct BookmarkTourLinkSelection {
    var values: [UUID: BookmarkTourLinkCandidate] = [:]

    func ordered(_ candidates: [BookmarkTourLinkCandidate]) -> [BookmarkTourLinkCandidate] {
        let current = candidates.compactMap { values[$0.id] }
        let ids = Set(candidates.map { $0.id })
        let missing = values.values.filter { !ids.contains($0.id) }
            .sorted { $0.tourName < $1.tourName }
        return current + missing
    }

    func isStale(_ candidates: [BookmarkTourLinkCandidate]) -> Bool {
        values.values.contains { selected in
            guard let latest = candidates.first(where: { $0.id == selected.id }) else { return true }
            return !selected.representsSameStop(as: latest)
        }
    }

    func blocksSaving(_ candidates: [BookmarkTourLinkCandidate]) -> Bool {
        isStale(candidates) || values.values.contains { $0.problem != nil }
    }
}

struct BookmarkTourLinkSelectionView: View {
    let candidates: [BookmarkTourLinkCandidate]
    @Binding var selection: BookmarkTourLinkSelection
    let targetTitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(selection.values.count) of \(candidates.count) selected")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Button("Select All") {
                    for candidate in candidates where selection.values[candidate.id] == nil {
                        selection.values[candidate.id] = candidate
                    }
                }
                .disabled(candidates.allSatisfy { selection.values[$0.id] != nil })
                Button("Clear Selection") {
                    selection.values = [:]
                }
                .disabled(selection.values.isEmpty)
            }
            .buttonStyle(.borderless)
            .font(.caption)

            ForEach(candidates) { candidate in
                row(candidate)
            }

            ForEach(missing) { candidate in
                HStack {
                    Text("\(candidate.tourName) no longer contains the deleted bookmark.")
                        .font(.caption)
                        .foregroundColor(.red)
                    Spacer()
                    Button("Remove from Selection") {
                        selection.values[candidate.id] = nil
                    }
                }
            }
        }
    }

    private var missing: [BookmarkTourLinkCandidate] {
        let ids = Set(candidates.map { $0.id })
        return selection.values.values.filter { !ids.contains($0.id) }
            .sorted { $0.tourName < $1.tourName }
    }

    private func row(_ candidate: BookmarkTourLinkCandidate) -> some View {
        let selected = selection.values[candidate.id]
        let stale = selected.map { !$0.representsSameStop(as: candidate) } ?? false
        return VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: Binding(
                get: { selection.values[candidate.id] != nil },
                set: { enabled in
                    if enabled {
                        selection.values[candidate.id] = candidate
                    } else {
                        selection.values[candidate.id] = nil
                    }
                }
            )) {
                Text("\(candidate.tourName), stop \(candidate.position)")
                    .font(.callout.weight(.medium))
            }
            .toggleStyle(.checkbox)

            Group {
                Text("Tour note: \(candidate.original.reflection.isEmpty ? "No tour note" : candidate.original.reflection)")
                    .foregroundColor(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                if let existing = candidate.existing {
                    Text("Stop \(candidate.existingPosition ?? 0) already uses \(targetTitle ?? existing.savedTitle). The two stops will become one stop at position \(min(candidate.position, candidate.existingPosition ?? candidate.position)).")
                        .fixedSize(horizontal: false, vertical: true)
                    if let selected {
                        Text("Note for the merged stop")
                            .fontWeight(.medium)
                        TextEditor(text: Binding(
                            get: {
                                guard let value = selection.values[candidate.id] else {
                                    return candidate.combinedNote
                                }
                                return value.customNote ?? value.combinedNote
                            },
                            set: { text in
                                guard var value = selection.values[candidate.id] else { return }
                                value.customNote = text == value.combinedNote ? nil : text
                                selection.values[candidate.id] = value
                            }
                        ))
                        .frame(height: 64)
                        .border(Color.secondary.opacity(0.3))
                        .accessibilityLabel("Merged tour note for \(candidate.tourName)")
                        HStack {
                            Text("Status: \(selected.resultingStatus.title)")
                            Spacer()
                            Text("\(selected.resultingNote.count) / 1,000")
                            if selected.customNote != nil {
                                Button("Reset Note") {
                                    selection.values[candidate.id]?.customNote = nil
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                        if let problem = selected.problem {
                            Text(problem)
                                .foregroundColor(.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                        Text("Existing tour note: \(existing.reflection.isEmpty ? "No tour note" : existing.reflection)")
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text("Keeps this stop's position, status (\(candidate.original.status.title)), tour note, and autoplay time.")
                        .foregroundColor(.secondary)
                }

                if stale {
                    HStack {
                        Text("This tour changed after you selected it.")
                            .foregroundColor(.red)
                        Button("Use Latest Details") {
                            selection.values[candidate.id] = candidate
                        }
                    }
                }
            }
            .font(.caption)
            .padding(.leading, 20)
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(5)
    }
}

struct BookmarkTourRemainingLinksView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var tours: BookmarkTourModel
    @ObservedObject var autoplay: BookmarkTourAutoplayModel
    let recap: BookmarkTourSessionRecap

    @State private var expanded = false
    @State private var selection = BookmarkTourLinkSelection()
    @State private var undo: BookmarkTourLinkUndo?
    @State private var errorText: String?
    @State private var statusText: String?

    init(player: PlayerViewModel, tours: BookmarkTourModel, recap: BookmarkTourSessionRecap) {
        self.player = player
        self.tours = tours
        self.autoplay = tours.autoplay
        self.recap = recap
    }

    var body: some View {
        let candidates = tours.remainingRestoredBookmarkLinks(for: recap, player: player)
        let hasCandidates: Bool = !candidates.isEmpty || !selection.values.isEmpty
        let hasMessage: Bool = statusText != nil || errorText != nil
        let restoredBookmark: Bookmark? = recap.restoredBookmark.flatMap {
            player.bookmarkStore.bookmark(id: $0.bookmarkID)
        }
        if let bookmark = restoredBookmark, hasCandidates || hasMessage {
            VStack(alignment: .leading, spacing: 8) {
                if !candidates.isEmpty || !selection.values.isEmpty {
                    HStack {
                        Label(
                            candidates.count == 1
                                ? "1 saved tour still contains the deleted bookmark"
                                : "\(candidates.count) saved tours still contain the deleted bookmark",
                            systemImage: "link"
                        )
                        .font(.subheadline.weight(.semibold))
                        Spacer()
                        Button(expanded ? "Hide Tours" : "Link to \(bookmark.title)…") {
                            expanded.toggle()
                        }
                    }
                    if expanded {
                        Text("Choose the tours that should use the restored bookmark. Each tour keeps its own notes.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        BookmarkTourLinkSelectionView(
                            candidates: candidates,
                            selection: $selection,
                            targetTitle: bookmark.title
                        )
                        .disabled(autoplay.isActive)
                        HStack {
                            if autoplay.isActive {
                                Text("Stop autoplay before linking other tours.")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Button("Link Selected Tours") {
                                link(candidates)
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(
                                autoplay.isActive || selection.values.isEmpty
                                    || selection.blocksSaving(candidates)
                            )
                        }
                    }
                }
                if let message = statusText {
                    HStack {
                        Label(message, systemImage: "checkmark.circle")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                        if let previousLinks = undo {
                            Button("Undo Linking") {
                                do {
                                    try tours.undoRestoredBookmarkLinks(previousLinks)
                                    self.undo = nil
                                    statusText = "Linking undone"
                                    errorText = nil
                                    expanded = true
                                } catch {
                                    errorText = error.localizedDescription
                                }
                            }
                            .disabled(!tours.canUndoRestoredBookmarkLinks(previousLinks))
                        }
                    }
                }
                if let message = errorText {
                    Text(message)
                        .font(.caption)
                        .foregroundColor(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.07))
            .cornerRadius(6)
        }
    }

    private func link(_ candidates: [BookmarkTourLinkCandidate]) {
        do {
            let chosen = selection.ordered(candidates)
            undo = try tours.linkRemainingTours(chosen, from: recap, player: player)
            statusText = chosen.count == 1
                ? "Linked restored bookmark in 1 tour"
                : "Linked restored bookmark in \(chosen.count) tours"
            selection = BookmarkTourLinkSelection()
            errorText = nil
            expanded = false
        } catch {
            errorText = "Could not link the selected tours: \(error.localizedDescription)"
        }
    }
}
