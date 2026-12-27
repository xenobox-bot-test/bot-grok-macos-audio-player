import SwiftUI
import AudioPlayerCore

struct PodcastReadingCard: View {
    @ObservedObject var reading: PodcastReadingListModel
    let item: ReadingItem
    @State private var progress: Double
    @State private var takeaway = ""
    @State private var editingTakeaway: UUID?
    @State private var editedTakeaway = ""
    @State private var confirmsDelete = false
    @State private var mergeTarget: ReadingItem?

    init(reading: PodcastReadingListModel, item: ReadingItem) {
        self.reading = reading
        self.item = item
        _progress = State(initialValue: Double(item.progress))
    }

    private var mentions: [ReadingMention] {
        guard let episode = reading.filter.episodeID else { return item.mentions }
        return item.mentions.filter { $0.source.trackID == episode } +
            item.mentions.filter { $0.source.trackID != episode }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Image(systemName: item.kind.systemImage).font(.title2).foregroundColor(.accentColor)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(.headline)
                    if !item.author.isEmpty {
                        Text(item.author).foregroundColor(.secondary)
                    }
                    Text("\(item.kind.rawValue), \(item.category.rawValue)")
                        .font(.caption).foregroundColor(.secondary)
                    if !item.aliases.isEmpty {
                        Text("Also known as " + item.aliases.joined(separator: ", "))
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
                Spacer()
                Text(item.status.rawValue).font(.callout.bold())
            }
            tracking.disabled(!reading.canEdit)
            Divider()
            ForEach(mentions) { mention in
                mentionRow(mention)
            }
            takeaways
            actions.disabled(!reading.canEdit)
        }
        .padding(12)
        .background(Color.secondary.opacity(0.07))
        .cornerRadius(8)
        .onChange(of: item.progress) { value in
            progress = Double(value)
        }
        .confirmationDialog("Delete this reading item and its episode mentions?", isPresented: $confirmsDelete) {
            Button("Delete Reading", role: .destructive) { _ = reading.delete(item.id) }
        }
        .confirmationDialog(
            "Merge these reading items?",
            isPresented: Binding<Bool>(get: { mergeTarget != nil }, set: { if !$0 { mergeTarget = nil } }),
            presenting: mergeTarget
        ) { target in
            Button("Merge into \(target.title)") { _ = reading.merge(item.id, into: target.id) }
        } message: { target in
            Text("All episode mentions and takeaways from \(item.title) will be added to \(target.title).")
        }
    }

    private var tracking: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("Status", selection: Binding<ReadingStatus>(
                    get: { item.status },
                    set: { _ = reading.setStatus($0, for: item.id) }
                )) {
                    ForEach(ReadingStatus.allCases) { status in
                        Text(status.rawValue).tag(status)
                    }
                }
                .frame(width: 210)
                Spacer()
                ForEach(1...5, id: \.self) { star in
                    Button {
                        _ = reading.setRating(item.rating == star ? 0 : star, for: item.id)
                    } label: {
                        Image(systemName: star <= item.rating ? "star.fill" : "star")
                            .foregroundColor(star <= item.rating ? .orange : .secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Rate \(star) stars")
                    .help(item.rating == star ? "Clear rating" : "Rate \(star) stars")
                }
            }
            HStack {
                Text("Progress")
                Slider(value: $progress, in: 0...100, step: 1)
                    .accessibilityLabel("Reading progress")
                Text("\(Int(progress.rounded()))%").monospacedDigit().frame(width: 44, alignment: .trailing)
                Button("Save Progress") {
                    _ = reading.setProgress(Int(progress.rounded()), for: item.id)
                }
                .disabled(Int(progress.rounded()) == item.progress)
            }
        }
    }

    private func mentionRow(_ mention: ReadingMention) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Button {
                    _ = reading.play(mention)
                } label: {
                    Label("\(mention.source.episodeTitle) at \(PodcastGlossaryText.timestamp(mention.source.timestamp))", systemImage: "play.circle")
                }
                .buttonStyle(.link)
                .disabled(!reading.isAvailable(mention.source))
                if !mention.recommender.isEmpty {
                    Text("Recommended by \(mention.recommender)").font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Button("Edit Mention") { _ = reading.edit(item.id, mentionID: mention.id) }
                    .buttonStyle(.link)
                    .disabled(!reading.canEdit)
                if item.mentions.count > 1 {
                    Button {
                        _ = reading.removeMention(mention.id, from: item.id)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.plain)
                    .help("Remove this episode mention")
                    .accessibilityLabel("Remove this episode mention")
                    .disabled(!reading.canEdit)
                }
            }
            if !mention.quote.isEmpty {
                Text(mention.quote).italic().foregroundColor(.secondary).textSelection(.enabled)
            }
        }
    }

    private var takeaways: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !item.takeaways.isEmpty {
                Text("Takeaways").font(.subheadline.bold())
            }
            ForEach(item.takeaways) { entry in
                HStack(alignment: .top) {
                    if editingTakeaway == entry.id {
                        TextField("Takeaway", text: $editedTakeaway)
                        Button("Save") {
                            if reading.editTakeaway(entry.id, text: editedTakeaway, in: item.id) {
                                editingTakeaway = nil
                            }
                        }
                        Button("Cancel") { editingTakeaway = nil }
                    } else {
                        Text(entry.text).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                        Button("Edit") {
                            editingTakeaway = entry.id
                            editedTakeaway = entry.text
                        }
                        .buttonStyle(.link)
                        Button {
                            _ = reading.removeTakeaway(entry.id, from: item.id)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.plain)
                        .help("Remove takeaway")
                        .accessibilityLabel("Remove takeaway")
                    }
                }
            }
            HStack {
                TextField("Add a takeaway", text: $takeaway)
                Button("Add Takeaway") {
                    if reading.addTakeaway(takeaway, to: item.id) {
                        takeaway = ""
                    }
                }
                .disabled(ReadingText.clean(takeaway).isEmpty)
            }
        }
        .disabled(!reading.canEdit)
    }

    private var actions: some View {
        HStack {
            Button("Edit") { _ = reading.edit(item.id) }
            Button("Add Current Moment") { _ = reading.addCurrentMention(to: item.id) }
                .disabled(reading.currentTrack == nil)
            Menu("Merge Into") {
                ForEach(reading.saved.items.filter { $0.id != item.id && $0.kind == item.kind }) { other in
                    Button(other.author.isEmpty ? other.title : "\(other.title) by \(other.author)") {
                        mergeTarget = other
                    }
                }
            }
            .frame(width: 120)
            .disabled(!reading.saved.items.contains(where: { $0.id != item.id && $0.kind == item.kind }))
            Spacer()
            Button("Delete", role: .destructive) { confirmsDelete = true }
        }
    }
}

struct PodcastReadingEditor: View {
    @ObservedObject var reading: PodcastReadingListModel
    @State private var value: ReadingDraft

    init(reading: PodcastReadingListModel, initial: ReadingDraft) {
        self.reading = reading
        _value = State(initialValue: initial)
    }

    private var duplicate: ReadingItem? {
        guard !ReadingText.key(value.item.title).isEmpty,
              let index = reading.saved.matchingIndex(for: value.item, excluding: value.item.id) else { return nil }
        return reading.saved.items[index]
    }

    private var currentMention: ReadingMention? {
        guard let index = value.mentionIndex else { return nil }
        return value.item.mentions[index]
    }

    private func mentionBinding(_ keyPath: WritableKeyPath<ReadingMention, String>) -> Binding<String> {
        Binding<String>(
            get: {
                guard let index = value.mentionIndex else { return "" }
                return value.item.mentions[index][keyPath: keyPath]
            },
            set: { text in
                guard let index = value.mentionIndex else { return }
                value.item.mentions[index][keyPath: keyPath] = text
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(reading.saved.items.contains(where: { $0.id == value.item.id }) ? "Edit Reading" : "Save Reading")
                .font(.title3.bold())
            TextField("Title", text: $value.item.title)
                .accessibilityIdentifier("podcastReadingTitle")
            TextField("Author", text: $value.item.author)
            HStack {
                Picker("Type", selection: $value.item.kind) {
                    ForEach(ReadingKind.allCases) { kind in
                        Text(kind.rawValue).tag(kind)
                    }
                }
                Picker("Category", selection: $value.item.category) {
                    ForEach(ReadingCategory.allCases) { category in
                        Text(category.rawValue).tag(category)
                    }
                }
            }
            aliasFields
            Divider()
            sourceFields
            Divider()
            trackingFields
            if let duplicate {
                Label("\(duplicate.title) is already in your reading list. You can combine this recommendation with it.", systemImage: "square.on.square")
                    .foregroundColor(.orange)
            }
            HStack {
                Button("Cancel") { reading.cancelDraft() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if duplicate != nil {
                    Button("Save Separately") { save(combine: false) }
                    Button("Save and Merge") { save(combine: true) }
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Save") { save(combine: false) }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .textFieldStyle(.roundedBorder)
    }

    private var aliasFields: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Alternative titles").font(.subheadline)
            ForEach($value.aliases) { $alias in
                HStack {
                    TextField("Alternative title", text: $alias.text)
                    Button {
                        let id = alias.id
                        value.aliases.removeAll { $0.id == id }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.plain)
                    .help("Remove this alternative title")
                    .accessibilityLabel("Remove this alternative title")
                }
            }
            Button("Add Alternative Title") {
                value.aliases.append(ReadingAliasDraft())
            }
            .disabled(value.aliases.count >= 50)
        }
    }

    private var sourceFields: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Episode Mention").font(.headline)
            Picker("Episode", selection: Binding<UUID>(
                get: { currentMention?.source.trackID ?? UUID() },
                set: { id in
                    guard let index = value.mentionIndex,
                          value.item.mentions[index].source.trackID != id,
                          let track = reading.tracks.first(where: { $0.id == id }),
                          let source = try? PodcastGlossarySource(track: track, timestamp: 0) else { return }
                    value.item.mentions[index].source = source
                    value.timeText = "0:00"
                }
            )) {
                if let mention = currentMention,
                   !reading.tracks.contains(where: { $0.id == mention.source.trackID }) {
                    Text(mention.source.episodeTitle + " (unavailable)").tag(mention.source.trackID)
                }
                ForEach(reading.tracks) { track in
                    Text(track.title).tag(track.id)
                }
            }
            TextField("Timestamp", text: $value.timeText)
            TextField("Recommended by", text: mentionBinding(\.recommender))
            Text("Quote").font(.subheadline)
            TextEditor(text: mentionBinding(\.quote))
                .frame(minHeight: 90)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
        }
    }

    private var trackingFields: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("Status", selection: Binding<ReadingStatus>(
                    get: { value.item.status },
                    set: { value.item.setStatus($0) }
                )) {
                    ForEach(ReadingStatus.allCases) { status in
                        Text(status.rawValue).tag(status)
                    }
                }
                Picker("Rating", selection: $value.item.rating) {
                    Text("Unrated").tag(0)
                    ForEach(1...5, id: \.self) { star in
                        Text(star == 1 ? "1 star" : "\(star) stars").tag(star)
                    }
                }
            }
            Stepper(
                "Progress: \(value.item.progress)%",
                value: Binding<Int>(
                    get: { value.item.progress },
                    set: { try? value.item.setProgress($0) }
                ),
                in: 0...100,
                step: 5
            )
        }
    }

    private func save(combine: Bool) {
        reading.draft = value
        _ = reading.saveDraft(combineExisting: combine)
    }
}
