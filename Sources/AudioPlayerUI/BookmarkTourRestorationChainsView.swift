import SwiftUI
import AudioPlayerCore

struct BookmarkTourChainGroupsView: View {
    let groups: [BookmarkTourChainGroup]
    let editable: Bool
    let onEdit: (Int, String?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(group.paths) { path in
                        Text(path.description)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("\(group.destination.episode) at \(AllBookmarksLog.clock(group.destination.bookmark.time))")
                        .foregroundColor(.secondary)
                    if group.merged {
                        Text("Duplicate stops will become one stop.")
                            .foregroundColor(.secondary)
                        if editable {
                            TextEditor(text: Binding<String>(
                                get: { group.customNote ?? group.defaultNote },
                                set: { text in
                                    onEdit(index, text == group.defaultNote ? nil : text)
                                }
                            ))
                            .frame(height: 60)
                            .border(Color.secondary.opacity(0.3))
                            .accessibilityLabel("Merged note for \(group.destination.bookmark.title)")
                            HStack {
                                Text("\(group.note.count) / 1,000")
                                    .foregroundColor(group.note.count > 1000 ? .red : .secondary)
                                Spacer()
                                if group.customNote != nil {
                                    Button("Reset Note") {
                                        onEdit(index, nil)
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                        } else {
                            Text("Merged note: \(group.defaultNote.isEmpty ? "No note" : group.defaultNote)")
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .font(.caption)
        .padding(.leading, 20)
    }
}

struct BookmarkTourRestorationChainsView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var tours: BookmarkTourModel
    @ObservedObject var recaps: BookmarkTourRecapModel
    @ObservedObject var autoplay: BookmarkTourAutoplayModel
    let recap: BookmarkTourSessionRecap
    let editingNote: Bool

    @State private var chainExpanded = false
    @State private var chainChoices: [UUID: UUID] = [:]
    @State private var chainTours: [UUID: BookmarkTourChainTour] = [:]
    @State private var chainRecaps: [UUID: BookmarkTourChainRecap] = [:]
    @State private var chainUndo: BookmarkTourChainUndo?
    @State private var chainError: String?
    @State private var chainStatus: String?

    init(
        player: PlayerViewModel,
        tours: BookmarkTourModel,
        recap: BookmarkTourSessionRecap,
        editingNote: Bool = false
    ) {
        self.player = player
        self.tours = tours
        self.recaps = tours.recaps
        self.autoplay = tours.autoplay
        self.recap = recap
        self.editingNote = editingNote
    }

    private var selectionCount: Int {
        chainTours.count + chainRecaps.count
    }

    var body: some View {
        let plan = tours.restorationChainPlan(for: recap, choices: chainChoices, player: player)
        let visible = plan.needsChainRepair || selectionCount > 0
            || chainStatus != nil || chainError != nil
            || (!chainChoices.isEmpty && !plan.isEmpty)
        if visible {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Reconnect deleted bookmarks to their latest versions", systemImage: "arrow.triangle.branch")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button(chainExpanded ? "Hide Reconnection" : "Review Reconnection…") {
                        chainExpanded.toggle()
                    }
                }
                if chainExpanded {
                    details(plan)
                }
                messages
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.07))
            .cornerRadius(6)
        }
    }

    @ViewBuilder
    private func details(_ plan: BookmarkTourChainPlan) -> some View {
        Text("Each deleted bookmark is traced through every restoration until a bookmark that still exists is found. Choose which tours and session recaps to reconnect.")
            .font(.caption)
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)

        ForEach(plan.resolutions) { resolution in
            resolutionRow(resolution)
        }

        HStack {
            Text("\(selectionCount) selected")
                .foregroundColor(.secondary)
            Spacer()
            Button("Select All Available") {
                for candidate in plan.tours where chainTours[candidate.id] == nil {
                    chainTours[candidate.id] = candidate
                }
                for candidate in plan.recaps where chainRecaps[candidate.id] == nil {
                    chainRecaps[candidate.id] = candidate
                }
            }
            Button("Clear Selection") {
                clearSelection()
            }
            .disabled(selectionCount == 0)
        }
        .buttonStyle(.borderless)
        .font(.caption)
        .disabled(autoplay.isActive)

        if !plan.tours.isEmpty {
            Text("Saved tours")
                .font(.callout.weight(.semibold))
            ForEach(plan.tours) { candidate in
                tourRow(candidate)
            }
        }

        if !plan.recaps.isEmpty {
            Text("Session recaps")
                .font(.callout.weight(.semibold))
            ForEach(plan.recaps) { candidate in
                recapRow(candidate)
            }
        }

        if hasMissingSelection(plan) {
            HStack {
                Text("Some selected tours or session recaps are no longer available for reconnection.")
                    .foregroundColor(.red)
                Spacer()
                Button("Clear Selection") {
                    clearSelection()
                }
            }
            .font(.caption)
        }

        if autoplay.isActive {
            Text("Stop autoplay before reconnecting restored bookmarks.")
                .font(.caption)
                .foregroundColor(.secondary)
        } else if editingNote {
            Text("Close the note editor before reconnecting restored bookmarks.")
                .font(.caption)
                .foregroundColor(.secondary)
        }

        HStack {
            Spacer()
            Button("Reconnect Selected") {
                apply(plan)
            }
            .buttonStyle(.borderedProminent)
            .disabled(
                autoplay.isActive || editingNote || selectionCount == 0 || blocked(plan)
            )
        }
    }

    @ViewBuilder
    private func resolutionRow(_ resolution: BookmarkTourRestorationResolution) -> some View {
        if resolution.isAmbiguous {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(resolution.originalTitle) was restored to more than one bookmark. Choose which one to use.")
                    .font(.caption.weight(.medium))
                Picker("Bookmark to use", selection: Binding<UUID?>(
                    get: { chainChoices[resolution.id] },
                    set: { choice in
                        chainChoices[resolution.id] = choice
                        clearSelection()
                    }
                )) {
                    Text("Choose a bookmark").tag(UUID?.none)
                    ForEach(resolution.paths) { path in
                        Text(path.description).tag(Optional(path.targetID))
                    }
                }
                .disabled(autoplay.isActive)
            }
        } else if let problem = resolution.problem {
            Text("\(resolution.originalTitle): \(problem)")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else if let path = resolution.paths.first, path.steps > 1 {
            HStack {
                Text(path.description)
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button {
                    if !tours.playRecapStop(path.targetID, from: recap, player: player) {
                        chainError = recaps.errorText ?? "The restored bookmark could not be played"
                    }
                } label: {
                    Label("Play Latest", systemImage: "play.fill")
                }
                .buttonStyle(.borderless)
                .disabled(autoplay.isActive)
            }
        }
    }

    private func tourRow(_ candidate: BookmarkTourChainTour) -> some View {
        let chosen = chainTours[candidate.id]
        let stale = chosen.map { !$0.representsSameChange(as: candidate) } ?? false
        return VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: Binding<Bool>(
                get: { chainTours[candidate.id] != nil },
                set: { enabled in
                    chainTours[candidate.id] = enabled ? candidate : nil
                }
            )) {
                Text(candidate.before.name)
                    .font(.callout.weight(.medium))
            }
            .toggleStyle(.checkbox)

            BookmarkTourChainGroupsView(
                groups: (chosen ?? candidate).groups,
                editable: chosen != nil,
                onEdit: { index, text in
                    guard var value = chainTours[candidate.id], value.groups.indices.contains(index) else { return }
                    value.groups[index].customNote = text
                    chainTours[candidate.id] = value
                }
            )
            if let problem = (chosen ?? candidate).problem {
                Text(problem)
                    .font(.caption)
                    .foregroundColor(.red)
            }
            if stale {
                HStack {
                    Text("This tour or its restored bookmark changed after you selected it.")
                        .foregroundColor(.red)
                    Button("Use Latest Details") {
                        chainTours[candidate.id] = candidate
                    }
                }
                .font(.caption)
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(5)
        .disabled(autoplay.isActive)
    }

    private func recapRow(_ candidate: BookmarkTourChainRecap) -> some View {
        let chosen = chainRecaps[candidate.id]
        let stale = chosen.map { !$0.representsSameChange(as: candidate) } ?? false
        return VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: Binding<Bool>(
                get: { chainRecaps[candidate.id] != nil },
                set: { enabled in
                    chainRecaps[candidate.id] = enabled ? candidate : nil
                }
            )) {
                Text("\(candidate.before.tourName), \(candidate.before.endedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.callout.weight(.medium))
            }
            .toggleStyle(.checkbox)

            BookmarkTourChainGroupsView(
                groups: (chosen ?? candidate).groups,
                editable: chosen != nil,
                onEdit: { index, text in
                    guard var value = chainRecaps[candidate.id], value.groups.indices.contains(index) else { return }
                    value.groups[index].customNote = text
                    chainRecaps[candidate.id] = value
                }
            )
            if let draft = candidate.before.recapNoteDraft,
               candidate.groups.contains(where: { group in
                   group.paths.contains { $0.originalID == draft.bookmarkID }
               }) {
                Text("Keeps your unsaved note so you can save it to the latest bookmark: \(draft.text)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.leading, 20)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let problem = (chosen ?? candidate).problem {
                Text(problem)
                    .font(.caption)
                    .foregroundColor(.red)
            }
            if stale {
                HStack {
                    Text("This session recap or its restored bookmark changed after you selected it.")
                        .foregroundColor(.red)
                    Button("Use Latest Details") {
                        chainRecaps[candidate.id] = candidate
                    }
                }
                .font(.caption)
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(5)
        .disabled(autoplay.isActive)
    }

    @ViewBuilder
    private var messages: some View {
        if let status = chainStatus {
            HStack {
                Label(status, systemImage: "checkmark.circle")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                if let previous = chainUndo {
                    Button("Undo Reconnection") {
                        do {
                            try tours.undoRestorationChains(previous)
                            chainUndo = nil
                            chainStatus = "Reconnection undone"
                            chainError = nil
                            chainExpanded = true
                        } catch {
                            chainError = error.localizedDescription
                        }
                    }
                    .disabled(editingNote || !tours.canUndoRestorationChains(previous))
                }
            }
        }
        if let message = chainError {
            HStack {
                Text(message)
                    .font(.caption)
                    .foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Dismiss") {
                    chainError = nil
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private func clearSelection() {
        chainTours = [:]
        chainRecaps = [:]
    }

    private func hasMissingSelection(_ plan: BookmarkTourChainPlan) -> Bool {
        chainTours.keys.contains { id in !plan.tours.contains { $0.id == id } }
            || chainRecaps.keys.contains { id in !plan.recaps.contains { $0.id == id } }
    }

    private func blocked(_ plan: BookmarkTourChainPlan) -> Bool {
        if hasMissingSelection(plan) { return true }
        for candidate in plan.tours {
            if let chosen = chainTours[candidate.id] {
                if !chosen.representsSameChange(as: candidate) || chosen.problem != nil {
                    return true
                }
            }
        }
        for candidate in plan.recaps {
            if let chosen = chainRecaps[candidate.id] {
                if !chosen.representsSameChange(as: candidate) || chosen.problem != nil {
                    return true
                }
            }
        }
        return false
    }

    private func apply(_ plan: BookmarkTourChainPlan) {
        do {
            let selectedTours = plan.tours.compactMap { chainTours[$0.id] }
            let selectedRecaps = plan.recaps.compactMap { chainRecaps[$0.id] }
            chainUndo = try tours.applyRestorationChainPlan(
                plan,
                tours: selectedTours,
                recaps: selectedRecaps,
                from: recap,
                choices: chainChoices,
                player: player
            )
            let tourText = selectedTours.count == 1 ? "1 tour" : "\(selectedTours.count) tours"
            let recapText = selectedRecaps.count == 1 ? "1 session recap" : "\(selectedRecaps.count) session recaps"
            chainStatus = "Reconnected \(tourText) and \(recapText)"
            chainError = nil
            clearSelection()
            chainExpanded = false
        } catch {
            chainError = "Could not reconnect: \(error.localizedDescription)"
        }
    }
}
