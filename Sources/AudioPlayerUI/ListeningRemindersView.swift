import SwiftUI
import AudioPlayerCore

public enum ListeningReminderEditorTarget: Identifiable, Equatable {
    case create(trackID: UUID)
    case edit(reminderID: UUID)

    public var id: String {
        switch self {
        case .create(let trackID): return "create-\(trackID.uuidString)"
        case .edit(let reminderID): return "edit-\(reminderID.uuidString)"
        }
    }
}

struct ListeningRemindersSidebarSection: View {
    @ObservedObject var model: PlayerViewModel

    var body: some View {
        Section("Reminders") {
            Label(model.listeningRemindersSidebarTitle, systemImage: "bell")
                .tag(LibrarySidebarSelection.listeningReminders)
                .help("Tracks you asked to be reminded about")
                .contextMenu {
                    Button("Play First Due Reminder") { model.playFirstDueReminder() }
                        .disabled(model.dueListeningReminderCount == 0)
                    Button("Clear Done Reminders") { model.clearCompletedListeningReminders() }
                        .disabled(model.completedListeningReminderCount == 0)
                }
                .accessibilityIdentifier("listeningRemindersSidebarRow")
        }
    }
}

struct ListeningReminderMenuButtons: View {
    @ObservedObject var model: PlayerViewModel
    let trackID: UUID
    @Binding var editorTarget: ListeningReminderEditorTarget?

    var body: some View {
        Menu(model.reminderMenuTitle(for: trackID)) {
            ForEach(ListeningReminderPreset.allCases) { preset in
                Button(preset.title) { model.setListeningReminder(for: trackID, preset: preset) }
            }
            Divider()
            Button("Choose Date and Note…") {
                if let reminder = model.openListeningReminder(for: trackID) {
                    editorTarget = .edit(reminderID: reminder.id)
                } else {
                    editorTarget = .create(trackID: trackID)
                }
            }
        }
        .accessibilityIdentifier("remindMeMenu")
        if model.openListeningReminder(for: trackID) != nil {
            Button("Remove Reminder") { model.deleteListeningReminder(for: trackID) }
        }
    }
}

struct ListeningReminderEditorView: View {
    @ObservedObject var model: PlayerViewModel
    let target: ListeningReminderEditorTarget
    let onDismiss: () -> Void
    @State private var date = Date()
    @State private var note = ""
    @State private var problem: String?

    private var editedReminder: ListeningReminder? {
        if case .edit(let id) = target { return model.listeningReminder(id: id) }
        return nil
    }

    private var trackID: UUID? {
        switch target {
        case .create(let trackID): return trackID
        case .edit: return editedReminder?.trackID
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(editedReminder == nil ? "Remind Me" : "Edit Reminder")
                .font(.headline)
            if let trackID, let title = model.displayTitle(forTrackID: trackID) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                ForEach(ListeningReminderPreset.allCases) { preset in
                    Button(preset.title) {
                        date = model.reminderPresetDate(preset)
                        problem = nil
                    }
                }
            }
            DatePicker("Remind at", selection: $date)
                .accessibilityIdentifier("listeningReminderDatePicker")
            Text("Note")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextEditor(text: $note)
                .font(.body)
                .frame(minHeight: 60)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
                .accessibilityIdentifier("listeningReminderNoteEditor")
            if let message = problem ?? liveProblem {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("listeningReminderEditorProblem")
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { onDismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(liveProblem != nil)
                    .accessibilityIdentifier("listeningReminderEditorSaveButton")
            }
        }
        .padding(20)
        .frame(minWidth: 440)
        .onAppear(perform: loadDraft)
    }

    private var liveProblem: String? {
        if ListeningReminderLog.cleanedNote(note).count > ListeningReminderLog.maximumNoteLength {
            return ListeningReminderError.noteTooLong.message
        }
        return nil
    }

    private func loadDraft() {
        if let reminder = editedReminder {
            date = reminder.remindAt > model.currentDate() ? reminder.remindAt : model.reminderPresetDate(.inOneHour)
            note = reminder.note
        } else {
            date = model.reminderPresetDate(.tomorrowMorning)
            note = ""
        }
    }

    private func save() {
        switch target {
        case .create(let trackID):
            if model.setListeningReminder(for: trackID, at: date, note: note) != nil {
                onDismiss()
            } else {
                problem = model.listeningReminderErrorText
            }
        case .edit(let reminderID):
            if model.updateListeningReminder(id: reminderID, at: date, note: note) {
                onDismiss()
            } else {
                problem = model.listeningReminderErrorText
            }
        }
    }
}

struct ListeningRemindersView: View {
    @ObservedObject var model: PlayerViewModel
    @Binding var editorTarget: ListeningReminderEditorTarget?
    @State private var reminderPendingDeletion: UUID?

    var body: some View {
        List {
            ForEach(model.visibleListeningReminders) { reminder in
                reminderRow(reminder)
            }
        }
        .searchable(text: $model.listeningReminderSearchText, prompt: "Search reminders")
        .overlay {
            if model.visibleListeningReminders.isEmpty {
                Text(model.listeningRemindersEmptyText)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("listeningRemindersEmptyText")
            }
        }
        .safeAreaInset(edge: .top) {
            HStack {
                Picker("Reminder Filter", selection: $model.listeningReminderFilter) {
                    ForEach(ListeningReminderFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("listeningReminderFilterPicker")
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.bar)
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Text(model.listeningRemindersSummaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("listeningRemindersSummaryText")
                Spacer()
                if let error = model.listeningReminderErrorText {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("listeningReminderErrorText")
                } else if let status = model.listeningReminderStatusText {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("listeningReminderStatusText")
                }
                if model.listeningReminderErrorText != nil || model.listeningReminderStatusText != nil {
                    Button {
                        model.clearListeningReminderStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.plain)
                    .help("Dismiss")
                }
                Button("Play First Due") { model.playFirstDueReminder() }
                    .disabled(model.dueListeningReminderCount == 0)
                    .accessibilityIdentifier("playFirstDueReminderButton")
                Button("Clear Done") { model.clearCompletedListeningReminders() }
                    .disabled(model.completedListeningReminderCount == 0)
                    .accessibilityIdentifier("clearDoneRemindersButton")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.bar)
        }
        .navigationTitle("Reminders")
        .confirmationDialog(
            "Delete this reminder?",
            isPresented: Binding(
                get: { reminderPendingDeletion != nil },
                set: { if !$0 { reminderPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Reminder", role: .destructive) {
                if let reminderPendingDeletion {
                    model.deleteListeningReminder(id: reminderPendingDeletion)
                }
                reminderPendingDeletion = nil
            }
            Button("Cancel", role: .cancel) { reminderPendingDeletion = nil }
        }
    }

    private func reminderRow(_ reminder: ListeningReminder) -> some View {
        HStack(spacing: 8) {
            Image(systemName: reminder.isCompleted ? "checkmark.circle" : (reminder.isDue(at: model.currentDate()) ? "bell.badge" : "bell"))
                .foregroundStyle(reminder.isDue(at: model.currentDate()) ? Color.orange : Color.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.reminderTrackTitle(reminder))
                    .lineLimit(1)
                Text(model.reminderTimingText(reminder))
                    .font(.caption)
                    .foregroundStyle(reminder.isDue(at: model.currentDate()) ? Color.orange : Color.secondary)
                if !reminder.note.isEmpty {
                    Text(reminder.note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer()
            if !reminder.isCompleted {
                Button("Play") { model.playReminderTrack(id: reminder.id) }
                    .accessibilityIdentifier("playReminderTrackButton")
                Button("Done") { model.completeListeningReminder(id: reminder.id) }
            } else {
                Button("Reopen") { model.reopenListeningReminder(id: reminder.id) }
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            model.playReminderTrack(id: reminder.id)
        }
        .contextMenu {
            Button("Play") { model.playReminderTrack(id: reminder.id) }
            if !reminder.isCompleted {
                Button("Edit Reminder…") { editorTarget = .edit(reminderID: reminder.id) }
                Menu("Snooze") {
                    ForEach(ListeningReminderSnooze.allCases) { snooze in
                        Button(snooze.title) { model.snoozeListeningReminder(id: reminder.id, snooze) }
                    }
                }
                Button("Mark Done") { model.completeListeningReminder(id: reminder.id) }
            } else {
                Button("Reopen") { model.reopenListeningReminder(id: reminder.id) }
            }
            Divider()
            Button("Delete Reminder", role: .destructive) { reminderPendingDeletion = reminder.id }
        }
        .accessibilityIdentifier("listeningReminderRow")
    }
}
