import SwiftUI
import AudioPlayerCore

struct SavedSearchesSidebarSection: View {
    @ObservedObject var model: PlayerViewModel
    @Binding var nameEditor: SavedLibrarySearchNameEditorTarget?
    @Binding var savedSearchPendingDeletion: UUID?

    var body: some View {
        Section("Saved Searches") {
            ForEach(model.savedLibrarySearches) { search in
                Label(model.savedLibrarySearchSidebarTitle(search), systemImage: "magnifyingglass")
                    .tag(LibrarySidebarSelection.savedSearch(search.id))
                    .help(search.criteria.summaryText)
                    .contextMenu {
                        Button("Show Results") { model.applySavedLibrarySearch(id: search.id) }
                        Button("Play First Match") { model.playSavedLibrarySearch(id: search.id) }
                            .disabled(model.savedLibrarySearchTrackCount(search) == 0)
                        Button("Add Matches to Queue") { model.addSavedLibrarySearchToQueue(id: search.id) }
                            .disabled(model.savedLibrarySearchTrackCount(search) == 0)
                        Divider()
                        Button("Update with Current Search") { model.updateSavedLibrarySearchWithCurrentCriteria(id: search.id) }
                            .disabled(!model.canSaveCurrentLibrarySearch)
                        Button("Rename…") { nameEditor = .rename(search.id) }
                        Button("Duplicate Saved Search") { model.duplicateSavedLibrarySearch(id: search.id) }
                        Button("Move Up") { model.moveSavedLibrarySearch(id: search.id, .up) }
                            .disabled(!model.canMoveSavedLibrarySearch(id: search.id, .up))
                        Button("Move Down") { model.moveSavedLibrarySearch(id: search.id, .down) }
                            .disabled(!model.canMoveSavedLibrarySearch(id: search.id, .down))
                        Divider()
                        Button("Delete Saved Search", role: .destructive) { savedSearchPendingDeletion = search.id }
                    }
                    .accessibilityIdentifier("savedSearchSidebarRow")
            }
            Button {
                nameEditor = .saveCurrent
            } label: {
                Label("Save Current Search…", systemImage: "plus")
            }
            .buttonStyle(.plain)
            .disabled(!model.canSaveCurrentLibrarySearch)
            .help(model.canSaveCurrentLibrarySearch ? "Saves the current search text, section and filters" : "Type a search or choose a section or filter before saving")
            .accessibilityIdentifier("saveCurrentSearchButton")
            if let status = model.savedLibrarySearchStatusText {
                savedSearchMessage(status, color: .secondary, identifier: "savedSearchSidebarStatus") {
                    model.clearSavedLibrarySearchStatus()
                }
            }
            if let error = model.savedLibrarySearchErrorText {
                savedSearchMessage(error, color: .red, identifier: "savedSearchSidebarError") {
                    model.clearSavedLibrarySearchError()
                }
            }
        }
    }

    private func savedSearchMessage(_ text: String, color: Color, identifier: String, dismiss: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text)
                .font(.caption)
                .foregroundStyle(color)
                .accessibilityIdentifier(identifier)
            Spacer()
            Button(action: dismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .help("Dismiss")
        }
    }
}

struct SavedLibrarySearchNameForm: View {
    @ObservedObject var model: PlayerViewModel
    let target: SavedLibrarySearchNameEditorTarget
    let onDismiss: () -> Void
    @State private var name = ""
    @State private var problem: String?

    private var renamingID: UUID? {
        if case .rename(let id) = target { return id }
        return nil
    }

    private var title: String {
        renamingID == nil ? "Save Current Search" : "Rename Saved Search"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            if renamingID == nil {
                Text(model.currentSavedLibrarySearchCriteria.summaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("savedSearchCriteriaSummary")
            }
            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
                .accessibilityIdentifier("savedSearchNameField")
            if let problem {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("savedSearchNameProblem")
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { onDismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("savedSearchNameSaveButton")
            }
        }
        .padding(20)
        .frame(minWidth: 360)
        .onAppear {
            if let renamingID, let search = model.savedLibrarySearch(id: renamingID) {
                name = search.name
            } else {
                name = model.suggestedSavedLibrarySearchName
            }
        }
    }

    private func save() {
        let succeeded: Bool
        if let renamingID {
            succeeded = model.renameSavedLibrarySearch(id: renamingID, to: name)
        } else {
            succeeded = model.saveCurrentLibrarySearch(named: name) != nil
        }
        if succeeded {
            onDismiss()
        } else {
            problem = model.savedLibrarySearchNameProblem(name: name, renaming: renamingID) ?? model.savedLibrarySearchErrorText
        }
    }
}

struct SavedLibrarySearchActionBar: View {
    @ObservedObject var model: PlayerViewModel
    let search: SavedLibrarySearch
    @Binding var nameEditor: SavedLibrarySearchNameEditorTarget?
    @Binding var savedSearchPendingDeletion: UUID?

    var body: some View {
        HStack {
            Text(model.savedLibrarySearchActionBarText ?? search.criteria.summaryText)
                .font(.caption)
                .foregroundStyle(model.isSelectedSavedLibrarySearchModified ? Color.orange : Color.secondary)
                .lineLimit(2)
                .accessibilityIdentifier("savedSearchSummaryText")
            Spacer()
            Button("Play First Match") { model.playSavedLibrarySearch(id: search.id) }
                .disabled(model.savedLibrarySearchTrackCount(search) == 0)
                .accessibilityIdentifier("playSavedSearchButton")
            Button("Add Matches to Queue") { model.addSavedLibrarySearchToQueue(id: search.id) }
                .disabled(model.savedLibrarySearchTrackCount(search) == 0)
                .accessibilityIdentifier("addSavedSearchToQueueButton")
            if model.isSelectedSavedLibrarySearchModified {
                Button("Show Saved Search") { model.applySavedLibrarySearch(id: search.id) }
                    .accessibilityIdentifier("reapplySavedSearchButton")
                Button("Update with Current Search") { model.updateSavedLibrarySearchWithCurrentCriteria(id: search.id) }
                    .disabled(!model.canSaveCurrentLibrarySearch)
                    .accessibilityIdentifier("updateSavedSearchButton")
            }
            Button("Rename…") { nameEditor = .rename(search.id) }
                .accessibilityIdentifier("renameSavedSearchButton")
            Button("Delete", role: .destructive) { savedSearchPendingDeletion = search.id }
                .accessibilityIdentifier("deleteSavedSearchButton")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }
}
