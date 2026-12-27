import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

public struct PodcastRecommendationsView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var recommendations: PodcastRecommendationsModel
    private let onClose: () -> Void
    @State private var confirmsDeleteContact = false
    @State private var confirmsRecovery = false
    @State private var pendingRestore: URL?
    @State private var confirmsRestore = false

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.recommendations = model.podcastRecommendations
        self.onClose = onClose
    }

    private var editing: Bool {
        recommendations.draft != nil || recommendations.contactDraft != nil
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading) {
                    Text("Podcast Recommendations").font(.title2.bold())
                    Text("\(recommendations.dueCount) follow-ups due").font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Button("Undo") { _ = recommendations.undo() }
                    .disabled(recommendations.undoStack.isEmpty || recommendations.loadFailed)
                Button("Add Person") { recommendations.beginContact() }
                    .disabled(editing || recommendations.loadFailed)
                Button("New Recommendation") { _ = recommendations.beginRecommendation() }
                    .disabled(editing || recommendations.loadFailed || recommendations.saved.contacts.isEmpty)
                Button("Done", action: onClose)
                    .keyboardShortcut(.cancelAction)
                    .disabled(editing)
            }
            if let error = recommendations.errorText {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                    Spacer()
                    if recommendations.loadFailed {
                        Button("Retry") { recommendations.reload() }
                        Button("Recover") { confirmsRecovery = true }
                    } else {
                        Button("Dismiss") { recommendations.dismissError() }
                    }
                }
            }
            filters
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if recommendations.contactDraft != nil {
                        contactEditor
                    } else if recommendations.draft != nil {
                        recommendationEditor
                    } else {
                        personSummary
                        if recommendations.visible.isEmpty {
                            Text(recommendations.saved.contacts.isEmpty
                                 ? "Add people you exchange podcasts with to track recommendations and their feedback"
                                 : "No recommendations match these filters")
                                .foregroundColor(.secondary)
                                .padding(.vertical, 20)
                        }
                        ForEach(recommendations.visible) { item in
                            PodcastRecommendationRow(recommendations: recommendations, item: item)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                if let status = recommendations.statusText {
                    Text(status).foregroundColor(.secondary)
                }
                Spacer()
                Button("Restore Backup…") { chooseRestore() }
                    .disabled(editing || recommendations.loadFailed)
                Button("Save Backup…") { export(backup: true) }
                    .disabled(recommendations.loadFailed)
                Button("Export Report…") { export(backup: false) }
                    .disabled(recommendations.loadFailed)
            }
        }
        .padding(16)
        .frame(minWidth: 720, idealWidth: 850, minHeight: 520, idealHeight: 650)
        .onAppear { recommendations.open(player: model) }
        .interactiveDismissDisabled(editing)
        .confirmationDialog("Delete this person and all of their recommendations?", isPresented: $confirmsDeleteContact) {
            Button("Delete Person", role: .destructive) {
                if let id = recommendations.contactFilter { _ = recommendations.deleteContact(id) }
            }
        }
        .confirmationDialog("Replace recommendations with this backup?", isPresented: $confirmsRestore) {
            Button("Replace Recommendations", role: .destructive) {
                if let url = pendingRestore { _ = recommendations.restoreBackup(from: url) }
                pendingRestore = nil
            }
            Button("Cancel", role: .cancel) { pendingRestore = nil }
        }
        .confirmationDialog("Recover saved recommendations?", isPresented: $confirmsRecovery) {
            Button("Preserve Unreadable Data and Recover", role: .destructive) { _ = recommendations.recover() }
        } message: {
            Text("Unreadable data will be copied to a backup before starting an empty recommendations list")
        }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Search people, episodes or feedback", text: $recommendations.query)
                .textFieldStyle(.roundedBorder)
            HStack {
                Picker("Person", selection: $recommendations.contactFilter) {
                    Text("Everyone").tag(UUID?.none)
                    ForEach(recommendations.saved.contacts) { contact in
                        Text(contact.name).tag(Optional(contact.id))
                    }
                }
                Picker("Direction", selection: $recommendations.directionFilter) {
                    Text("Both Directions").tag(PodcastRecommendationDirection?.none)
                    ForEach(PodcastRecommendationDirection.allCases) { direction in
                        Text(direction.title).tag(Optional(direction))
                    }
                }
                Picker("Status", selection: $recommendations.filter) {
                    ForEach(PodcastRecommendationFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
            }
        }
        .disabled(editing)
    }

    @ViewBuilder
    private var personSummary: some View {
        if let id = recommendations.contactFilter, let contact = recommendations.saved.contact(id) {
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(contact.name).font(.headline)
                        Spacer()
                        Button("Edit Person") { recommendations.beginContact(id) }
                        Button("Delete Person", role: .destructive) { confirmsDeleteContact = true }
                    }
                    if !contact.interests.isEmpty {
                        Text("Interests: " + contact.interests.joined(separator: ", "))
                    }
                    if !contact.notes.isEmpty {
                        Text(contact.notes).foregroundColor(.secondary)
                    }
                    if !recommendations.suggestions.isEmpty {
                        Divider()
                        Text("Episodes matching their interests").font(.subheadline.bold())
                        ForEach(recommendations.suggestions) { suggestion in
                            HStack {
                                Text(suggestion.title)
                                Text(suggestion.matchedInterests.joined(separator: ", "))
                                    .font(.caption).foregroundColor(.secondary)
                                Spacer()
                                Button("Recommend") {
                                    _ = recommendations.beginRecommendation(trackID: suggestion.id, contactID: id)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func contactField(_ path: WritableKeyPath<PodcastRecommendationContact, String>) -> Binding<String> {
        Binding(
            get: { recommendations.contactDraft?[keyPath: path] ?? "" },
            set: { recommendations.contactDraft?[keyPath: path] = $0 }
        )
    }

    private var contactEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Person").font(.headline)
            TextField("Name", text: contactField(\.name))
            TextField("Interests, separated by commas", text: $recommendations.interestText)
            Text("Notes").font(.subheadline)
            TextEditor(text: contactField(\.notes))
                .frame(minHeight: 100)
                .border(Color.secondary.opacity(0.3))
            HStack {
                Spacer()
                Button("Cancel") { recommendations.contactDraft = nil }
                Button("Save Person") { _ = recommendations.saveContact() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
    }

    private var recommendationEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recommendation").font(.headline)
            Picker("Person", selection: Binding(
                get: { recommendations.draft?.contactID ?? UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)) },
                set: { recommendations.draft?.contactID = $0 }
            )) {
                ForEach(recommendations.saved.contacts) { contact in
                    Text(contact.name).tag(contact.id)
                }
            }
            Picker("Episode", selection: Binding(
                get: { recommendations.draft?.source.trackID },
                set: { if let id = $0 { recommendations.chooseTrack(id) } }
            )) {
                if let draft = recommendations.draft, !recommendations.isAvailable(draft) {
                    Text(draft.source.episodeTitle + " (unavailable)").tag(Optional(draft.source.trackID))
                }
                ForEach(recommendations.tracks) { track in
                    Text(track.title).tag(Optional(track.id))
                }
            }
            Picker("Direction", selection: Binding(
                get: { recommendations.draft?.direction ?? .outgoing },
                set: { recommendations.draft?.direction = $0 }
            )) {
                ForEach(PodcastRecommendationDirection.allCases) { direction in
                    Text(direction.title).tag(direction)
                }
            }
            HStack {
                TextField("Start time", text: $recommendations.draftTime)
                    .frame(width: 120)
                Button("Use Current Moment") { recommendations.useCurrentMoment() }
                    .disabled(model.currentTrack?.id != recommendations.draft?.source.trackID)
            }
            Text("Why listen?").font(.subheadline)
            TextEditor(text: Binding(
                get: { recommendations.draft?.message ?? "" },
                set: { recommendations.draft?.message = $0 }
            ))
            .frame(minHeight: 100)
            .border(Color.secondary.opacity(0.3))
            if let status = recommendations.draft?.status, status == .planned || status == .exchanged {
                Toggle("Set a follow-up date", isOn: Binding(
                    get: { recommendations.draft?.followUp != nil },
                    set: { recommendations.draft?.followUp = $0 ? recommendations.now.addingTimeInterval(3 * 86_400) : nil }
                ))
                if recommendations.draft?.followUp != nil {
                    DatePicker("Follow-up", selection: Binding(
                        get: { recommendations.draft?.followUp ?? recommendations.now },
                        set: { recommendations.draft?.followUp = $0 }
                    ))
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { recommendations.draft = nil }
                Button("Save Recommendation") { _ = recommendations.saveDraft() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
    }

    private func export(backup: Bool) {
        let panel = NSSavePanel()
        let ext = backup ? "json" : "md"
        panel.nameFieldStringValue = "Podcast Recommendations." + ext
        if let type = UTType(filenameExtension: ext) {
            panel.allowedContentTypes = [type]
        }
        if panel.runModal() == .OK, let url = panel.url {
            _ = recommendations.export(to: url, backup: backup)
        }
    }

    private func chooseRestore() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            pendingRestore = url
            confirmsRestore = true
        }
    }
}

private struct PodcastRecommendationRow: View {
    @ObservedObject var recommendations: PodcastRecommendationsModel
    let item: PodcastRecommendation
    @State private var showsFeedback = false
    @State private var rating = 5
    @State private var feedback = ""
    @State private var followUpDays = 3
    @State private var confirmsDelete = false
    @State private var confirmsReopen = false

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.source.episodeTitle).font(.headline)
                        Text("\(recommendations.saved.contact(item.contactID)?.name ?? "Unknown"), \(item.direction.title)")
                            .font(.subheadline).foregroundColor(.secondary)
                    }
                    Spacer()
                    Text(item.status.title)
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.secondary.opacity(0.12))
                        .cornerRadius(5)
                }
                Text(item.message).textSelection(.enabled)
                if let followUp = item.followUp {
                    HStack {
                        Text(item.isDue(at: recommendations.now) ? "Follow-up due:" : "Follow-up:")
                        Text(followUp, style: .date)
                        Text(followUp, style: .time)
                    }
                    .font(.caption)
                    .foregroundColor(item.isDue(at: recommendations.now) ? .orange : .secondary)
                }
                if let savedRating = item.rating {
                    Text("Rating: \(savedRating)/5").font(.subheadline)
                }
                if !item.feedback.isEmpty {
                    Text("Feedback: " + item.feedback).textSelection(.enabled)
                }
                HStack {
                    Button("Play from \(PodcastGlossaryText.timestamp(item.source.timestamp))") {
                        _ = recommendations.play(item)
                    }
                    .disabled(!recommendations.isAvailable(item))
                    Button("Copy Message") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(recommendations.saved.message(for: item), forType: .string)
                    }
                    Button("Edit") { recommendations.beginEditing(item.id) }
                    Spacer()
                    Button("Delete", role: .destructive) { confirmsDelete = true }
                }
                HStack {
                    if item.status == .planned {
                        if item.followUp == nil {
                            Stepper(followUpDays == 0 ? "No follow-up" : "Follow up in \(followUpDays) days", value: $followUpDays, in: 0...365)
                                .frame(maxWidth: 260)
                        }
                        Button(item.direction == .outgoing ? "Mark as Shared" : "Mark as Received") {
                            _ = recommendations.markExchanged(item.id, followUpDays: followUpDays)
                        }
                    }
                    if item.status == .exchanged || item.status == .discussed {
                        Button(item.status == .discussed ? "Edit Feedback" : "Record Feedback") {
                            rating = item.rating ?? 5
                            feedback = item.feedback
                            showsFeedback.toggle()
                        }
                    }
                    if item.status == .planned || item.status == .exchanged {
                        Button("Snooze 1 Day") { _ = recommendations.snooze(item.id) }
                        Button("Decline") { _ = recommendations.decline(item.id) }
                    } else {
                        Button("Reopen") { confirmsReopen = true }
                    }
                }
                if showsFeedback {
                    Divider()
                    Picker("Rating", selection: $rating) {
                        ForEach(1...5, id: \.self) { value in
                            Text("\(value)").tag(value)
                        }
                    }
                    .pickerStyle(.segmented)
                    TextField("What did you think of this episode?", text: $feedback, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(2...5)
                    HStack {
                        Spacer()
                        Button("Cancel") { showsFeedback = false }
                        Button("Save Feedback") {
                            if recommendations.recordFeedback(item.id, rating: rating, feedback: feedback) {
                                showsFeedback = false
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        }
        .confirmationDialog("Delete this recommendation?", isPresented: $confirmsDelete) {
            Button("Delete", role: .destructive) { _ = recommendations.delete(item.id) }
        }
        .confirmationDialog("Reopen this recommendation and clear its feedback?", isPresented: $confirmsReopen) {
            Button("Reopen", role: .destructive) { _ = recommendations.reopen(item.id) }
        }
    }
}
