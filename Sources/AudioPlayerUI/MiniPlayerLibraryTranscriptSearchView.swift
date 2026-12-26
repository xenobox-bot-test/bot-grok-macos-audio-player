import SwiftUI
import AudioPlayerCore

public struct MiniPlayerLibraryTranscriptSearchView: View {
    @ObservedObject private var model: PlayerViewModel
    @State private var flashcardHitID: String?

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Search All Transcripts")
                    .font(.headline)
                Spacer()
                if model.canReturnFromMiniPlayerLibraryTranscriptSearch {
                    Button("Return to Previous Position") {
                        _ = model.returnFromMiniPlayerLibraryTranscriptSearch()
                    }
                    .accessibilityIdentifier("miniPlayerLibraryTranscriptReturn")
                }
            }
            HStack(spacing: 6) {
                TextField("Search words spoken in your episodes", text: $model.miniPlayerLibraryTranscriptQuery)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        if model.canRunMiniPlayerLibraryTranscriptSearch {
                            model.startMiniPlayerLibraryTranscriptSearch()
                        }
                    }
                    .accessibilityIdentifier("miniPlayerLibraryTranscriptQuery")
                if model.miniPlayerLibraryTranscriptIsSearching {
                    Button("Cancel") {
                        model.cancelMiniPlayerLibraryTranscriptSearch()
                    }
                    .accessibilityIdentifier("miniPlayerLibraryTranscriptCancel")
                } else {
                    Button("Search") {
                        model.startMiniPlayerLibraryTranscriptSearch()
                    }
                    .disabled(!model.canRunMiniPlayerLibraryTranscriptSearch)
                    .accessibilityIdentifier("miniPlayerLibraryTranscriptSearchButton")
                }
            }
            HStack(spacing: 8) {
                Picker("Search In", selection: Binding(
                    get: { model.miniPlayerLibraryTranscriptPreferences.scope },
                    set: { model.setMiniPlayerLibraryTranscriptScope($0) }
                )) {
                    ForEach(MiniPlayerLibraryTranscriptScope.allCases) { scope in
                        Text(scope.title).tag(scope)
                    }
                }
                .labelsHidden()
                .accessibilityIdentifier("miniPlayerLibraryTranscriptScope")
                Picker("Match", selection: Binding(
                    get: { model.miniPlayerLibraryTranscriptPreferences.mode },
                    set: { model.setMiniPlayerLibraryTranscriptMode($0) }
                )) {
                    ForEach(MiniPlayerLibraryTranscriptMatchMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                .accessibilityIdentifier("miniPlayerLibraryTranscriptMode")
                Spacer()
                if !model.miniPlayerLibraryTranscriptPreferences.recentSearches.isEmpty {
                    recentMenu
                }
            }
            Divider()
            content
            if let error = model.miniPlayerLibraryTranscriptError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("miniPlayerLibraryTranscriptError")
            }
            if let warning = model.miniPlayerLibraryTranscriptWarning {
                Text(warning)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let status = model.miniPlayerLibraryTranscriptStatus {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerLibraryTranscriptStatus")
            }
        }
        .padding(12)
        .frame(width: 440)
        .controlSize(.small)
        .accessibilityIdentifier("miniPlayerLibraryTranscriptSearchPopover")
    }

    private var recentMenu: some View {
        Menu("Recent") {
            ForEach(model.miniPlayerLibraryTranscriptPreferences.recentSearches, id: \.self) { query in
                Button(query) {
                    model.miniPlayerLibraryTranscriptQuery = query
                    model.startMiniPlayerLibraryTranscriptSearch()
                }
            }
            Divider()
            Button("Clear Recent Searches") {
                model.removeMiniPlayerLibraryTranscriptRecentSearch(nil)
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityIdentifier("miniPlayerLibraryTranscriptRecent")
    }

    @ViewBuilder
    private var content: some View {
        if model.miniPlayerLibraryTranscriptIsSearching {
            HStack {
                ProgressView()
                    .controlSize(.small)
                Text("Searching transcripts\u{2026}")
                    .font(.caption)
            }
        } else if let result = model.miniPlayerLibraryTranscriptResult {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(result.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("miniPlayerLibraryTranscriptSummary")
                    Spacer()
                    Button("Copy Results") {
                        _ = model.copyMiniPlayerLibraryTranscriptResults()
                    }
                    .disabled(result.hits.isEmpty)
                    .accessibilityIdentifier("miniPlayerLibraryTranscriptCopy")
                }
                if !result.unreadableEpisodes.isEmpty {
                    DisclosureGroup("\(result.unreadableEpisodes.count) unreadable transcripts") {
                        ForEach(Array(result.unreadableEpisodes.enumerated()), id: \.offset) { item in
                            Text(item.element)
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                    .font(.caption)
                    .accessibilityIdentifier("miniPlayerLibraryTranscriptUnreadable")
                }
                if result.hits.isEmpty {
                    Text("No transcript lines match \u{201C}\(result.query)\u{201D}")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(result.hits) { hit in
                                hitRow(hit)
                            }
                        }
                    }
                    .frame(maxHeight: 340)
                }
            }
        } else {
            Text("Find a phrase in the transcript files saved next to your episodes")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func hitRow(_ hit: MiniPlayerLibraryTranscriptHit) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(hit.episodeTitle)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Text(MiniPlayerTimeText.clock(hit.cue.startTime))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if let previous = hit.previousText, !previous.isEmpty {
                Text(previous)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(MiniPlayerTranscriptList.singleLine(hit.cue.text))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if let next = hit.nextText, !next.isEmpty {
                Text(next)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            HStack {
                Button("Open at This Line") {
                    _ = model.openMiniPlayerLibraryTranscriptHit(hit)
                }
                .accessibilityIdentifier("miniPlayerLibraryTranscriptOpen_\(hit.id)")
                Button("Make Flashcard") {
                    if model.makeMiniPlayerFlashcard(from: hit) {
                        flashcardHitID = hit.id
                    }
                }
                .disabled(model.miniPlayerFlashcardLoadFailed)
                .popover(isPresented: Binding(
                    get: { flashcardHitID == hit.id && model.miniPlayerFlashcardDraft != nil },
                    set: { presented in
                        if !presented && flashcardHitID == hit.id {
                            flashcardHitID = nil
                        }
                    }
                )) {
                    MiniPlayerFlashcardsView(model: model)
                }
                Spacer()
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}
