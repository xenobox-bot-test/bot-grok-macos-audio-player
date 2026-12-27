import SwiftUI
import AudioPlayerCore

struct ReviewSmartCollectionsView: View {
    @ObservedObject var replay: ReviewReplayModel
    @ObservedObject var library: ReviewNotesLibraryModel

    @State private var saving = false
    @State private var managing = false
    @State private var newName = ""
    @State private var renaming: UUID?
    @State private var renamed = ""
    @State private var deleting: ReviewSmartCollection?
    @State private var showingBackup = false
    @State private var showingRepair = false

    var body: some View {
        let allSummaries = library.smartCollectionSummaries
        let summaries = library.displayedSmartCollectionSummaries
        let health = library.savedSmartCollectionsHealth
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Label("Smart Collections", systemImage: "folder")
                    .font(.subheadline.bold())
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if allSummaries.isEmpty {
                            Text("Save your search, filters, tags, and sort order to return to them here.")
                                .font(.caption2).foregroundColor(.secondary)
                        } else if summaries.isEmpty {
                            Text("No saved smart collections match that filter.")
                                .font(.caption2).foregroundColor(.secondary)
                        }
                        ForEach(summaries) { summary in
                            collectionChip(summary)
                        }
                    }
                }
                Button {
                    saving.toggle()
                    newName = ""
                } label: {
                    Label("Save Current Filters", systemImage: "plus")
                }
                .disabled(!library.canChange)
                .accessibilityIdentifier("reviewSmartCollectionSaveButton")
                Button {
                    library.resetSmartCollectionsBackup()
                    showingBackup = true
                } label: {
                    Label("Backup", systemImage: "externaldrive")
                }
                .help("Export or Import Smart Collections")
                .disabled(replay.loadFailed)
                .accessibilityIdentifier("reviewSmartCollectionBackupButton")
                if !allSummaries.isEmpty && health.affected.isEmpty {
                    Button {
                        showRepair(nil)
                    } label: {
                        Image(systemName: "checkmark.circle")
                    }
                    .help("Smart Collections Health")
                    .accessibilityLabel("Smart Collections Health")
                    .disabled(replay.loadFailed)
                    .accessibilityIdentifier("reviewSmartCollectionHealthButton")
                }
                if !allSummaries.isEmpty {
                    Button(managing ? "Done" : "Manage") {
                        managing.toggle()
                        renaming = nil
                    }
                    .accessibilityIdentifier("reviewSmartCollectionManageButton")
                }
            }
            if !health.affected.isEmpty {
                HStack(spacing: 8) {
                    Label(
                        "\(health.affected.count) smart \(health.affected.count == 1 ? "collection needs" : "collections need") repair: " + health.affected.map { $0.collection.name }.joined(separator: ", "),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.caption)
                    .foregroundColor(.orange)
                    .lineLimit(2)
                    Spacer()
                    Button("Review and Repair…") {
                        showRepair(nil)
                    }
                    .disabled(replay.loadFailed)
                    .accessibilityIdentifier("reviewSmartCollectionRepairSavedButton")
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("reviewSmartCollectionHealthWarning")
            }
            if allSummaries.count > 1 || managing {
                ReviewSmartCollectionOrganizationBar(library: library)
            }
            if saving {
                HStack {
                    TextField("Smart collection name", text: $newName)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { save() }
                        .accessibilityIdentifier("reviewSmartCollectionNameField")
                    Button("Cancel") {
                        saving = false
                        newName = ""
                    }
                    Button("Save") { save() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!library.canChange || newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("reviewSmartCollectionConfirmSaveButton")
                }
            }
            if let active = library.activeSmartCollection {
                HStack {
                    Text(active.name).font(.caption.bold())
                    if library.activeSmartCollectionHasChanges {
                        Text("Filters changed").font(.caption).foregroundColor(.secondary)
                        Button("Update Collection") {
                            _ = library.updateSmartCollection(active.id)
                        }
                        .disabled(!library.canChange)
                        .accessibilityIdentifier("reviewSmartCollectionUpdateButton")
                        Button("Revert Filters") {
                            _ = library.openSmartCollection(active.id)
                        }
                    }
                    Spacer()
                    Button {
                        _ = library.createPlaylist(fromSmartCollection: active.id, play: true)
                    } label: {
                        Label("Play Collection", systemImage: "play.fill")
                    }
                    .disabled(!canUse(active.id))
                    Button("Create Playlist") {
                        _ = library.createPlaylist(fromSmartCollection: active.id)
                    }
                    .disabled(!canUse(active.id))
                }
                ReviewSmartCollectionBaselineBar(library: library, collection: active)
            }
            if !library.query.removedTags.isEmpty {
                HStack {
                    Label(
                        "Removed tags: " + library.query.removedTags.map { "#" + $0 }.joined(separator: ", "),
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.caption).foregroundColor(.secondary)
                    Button("Remove This Restriction") {
                        library.discardRemovedTagFilters()
                    }
                    Spacer()
                }
            }
            if managing && !summaries.isEmpty {
                List {
                    ForEach(Array(summaries.enumerated()), id: \.element.id) { index, summary in
                        managementRow(summary, index: index, total: summaries.count)
                    }
                    .onMove { offsets, destination in
                        _ = library.reorderSmartCollections(from: offsets, to: destination)
                    }
                    .moveDisabled(!library.canManuallyReorderSmartCollections)
                }
                .listStyle(.plain)
                .frame(height: min(CGFloat(summaries.count) * 48 + 8, 200))
                .accessibilityIdentifier("reviewSmartCollectionManager")
            }
        }
        .controlSize(.small)
        .sheet(isPresented: $showingBackup, onDismiss: {
            library.cancelSmartCollectionsImport()
        }) {
            ReviewSmartCollectionsBackupView(replay: replay, library: library) {
                showingBackup = false
            }
        }
        .sheet(isPresented: $showingRepair, onDismiss: {
            library.closeSavedSmartCollectionsRepair()
        }) {
            ReviewSavedSmartCollectionsRepairView(replay: replay, library: library) {
                showingRepair = false
            }
        }
        .alert(
            "Delete smart collection?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { collection in
            Button("Delete", role: .destructive) {
                _ = library.deleteSmartCollection(collection.id)
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: { collection in
            Text("This deletes \"\(collection.name)\". Your clips and playlists will stay.")
        }
    }

    private func showRepair(_ id: UUID?) {
        library.closeSavedSmartCollectionsRepair()
        if library.beginSavedSmartCollectionsRepair(focusID: id) {
            showingRepair = true
        }
    }

    private func canUse(_ id: UUID) -> Bool {
        library.canChange && !library.smartCollectionEntries(id).isEmpty
    }

    private func collectionChip(_ summary: ReviewSmartCollectionSummary) -> some View {
        let collection = summary.collection
        let active = library.activeSmartCollectionID == collection.id
        let needsRepair = !replay.saved.savedSmartCollectionIssues(collection).isEmpty
        return Button {
            _ = library.openSmartCollection(collection.id)
        } label: {
            HStack(spacing: 4) {
                if collection.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.caption2)
                }
                if needsRepair {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
                }
                Text("\(collection.name) (\(summary.count))")
                    .font(.caption)
                if let diff = library.smartCollectionDiff(for: collection.id), diff.addedCount > 0 {
                    Text("+\(diff.addedCount)")
                        .font(.caption2.bold())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(active ? Color.white.opacity(0.25) : Color.accentColor.opacity(0.2)))
                }
            }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .foregroundColor(active ? .white : .primary)
                .background(Capsule().fill(active ? Color.accentColor : Color.secondary.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .help(library.smartCollectionSummary(collection))
        .accessibilityLabel("\(collection.name), \(summary.count) matching clips" + (collection.isPinned ? ", pinned" : "") + (needsRepair ? ", needs repair" : ""))
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("reviewSmartCollection-" + collection.name)
        .contextMenu {
            collectionMenu(collection)
        }
    }

    @ViewBuilder
    private func collectionMenu(_ collection: ReviewSmartCollection) -> some View {
        Button("Open") { _ = library.openSmartCollection(collection.id) }
        if !replay.saved.savedSmartCollectionIssues(collection).isEmpty {
            Button("Repair Collection…") {
                showRepair(collection.id)
            }
            .disabled(replay.loadFailed)
        }
        Button("Play Collection") {
            _ = library.createPlaylist(fromSmartCollection: collection.id, play: true)
        }
        .disabled(!canUse(collection.id))
        Button("Create Playlist") {
            _ = library.createPlaylist(fromSmartCollection: collection.id)
        }
        .disabled(!canUse(collection.id))
        Divider()
        Button(collection.isPinned ? "Unpin" : "Pin") {
            _ = library.togglePinSmartCollection(collection.id)
        }
        .disabled(!library.canChange)
        Button("Duplicate") {
            _ = library.duplicateSmartCollection(collection.id)
        }
        .disabled(!library.canChange)
        Divider()
        Button("Update with Current Filters") {
            _ = library.updateSmartCollection(collection.id)
        }
        .disabled(!library.canChange)
        Button("Rename…") {
            managing = true
            renaming = collection.id
            renamed = collection.name
        }
        .disabled(!library.canChange)
        Divider()
        Button("Move Up") { _ = library.moveSmartCollection(collection.id, by: -1) }
            .disabled(!library.canChange || library.smartCollections.first?.id == collection.id)
        Button("Move Down") { _ = library.moveSmartCollection(collection.id, by: 1) }
            .disabled(!library.canChange || library.smartCollections.last?.id == collection.id)
        Divider()
        Button("Delete…", role: .destructive) { deleting = collection }
            .disabled(!library.canChange)
    }

    private func managementRow(_ summary: ReviewSmartCollectionSummary, index: Int, total: Int) -> some View {
        let collection = summary.collection
        return HStack(spacing: 8) {
            if renaming == collection.id {
                TextField("Smart collection name", text: $renamed)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { rename(collection.id) }
                Button("Cancel") { renaming = nil }
                Button("Rename") { rename(collection.id) }
                    .disabled(!library.canChange || renamed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else {
                Button {
                    _ = library.openSmartCollection(collection.id)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            if collection.isPinned {
                                Image(systemName: "pin.fill")
                                    .font(.caption2)
                                    .foregroundColor(.accentColor)
                            }
                            Text("\(collection.name) (\(summary.count))").font(.callout.weight(.medium))
                        }
                        Text(library.smartCollectionSummary(collection))
                            .font(.caption2).foregroundColor(.secondary).lineLimit(1)
                        if let usage = library.smartCollectionUsageSummary(collection) {
                            Text(usage)
                                .font(.caption2).foregroundColor(.secondary).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button {
                    _ = library.togglePinSmartCollection(collection.id)
                } label: {
                    Image(systemName: collection.isPinned ? "pin.slash" : "pin")
                }
                .help(collection.isPinned ? "Unpin Collection" : "Pin Collection")
                .accessibilityLabel(collection.isPinned ? "Unpin \(collection.name)" : "Pin \(collection.name)")
                .disabled(!library.canChange)
                Button {
                    _ = library.createPlaylist(fromSmartCollection: collection.id, play: true)
                } label: {
                    Image(systemName: "play.fill")
                }
                .help("Play Collection")
                .accessibilityLabel("Play \(collection.name)")
                .disabled(!canUse(collection.id))
                Button {
                    _ = library.moveSmartCollection(collection.id, by: -1)
                } label: {
                    Image(systemName: "chevron.up")
                }
                .help("Move Up")
                .accessibilityLabel("Move \(collection.name) up")
                .disabled(!library.canManuallyReorderSmartCollections || index == 0)
                Button {
                    _ = library.moveSmartCollection(collection.id, by: 1)
                } label: {
                    Image(systemName: "chevron.down")
                }
                .help("Move Down")
                .accessibilityLabel("Move \(collection.name) down")
                .disabled(!library.canManuallyReorderSmartCollections || index == total - 1)
                Menu {
                    collectionMenu(collection)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel("More actions for \(collection.name)")
            }
        }
    }

    private func save() {
        if library.saveSmartCollection(name: newName) != nil {
            saving = false
            newName = ""
        }
    }

    private func rename(_ id: UUID) {
        if library.renameSmartCollection(id, to: renamed) {
            renaming = nil
        }
    }
}
