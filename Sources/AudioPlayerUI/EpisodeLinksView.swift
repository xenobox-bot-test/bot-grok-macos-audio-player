import SwiftUI
import AudioPlayerCore

struct EpisodeLinksSidebarSection: View {
    @ObservedObject var model: PlayerViewModel

    var body: some View {
        Section("References") {
            Label(model.episodeLinksSidebarTitle, systemImage: "link.badge.plus")
                .tag(LibrarySidebarSelection.episodeLinks)
                .accessibilityIdentifier("sidebarEpisodeLinksRow")
        }
    }
}

struct EpisodeLinksView: View {
    @ObservedObject var model: PlayerViewModel
    @Binding var editorTarget: EpisodeLinkEditorTarget?
    @Binding var importTrackID: UUID?
    @State private var linkPendingDeletion: UUID?

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            statusBanner
            if model.visibleEpisodeLinks.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "link")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text(model.episodeLinksEmptyText)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(model.visibleEpisodeLinks) { link in
                        episodeLinkRow(link)
                    }
                }
            }
        }
        .navigationTitle("Saved Links")
        .sheet(item: $editorTarget) { target in
            EpisodeLinkEditorSheet(model: model, target: target) {
                editorTarget = nil
            }
        }
        .sheet(
            isPresented: Binding(
                get: { importTrackID != nil },
                set: { if !$0 { importTrackID = nil } }
            )
        ) {
            if let trackID = importTrackID {
                EpisodeLinkImportSheet(model: model, initialTrackID: trackID) {
                    importTrackID = nil
                }
            }
        }
        .confirmationDialog(
            "Delete this saved link?",
            isPresented: Binding(
                get: { linkPendingDeletion != nil },
                set: { if !$0 { linkPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Link", role: .destructive) {
                if let id = linkPendingDeletion {
                    model.deleteEpisodeLink(id: id)
                }
                linkPendingDeletion = nil
            }
            Button("Cancel", role: .cancel) {
                linkPendingDeletion = nil
            }
        }
    }

    private var headerBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                TextField("Search links, notes, or tracks", text: $model.episodeLinkSearchText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("episodeLinksSearchField")
                Picker("Filter", selection: $model.episodeLinkFilter) {
                    ForEach(EpisodeLinkFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .labelsHidden()
                .frame(width: 140)
                Picker("Sort", selection: $model.episodeLinkSortOrder) {
                    ForEach(EpisodeLinkSortOrder.allCases) { sort in
                        Text(sort.title).tag(sort)
                    }
                }
                .labelsHidden()
                .frame(width: 130)
            }
            HStack {
                Text(model.episodeLinksSummaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    if let targetID = model.currentTrack?.id ?? model.library.first?.id {
                        model.openEpisodeLinkImportSheet(for: targetID)
                    }
                } label: {
                    Label("Import Show Notes", systemImage: "text.badge.plus")
                }
                .disabled(model.library.isEmpty && model.currentTrack == nil)
                .accessibilityIdentifier("importEpisodeLinksButton")

                Button {
                    if let targetID = model.currentTrack?.id ?? model.library.first?.id {
                        model.openEpisodeLinkEditor(for: targetID)
                    }
                } label: {
                    Label("Add Link", systemImage: "plus")
                }
                .disabled(model.library.isEmpty && model.currentTrack == nil)
                .accessibilityIdentifier("addEpisodeLinkButton")
            }
        }
        .padding(10)
    }

    @ViewBuilder
    private var statusBanner: some View {
        if let error = model.episodeLinkErrorText {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Text(error)
                    .font(.caption)
                Spacer()
                Button("Dismiss") { model.clearEpisodeLinkStatus() }
                    .buttonStyle(.borderless)
                    .font(.caption)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.red.opacity(0.1))
        } else if let status = model.episodeLinkStatusText {
            HStack {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text(status)
                    .font(.caption)
                Spacer()
                Button("Dismiss") { model.clearEpisodeLinkStatus() }
                    .buttonStyle(.borderless)
                    .font(.caption)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.green.opacity(0.08))
        }
    }

    private func episodeLinkRow(_ link: EpisodeLink) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: link.category.systemImage)
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(link.title)
                        .font(.headline)
                        .lineLimit(1)
                    Text(link.category.title)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.15))
                        .clipShape(Capsule())
                }
                Text(link.hostLabel)
                    .font(.caption)
                    .foregroundStyle(.blue)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    Text(model.episodeLinkTrackTitle(link))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let ts = link.timestamp {
                        Text(TimeFormatting.clock(ts))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                if !link.note.isEmpty {
                    Text(link.note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer()
            HStack(spacing: 6) {
                Button {
                    model.playEpisodeLinkTimestamp(id: link.id)
                } label: {
                    Image(systemName: link.timestamp == nil ? "play.fill" : "play.circle.fill")
                }
                .buttonStyle(.borderless)
                .help(link.timestamp == nil ? "Play Episode" : "Jump to Timestamp & Play")

                if let url = link.url {
                    Link(destination: url) {
                        Image(systemName: "arrow.up.right.square")
                    }
                    .buttonStyle(.borderless)
                    .help("Open Link in Browser")
                }

                Button {
                    model.openEpisodeLinkEditor(for: link.trackID, existingLinkID: link.id)
                } label: {
                    Image(systemName: "pencil")
                }
                .buttonStyle(.borderless)
                .help("Edit Link")

                Button(role: .destructive) {
                    linkPendingDeletion = link.id
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Delete Link")
            }
        }
        .padding(.vertical, 4)
    }
}

struct EpisodeLinkEditorSheet: View {
    @ObservedObject var model: PlayerViewModel
    let target: EpisodeLinkEditorTarget
    let onDismiss: () -> Void

    @State private var selectedTrackID: UUID
    @State private var title: String
    @State private var urlString: String
    @State private var category: EpisodeLinkCategory
    @State private var includeTimestamp: Bool
    @State private var timestampMinutes: String
    @State private var timestampSeconds: String
    @State private var note: String

    init(model: PlayerViewModel, target: EpisodeLinkEditorTarget, onDismiss: @escaping () -> Void) {
        self.model = model
        self.target = target
        self.onDismiss = onDismiss
        let existing = target.existingLinkID.flatMap { model.episodeLink(id: $0) }
        _selectedTrackID = State(initialValue: existing?.trackID ?? target.trackID)
        _title = State(initialValue: existing?.title ?? "")
        _urlString = State(initialValue: existing?.urlString ?? "")
        _category = State(initialValue: existing?.category ?? .resource)
        if let ts = existing?.timestamp {
            let whole = Int(ts.rounded(.down))
            _includeTimestamp = State(initialValue: true)
            _timestampMinutes = State(initialValue: String(whole / 60))
            _timestampSeconds = State(initialValue: String(format: "%02d", whole % 60))
        } else {
            _includeTimestamp = State(initialValue: false)
            _timestampMinutes = State(initialValue: "0")
            _timestampSeconds = State(initialValue: "00")
        }
        _note = State(initialValue: existing?.note ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(target.existingLinkID == nil ? "Add Episode Link" : "Edit Episode Link")
                .font(.headline)

            if target.existingLinkID == nil && !model.library.isEmpty {
                Picker("Episode", selection: $selectedTrackID) {
                    ForEach(model.library) { track in
                        Text(model.displayTitle(for: track)).tag(track.id)
                    }
                }
            }

            TextField("Link title", text: $title)
                .textFieldStyle(.roundedBorder)

            TextField("URL (http or https)", text: $urlString)
                .textFieldStyle(.roundedBorder)

            Picker("Category", selection: $category) {
                ForEach(EpisodeLinkCategory.allCases) { item in
                    Label(item.title, systemImage: item.systemImage).tag(item)
                }
            }

            HStack {
                Toggle("Attach timestamp", isOn: $includeTimestamp)
                if includeTimestamp {
                    TextField("Min", text: $timestampMinutes)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 56)
                    Text(":")
                    TextField("Sec", text: $timestampSeconds)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 48)
                    if model.currentTrack?.id == selectedTrackID {
                        Button("Use Current") {
                            let whole = max(0, Int(model.currentTime.rounded(.down)))
                            timestampMinutes = String(whole / 60)
                            timestampSeconds = String(format: "%02d", whole % 60)
                        }
                    }
                }
            }

            TextField("Optional note", text: $note)
                .textFieldStyle(.roundedBorder)

            if let error = model.episodeLinkErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel") { onDismiss() }
                Button(target.existingLinkID == nil ? "Save Link" : "Update Link") {
                    let parsedTimestamp = resolveTimestamp()
                    let succeeded: Bool
                    if let existingID = target.existingLinkID {
                        succeeded = model.updateEpisodeLink(
                            id: existingID,
                            title: title,
                            urlString: urlString,
                            timestamp: parsedTimestamp,
                            category: category,
                            note: note
                        )
                    } else {
                        succeeded = model.addEpisodeLink(
                            for: selectedTrackID,
                            title: title,
                            urlString: urlString,
                            timestamp: parsedTimestamp,
                            category: category,
                            note: note
                        ) != nil
                    }
                    if succeeded {
                        onDismiss()
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 440)
    }

    private func resolveTimestamp() -> TimeInterval? {
        guard includeTimestamp else { return nil }
        let mins = Int(timestampMinutes.trimmingCharacters(in: .whitespaces)) ?? 0
        let secs = Int(timestampSeconds.trimmingCharacters(in: .whitespaces)) ?? 0
        if mins < 0 || secs < 0 {
            return -1
        }
        return TimeInterval(mins * 60 + secs)
    }
}

struct EpisodeLinkImportSheet: View {
    @ObservedObject var model: PlayerViewModel
    let initialTrackID: UUID
    let onDismiss: () -> Void

    @State private var selectedTrackID: UUID
    @State private var rawText = ""
    @State private var category: EpisodeLinkCategory = .resource

    init(model: PlayerViewModel, initialTrackID: UUID, onDismiss: @escaping () -> Void) {
        self.model = model
        self.initialTrackID = initialTrackID
        self.onDismiss = onDismiss
        _selectedTrackID = State(initialValue: initialTrackID)
    }

    private var detectedCount: Int {
        EpisodeLinkLog.extractFromShowNotes(rawText).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Import Links from Show Notes")
                .font(.headline)

            if !model.library.isEmpty {
                Picker("Episode", selection: $selectedTrackID) {
                    ForEach(model.library) { track in
                        Text(model.displayTitle(for: track)).tag(track.id)
                    }
                }
            }

            Picker("Default Category", selection: $category) {
                ForEach(EpisodeLinkCategory.allCases) { item in
                    Label(item.title, systemImage: item.systemImage).tag(item)
                }
            }

            TextEditor(text: $rawText)
                .font(.body.monospaced())
                .frame(height: 160)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))

            Text(detectedCount == 1 ? "1 link detected" : "\(detectedCount) links detected")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let error = model.episodeLinkErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel") { onDismiss() }
                Button("Import") {
                    let added = model.importEpisodeLinksFromShowNotes(
                        for: selectedTrackID,
                        text: rawText,
                        defaultCategory: category
                    )
                    if added > 0 || model.episodeLinkErrorText == nil {
                        onDismiss()
                    }
                }
                .disabled(rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 480)
    }
}
