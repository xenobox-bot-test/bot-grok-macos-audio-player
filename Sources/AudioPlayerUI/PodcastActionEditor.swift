import SwiftUI
import AudioPlayerCore

struct PodcastActionCard: View {
    @ObservedObject var actions: PodcastActionModel
    let item: PodcastActionItem
    @State private var confirmsDelete = false

    private var priorityColor: Color {
        switch item.priority {
        case .urgent: return .red
        case .high: return .orange
        case .normal: return .secondary
        case .low: return .secondary
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Toggle(isOn: Binding<Bool>(
                    get: { actions.selection.contains(item.id) },
                    set: { selected in
                        if selected { actions.selection.insert(item.id) }
                        else { actions.selection.remove(item.id) }
                    }
                )) {
                    Text("Select \(item.title)")
                }
                .toggleStyle(.checkbox)
                .labelsHidden()
                .help("Select this action")

                Button {
                    _ = actions.toggleCompletion(item.id)
                } label: {
                    Image(systemName: item.status == .completed ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundColor(item.status == .completed ? .green : .accentColor)
                }
                .buttonStyle(.plain)
                .disabled(!actions.canEdit)
                .accessibilityLabel(item.status == .completed ? "Reopen \(item.title)" : "Complete \(item.title)")

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(.headline)
                        .strikethrough(item.status == .completed)
                    HStack(spacing: 10) {
                        Text(item.priority.rawValue).foregroundColor(priorityColor)
                        Text(item.status.rawValue).foregroundColor(.secondary)
                        if let due = item.due {
                            Text(item.isOverdue(today: actions.today) ? "Overdue: \(due.text)" : "Due: \(due.text)")
                                .foregroundColor(item.isOverdue(today: actions.today) ? .red : .secondary)
                        }
                        if item.repeats != .never {
                            Label(item.repeats.rawValue, systemImage: "repeat").foregroundColor(.secondary)
                        }
                    }
                    .font(.caption)
                }
                Spacer()
            }

            if !item.notes.isEmpty {
                Text(item.notes).textSelection(.enabled)
            }
            if !item.quote.isEmpty {
                Text(item.quote).italic().foregroundColor(.secondary).textSelection(.enabled)
            }
            if !item.tags.isEmpty {
                Text("Tags: " + item.tags.joined(separator: ", "))
                    .font(.caption).foregroundColor(.secondary)
            }
            if !item.steps.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(item.completedSteps) of \(item.steps.count) steps completed")
                        .font(.caption).foregroundColor(.secondary)
                    ProgressView(value: Double(item.completedSteps), total: Double(item.steps.count))
                    ForEach(item.steps) { step in
                        Toggle(isOn: Binding<Bool>(
                            get: { step.done },
                            set: { _ in _ = actions.toggleStep(step.id, in: item.id) }
                        )) {
                            Text(step.title).strikethrough(step.done)
                        }
                        .toggleStyle(.checkbox)
                        .disabled(!actions.canEdit || !item.status.isOpen)
                    }
                }
            }
            if !item.completionNote.isEmpty {
                Text("Completion note: " + item.completionNote)
                    .font(.callout).foregroundColor(.secondary)
            }
            Divider()
            HStack {
                Button {
                    _ = actions.play(item.id)
                } label: {
                    Label("\(item.source.episodeTitle) at \(PodcastGlossaryText.timestamp(item.source.timestamp))", systemImage: "play.circle")
                }
                .buttonStyle(.link)
                .disabled(!actions.isAvailable(item.source))
                if !actions.isAvailable(item.source) {
                    Text("Episode moment unavailable").font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Button("Edit") { _ = actions.edit(item.id) }
                    .disabled(!actions.canEdit)
                Menu("More") {
                    Menu("Status") {
                        ForEach(PodcastActionStatus.allCases) { status in
                            Button(status.rawValue) { _ = actions.setStatus(status, for: [item.id]) }
                        }
                    }
                    Menu("Priority") {
                        ForEach(PodcastActionPriority.allCases) { priority in
                            Button(priority.rawValue) { _ = actions.setPriority(priority, for: [item.id]) }
                        }
                    }
                    if item.status.isOpen {
                        Button("Postpone by 1 Day") { _ = actions.postpone([item.id], days: 1) }
                        Button("Postpone by 7 Days") { _ = actions.postpone([item.id], days: 7) }
                    }
                    Divider()
                    Button("Delete Action", role: .destructive) { confirmsDelete = true }
                }
                .fixedSize()
                .disabled(!actions.canEdit)
            }
        }
        .padding(12)
        .background(Color.secondary.opacity(0.07))
        .cornerRadius(8)
        .confirmationDialog("Delete this action?", isPresented: $confirmsDelete) {
            Button("Delete Action", role: .destructive) { _ = actions.delete([item.id]) }
        }
    }
}

struct PodcastActionEditor: View {
    @ObservedObject var actions: PodcastActionModel

    private func field<Value>(
        _ keyPath: WritableKeyPath<PodcastActionDraft, Value>,
        fallback: Value
    ) -> Binding<Value> {
        Binding<Value>(
            get: { actions.draft?[keyPath: keyPath] ?? fallback },
            set: { value in
                guard var draft = actions.draft else { return }
                draft[keyPath: keyPath] = value
                actions.draft = draft
            }
        )
    }

    var body: some View {
        if let draft = actions.draft {
            VStack(alignment: .leading, spacing: 14) {
                Text(actions.saved.items.contains(where: { $0.id == draft.id }) ? "Edit Action" : "New Action")
                    .font(.title3.bold())
                TextField("Action title", text: field(\.item.title, fallback: ""))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("podcastActionTitle")
                sourceFields(draft)
                scheduleFields(draft)
                TextField("Tags separated by commas", text: field(\.tagsText, fallback: ""))
                    .textFieldStyle(.roundedBorder)
                textEditor("Notes", binding: field(\.item.notes, fallback: ""))
                textEditor("Quote from the episode", binding: field(\.item.quote, fallback: ""))
                stepsFields(draft)
                if draft.status == .completed || !draft.item.completionNote.isEmpty {
                    textEditor("Completion note", binding: field(\.item.completionNote, fallback: ""))
                }
                HStack {
                    Spacer()
                    Button("Cancel") { actions.cancelDraft() }
                        .keyboardShortcut(.cancelAction)
                    Button("Save Action") { _ = actions.saveDraft() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(PodcastGlossaryText.clean(draft.item.title).isEmpty)
                        .accessibilityIdentifier("podcastActionSave")
                }
            }
        }
    }

    private func sourceFields(_ draft: PodcastActionDraft) -> some View {
        HStack {
            Picker("Episode", selection: Binding<UUID>(
                get: { actions.draft?.item.source.trackID ?? draft.item.source.trackID },
                set: { _ = actions.changeDraftEpisode($0) }
            )) {
                if !actions.tracks.contains(where: { $0.id == draft.item.source.trackID }) {
                    Text(draft.item.source.episodeTitle + " (unavailable)").tag(draft.item.source.trackID)
                }
                ForEach(actions.tracks) { track in
                    Text(track.title).tag(track.id)
                }
            }
            TextField("Timestamp", text: field(\.timeText, fallback: ""))
                .textFieldStyle(.roundedBorder)
                .frame(width: 120)
                .help("Enter a time such as 90, 1:30 or 1:02:03")
        }
    }

    private func scheduleFields(_ draft: PodcastActionDraft) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("Priority", selection: field(\.item.priority, fallback: PodcastActionPriority.normal)) {
                    ForEach(PodcastActionPriority.allCases) { value in
                        Text(value.rawValue).tag(value)
                    }
                }
                Picker("Status", selection: field(\.status, fallback: PodcastActionStatus.todo)) {
                    ForEach(PodcastActionStatus.allCases) { value in
                        Text(value.rawValue).tag(value)
                    }
                }
            }
            HStack {
                Toggle("Due date", isOn: Binding<Bool>(
                    get: { actions.draft?.item.due != nil },
                    set: { enabled in
                        guard var value = actions.draft else { return }
                        if enabled {
                            if value.item.due == nil { value.item.due = actions.today }
                        } else {
                            value.item.due = nil
                            value.item.repeats = .never
                        }
                        actions.draft = value
                    }
                ))
                if draft.item.due != nil {
                    DatePicker(
                        "Due date",
                        selection: Binding<Date>(
                            get: { (actions.draft?.item.due ?? actions.today).date() },
                            set: { date in actions.draft?.item.due = PodcastActionDay(date) }
                        ),
                        displayedComponents: .date
                    )
                    .labelsHidden()
                    .environment(\.calendar, PodcastActionDay.gregorian())
                }
                Button("Today") { actions.draft?.item.due = actions.today }
                Button("Tomorrow") { actions.draft?.item.due = actions.today.adding(days: 1) }
                Button("Next Week") { actions.draft?.item.due = actions.today.adding(days: 7) }
            }
            Picker("Repeat", selection: field(\.item.repeats, fallback: PodcastActionRepeat.never)) {
                ForEach(PodcastActionRepeat.allCases) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            .disabled(draft.item.due == nil)
            if draft.item.repeats != .never {
                Text("Completing this action creates the next occurrence with its steps reset.")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }

    private func textEditor(_ title: String, binding: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.bold())
            TextEditor(text: binding)
                .frame(minHeight: 65, maxHeight: 110)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
                .accessibilityLabel(title)
        }
    }

    private func stepsFields(_ draft: PodcastActionDraft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Steps").font(.subheadline.bold())
            ForEach(draft.item.steps) { step in
                HStack {
                    TextField("Step", text: Binding<String>(
                        get: {
                            actions.draft?.item.steps.first(where: { $0.id == step.id })?.title ?? ""
                        },
                        set: { text in
                            guard var value = actions.draft,
                                  let index = value.item.steps.firstIndex(where: { $0.id == step.id }) else { return }
                            value.item.steps[index].title = text
                            actions.draft = value
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    Button {
                        actions.draft?.item.steps.removeAll { $0.id == step.id }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove step")
                }
            }
            Button("Add Step") {
                actions.draft?.item.steps.append(PodcastActionStep())
            }
            .disabled(draft.item.steps.count >= 50)
        }
    }
}
