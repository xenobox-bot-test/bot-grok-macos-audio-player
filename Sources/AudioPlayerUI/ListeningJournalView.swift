import SwiftUI
import AudioPlayerCore

struct ListeningJournalEditorTarget: Identifiable, Equatable {
    case create(trackID: UUID?)
    case edit(entryID: UUID)

    var id: String {
        switch self {
        case .create(let trackID): return "create-\(trackID?.uuidString ?? "none")"
        case .edit(let entryID): return "edit-\(entryID.uuidString)"
        }
    }
}

struct ListeningJournalView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void
    @State private var editorTarget: ListeningJournalEditorTarget?
    @State private var entryPendingDeletion: UUID?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Listening Journal")
                    .font(.title2)
                Spacer()
                Text(model.listeningJournalSummaryText)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("listeningJournalSummary")
                Button("Done", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
            HStack {
                TextField("Search journal", text: $model.listeningJournalSearchText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("listeningJournalSearchField")
                Toggle("Today Only", isOn: $model.listeningJournalShowsTodayOnly)
                    .toggleStyle(.checkbox)
                Button("New Entry") { editorTarget = .create(trackID: nil) }
                Button("New Entry for Current Track") { editorTarget = .create(trackID: model.currentTrack?.id) }
                    .disabled(model.currentTrack == nil)
                Button("Copy Journal") { model.copyListeningJournal() }
                    .disabled(model.visibleListeningJournalEntries.isEmpty)
            }
            .padding(.horizontal)
            if let error = model.listeningJournalErrorText {
                Text(error)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 6)
                    .accessibilityIdentifier("listeningJournalErrorText")
            } else if let status = model.listeningJournalStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 6)
                    .accessibilityIdentifier("listeningJournalStatusText")
            }
            List {
                if model.visibleListeningJournalEntries.isEmpty {
                    Text(model.listeningJournalEmptyText)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.visibleListeningJournalEntries) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(model.listeningJournalDayText(entry))
                                    .font(.headline)
                                if let trackText = model.listeningJournalTrackText(entry) {
                                    Text(trackText)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if entry.trackID != nil {
                                    Button("Play Track") { model.playListeningJournalTrack(id: entry.id) }
                                    Button("Unlink Track") { model.unlinkListeningJournalTrack(id: entry.id) }
                                }
                                Button("Edit") { editorTarget = .edit(entryID: entry.id) }
                                Button("Delete", role: .destructive) { entryPendingDeletion = entry.id }
                            }
                            Text(entry.text)
                                .textSelection(.enabled)
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
        }
        .frame(minWidth: 640, minHeight: 460)
        .sheet(item: $editorTarget) { target in
            ListeningJournalEditorView(model: model, target: target) { editorTarget = nil }
        }
        .confirmationDialog("Delete this journal entry?", isPresented: Binding(
            get: { entryPendingDeletion != nil },
            set: { if !$0 { entryPendingDeletion = nil } }
        )) {
            Button("Delete", role: .destructive) {
                if let id = entryPendingDeletion {
                    model.deleteListeningJournalEntry(id: id)
                }
                entryPendingDeletion = nil
            }
            Button("Cancel", role: .cancel) { entryPendingDeletion = nil }
        }
    }
}

struct ListeningJournalEditorView: View {
    @ObservedObject var model: PlayerViewModel
    let target: ListeningJournalEditorTarget
    let onClose: () -> Void
    @State private var text = ""
    @State private var day = Date()
    @State private var didLoad = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isEditing ? "Edit Journal Entry" : "New Journal Entry")
                .font(.title3)
            DatePicker("Day", selection: $day, displayedComponents: .date)
            TextEditor(text: $text)
                .font(.body)
                .frame(minHeight: 160)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
                .accessibilityIdentifier("listeningJournalTextEditor")
            Text("\(text.trimmingCharacters(in: .whitespacesAndNewlines).count) of \(ListeningJournalLog.maximumTextLength) characters")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let trackTitle = linkedTrackTitle {
                Text("About \(trackTitle)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let error = model.listeningJournalErrorText {
                Text(error)
                    .foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", action: onClose)
                    .keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(minWidth: 460)
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            switch target {
            case .create:
                day = model.currentDate()
                text = ""
            case .edit(let entryID):
                if let entry = model.listeningJournalEntry(id: entryID) {
                    day = model.journalDate(for: entry)
                    text = entry.text
                }
            }
        }
    }

    private var isEditing: Bool {
        if case .edit = target { return true }
        return false
    }

    private var linkedTrackTitle: String? {
        switch target {
        case .create(let trackID):
            guard let trackID else { return nil }
            return model.journalTrackTitle(trackID)
        case .edit(let entryID):
            guard let entry = model.listeningJournalEntry(id: entryID) else { return nil }
            return model.listeningJournalTrackText(entry)
        }
    }

    private func save() {
        switch target {
        case .create(let trackID):
            if model.addListeningJournalEntry(text: text, day: day, trackID: trackID) != nil {
                onClose()
            }
        case .edit(let entryID):
            if model.updateListeningJournalEntry(id: entryID, text: text, day: day) {
                onClose()
            }
        }
    }
}
