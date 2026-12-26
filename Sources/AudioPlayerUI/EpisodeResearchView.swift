import SwiftUI
import AudioPlayerCore

public struct EpisodeResearchView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void

    @State private var selectedTrackID: UUID?
    @State private var timestampText = "0"
    @State private var kind: ResearchItemKind = .claim
    @State private var priority: ResearchPriority = .medium
    @State private var headlineInput = ""
    @State private var detailInput = ""
    @State private var sourceURLInput = ""
    @State private var tagsInput = ""
    @State private var importJSONText = ""
    @State private var isImportExpanded = false

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerBar
            statsStrip
            bannerArea
            filterBar
            captureForm
            Divider()
            itemList
        }
        .padding(16)
        .frame(minWidth: 800, minHeight: 560)
        .onAppear {
            if selectedTrackID == nil {
                selectedTrackID = model.currentTrack?.id ?? model.library.first?.id
            }
        }
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Episode Research & Fact-Check Workspace")
                    .font(.title2.bold())
                Text("Track claims, books, papers, tools, and follow-ups linked to exact episode timestamps.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Copy MD") { _ = model.copyEpisodeResearchMarkdown() }
            Button("Copy CSV") { _ = model.copyEpisodeResearchCSV() }
            Button("Copy JSON") { _ = model.copyEpisodeResearchJSON() }
            Button(isImportExpanded ? "Hide Import" : "Import JSON") { isImportExpanded.toggle() }
            Button("Done", action: onClose)
                .keyboardShortcut(.cancelAction)
        }
    }

    private var statsStrip: some View {
        let stats = model.episodeResearchStats
        return HStack(spacing: 12) {
            statBadge("Total", value: stats.totalCount)
            statBadge("Unverified", value: stats.unverifiedCount)
            statBadge("Verified", value: stats.verifiedCount)
            statBadge("Disputed", value: stats.disputedCount)
            statBadge("Completed", value: stats.completedCount)
            statBadge("High-Priority Open", value: stats.highPriorityOpenCount)
            Spacer()
        }
    }

    private func statBadge(_ label: String, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(.headline.monospacedDigit())
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    @ViewBuilder
    private var bannerArea: some View {
        if let errorText = model.episodeResearchErrorText {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Text(errorText)
                    .font(.callout)
                Spacer()
            }
            .padding(8)
            .background(Color.red.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        if let statusText = model.episodeResearchStatusText {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text(statusText)
                    .font(.callout)
                Spacer()
            }
            .padding(8)
            .background(Color.green.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        if isImportExpanded {
            VStack(alignment: .leading, spacing: 6) {
                Text("Paste Research Items JSON")
                    .font(.caption.bold())
                TextEditor(text: $importJSONText)
                    .font(.system(.caption, design: .monospaced))
                    .frame(height: 76)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
                HStack {
                    Spacer()
                    Button("Import Items") {
                        if model.importEpisodeResearchJSON(importJSONText) != nil {
                            importJSONText = ""
                            isImportExpanded = false
                        }
                    }
                    .disabled(importJSONText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(8)
            .background(Color.secondary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            TextField("Search claims, books, tags, episodes", text: $model.episodeResearchSearchText)
                .textFieldStyle(.roundedBorder)
            Picker(
                "Status",
                selection: Binding(
                    get: { model.episodeResearchPreferences.statusFilter },
                    set: { model.setEpisodeResearchStatusFilter($0) }
                )
            ) {
                Text("All Statuses").tag(Optional<ResearchVerificationStatus>.none)
                ForEach(ResearchVerificationStatus.allCases) { s in
                    Text(s.displayName).tag(Optional(s))
                }
            }
            .frame(width: 145)
            Picker(
                "Kind",
                selection: Binding(
                    get: { model.episodeResearchPreferences.kindFilter },
                    set: { model.setEpisodeResearchKindFilter($0) }
                )
            ) {
                Text("All Kinds").tag(Optional<ResearchItemKind>.none)
                ForEach(ResearchItemKind.allCases) { k in
                    Text(k.displayName).tag(Optional(k))
                }
            }
            .frame(width: 135)
            Picker(
                "Sort",
                selection: Binding(
                    get: { model.episodeResearchPreferences.sortOrder },
                    set: { model.setEpisodeResearchSortOrder($0) }
                )
            ) {
                ForEach(ResearchSortOrder.allCases) { order in
                    Text(order.displayName).tag(order)
                }
            }
            .frame(width: 165)
        }
    }

    private var captureForm: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Picker("Episode", selection: $selectedTrackID) {
                    ForEach(model.library) { track in
                        Text(model.displayTitle(for: track)).tag(Optional(track.id))
                    }
                }
                .frame(maxWidth: 210)
                TextField("Sec", text: $timestampText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 64)
                Picker("Kind", selection: $kind) {
                    ForEach(ResearchItemKind.allCases) { k in
                        Text(k.displayName).tag(k)
                    }
                }
                .frame(width: 120)
                Picker("Priority", selection: $priority) {
                    ForEach(ResearchPriority.allCases) { p in
                        Text(p.displayName).tag(p)
                    }
                }
                .frame(width: 110)
                Spacer()
                Button("Anchor to Now Playing") {
                    if model.captureCurrentTrackResearchItem(
                        kind: kind,
                        priority: priority,
                        headline: headlineInput,
                        detail: detailInput,
                        sourceURLString: sourceURLInput,
                        tagsText: tagsInput
                    ) != nil {
                        clearCaptureInputs()
                    }
                }
                .disabled(model.currentTrack == nil)
            }
            HStack(spacing: 8) {
                TextField("Claim, book title, paper, or action item", text: $headlineInput)
                    .textFieldStyle(.roundedBorder)
                TextField("Source URL (optional https://...)", text: $sourceURLInput)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 210)
            }
            HStack(spacing: 8) {
                TextField("Notes / verification evidence (optional)", text: $detailInput)
                    .textFieldStyle(.roundedBorder)
                TextField("Tags (comma-separated)", text: $tagsInput)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 170)
                Button("Save Item") {
                    guard let trackID = selectedTrackID,
                          let secs = Double(timestampText) else {
                        model.episodeResearchErrorText = EpisodeResearchError.invalidTimestamp.localizedDescription
                        return
                    }
                    if model.addEpisodeResearchItem(
                        trackID: trackID,
                        timestampSeconds: secs,
                        kind: kind,
                        priority: priority,
                        headline: headlineInput,
                        detail: detailInput,
                        sourceURLString: sourceURLInput,
                        tagsText: tagsInput
                    ) != nil {
                        clearCaptureInputs()
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private var itemList: some View {
        let items = model.visibleEpisodeResearchItems
        if items.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("No research items match the current filter.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(items) { item in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: item.kind.symbolName)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(item.headline)
                                .font(.callout.bold())
                            Text(item.status.displayName)
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.14))
                                .clipShape(Capsule())
                            Text(item.priority.displayName)
                                .font(.caption2)
                                .foregroundStyle(item.priority == .high ? .red : .secondary)
                        }
                        Text("\(item.trackTitle) · \(item.formattedTimestamp)\(item.showName.isEmpty ? "" : " · \(item.showName)")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if !item.detail.isEmpty {
                            Text(item.detail)
                                .font(.caption)
                        }
                        if !item.sourceURLString.isEmpty {
                            Text(item.sourceURLString)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.blue)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Button { _ = model.jumpToResearchItem(item) } label: {
                        Image(systemName: "play.fill")
                    }
                    .help("Jump to episode timestamp")
                    Button("Next Status") {
                        _ = model.cycleEpisodeResearchStatus(id: item.id)
                    }
                    Button(role: .destructive) {
                        _ = model.deleteEpisodeResearchItem(id: item.id)
                    } label: {
                        Image(systemName: "trash")
                    }
                }
                .padding(.vertical, 3)
            }
            .listStyle(.inset)
        }
    }

    private func clearCaptureInputs() {
        headlineInput = ""
        detailInput = ""
        sourceURLInput = ""
        tagsInput = ""
    }
}
