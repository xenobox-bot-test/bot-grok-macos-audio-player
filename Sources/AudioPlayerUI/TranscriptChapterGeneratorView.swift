import SwiftUI
import AudioPlayerCore

struct TranscriptChapterGeneratorButton: View {
    @ObservedObject var model: PlayerViewModel
    var showsTitle = false
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            if showsTitle {
                Label("Create Chapters from Transcript", systemImage: "text.badge.star")
            } else {
                Image(systemName: "text.badge.star")
            }
        }
        .buttonStyle(.borderless)
        .disabled(!model.hasTranscriptForCurrentTrack)
        .help("Create chapters from the transcript")
        .accessibilityLabel("Create Chapters from Transcript")
        .accessibilityIdentifier(showsTitle ? "generateTranscriptChaptersPanelButton" : "generateTranscriptChaptersButton")
        .sheet(isPresented: $isPresented) {
            TranscriptChapterGeneratorView(player: model)
        }
    }
}

struct TranscriptChapterGeneratorView: View {
    @ObservedObject var player: PlayerViewModel
    @StateObject private var editor = TranscriptChapterEditor()
    @Environment(\.dismiss) private var dismiss
    @State private var pendingDetail: TranscriptChapterDetail?
    @State private var confirmRegeneration = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Create Chapters from Transcript")
                        .font(.title2.bold())
                    Text(editor.episodeTitle)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button(editor.saved ? "Done" : "Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("closeTranscriptChapterGenerator")
            }

            controls

            if let stale = editor.staleReason(player: player) {
                HStack {
                    Label(stale, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("Generate Again") { editor.load(player: player) }
                        .disabled(!player.hasTranscriptForCurrentTrack)
                }
                .font(.callout)
            }

            if !editor.existingChapters.isEmpty && !editor.saved {
                existingSummary
            }

            Divider()

            if let draft = editor.draft, !draft.chapters.isEmpty {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(draft.chapters) { chapter in
                            chapterRow(chapter, index: draft.chapters.firstIndex(where: { $0.id == chapter.id }) ?? 0, count: draft.chapters.count)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .disabled(editor.saved)
            } else {
                Spacer()
                Text("No chapters to preview")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                Spacer()
            }

            Divider()
            footer
        }
        .padding(20)
        .frame(minWidth: 620, idealWidth: 700, minHeight: 480, idealHeight: 620)
        .onAppear {
            if editor.draft == nil {
                player.loadEmbeddedChaptersForCurrentTrackIfNeeded()
                editor.load(player: player)
            }
        }
        .alert("Replace your edits?", isPresented: $confirmRegeneration) {
            Button("Generate Again", role: .destructive) {
                editor.load(player: player, detail: pendingDetail)
                pendingDetail = nil
            }
            Button("Cancel", role: .cancel) {
                pendingDetail = nil
            }
        } message: {
            Text("Generating chapters again discards the changes you made in this preview")
        }
        .accessibilityIdentifier("transcriptChapterGenerator")
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Picker("Detail", selection: Binding(
                    get: { editor.detail },
                    set: { requestRegeneration(detail: $0) }
                )) {
                    ForEach(TranscriptChapterDetail.allCases) { detail in
                        Text(detail.title).tag(detail)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 300)
                .disabled(editor.saved)

                Picker("Existing chapters", selection: Binding(
                    get: { editor.mode },
                    set: { editor.setMode($0) }
                )) {
                    ForEach(TranscriptChapterSaveMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .disabled(editor.saved)
            }
            HStack {
                Button("Add at Current Position") {
                    editor.add(at: player.currentTime)
                }
                .disabled(editor.saved || editor.draft == nil || player.currentTrack?.id != editor.trackID)

                Button("Undo Edit") { editor.undoEdit() }
                    .disabled(!editor.canUndoEdit)

                Spacer()

                Button("Select All") {
                    editor.edit { draft in
                        for chapter in draft.chapters {
                            draft.setIncluded(true, id: chapter.id)
                        }
                    }
                }
                .disabled(editor.saved || editor.draft == nil)

                Button("Select None") {
                    editor.edit { draft in
                        for chapter in draft.chapters {
                            draft.setIncluded(false, id: chapter.id)
                        }
                    }
                }
                .disabled(editor.saved || editor.draft == nil)
            }
            .controlSize(.small)
        }
    }

    private var existingSummary: some View {
        VStack(alignment: .leading, spacing: 4) {
            if editor.mode == .replaceUserChapters {
                Text("Saving replaces \(editor.userChapterIDs.count) of your chapters. Chapters embedded in the episode are kept")
            } else {
                Text("\(editor.existingChapters.count) existing chapters will be kept. Suggestions at the same times are unselected")
            }
            DisclosureGroup("Existing chapters that will remain") {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(editor.retainedChapters) { chapter in
                            Text("\(TimeFormatting.clock(chapter.startTime))  \(chapter.title)")
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxHeight: 90)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func chapterRow(_ chapter: GeneratedTranscriptChapter, index: Int, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Toggle("Include chapter", isOn: Binding(
                    get: { current(chapter.id)?.isIncluded ?? false },
                    set: { included in
                        editor.edit { $0.setIncluded(included, id: chapter.id) }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .accessibilityLabel("Include \(chapter.title)")

                TextField("Start", text: Binding(
                    get: { current(chapter.id)?.timeText ?? "" },
                    set: { text in
                        editor.edit { draft in
                            if let position = draft.chapters.firstIndex(where: { $0.id == chapter.id }) {
                                draft.chapters[position].timeText = text
                            }
                        }
                    }
                ))
                .textFieldStyle(.roundedBorder)
                .monospacedDigit()
                .frame(width: 90)
                .accessibilityLabel("Chapter start time")

                TextField("Chapter title", text: Binding(
                    get: { current(chapter.id)?.title ?? "" },
                    set: { text in
                        editor.edit { draft in
                            if let position = draft.chapters.firstIndex(where: { $0.id == chapter.id }) {
                                draft.chapters[position].title = text
                            }
                        }
                    }
                ))
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Chapter title")

                Button {
                    editor.preview(id: chapter.id, player: player)
                } label: {
                    Image(systemName: "play.circle")
                }
                .buttonStyle(.borderless)
                .help("Listen from this chapter")
                .accessibilityLabel("Listen from \(chapter.title)")
                .disabled(chapter.startTime == nil || player.currentTrack?.id != editor.trackID)

                Menu {
                    Button("Split in Half") { editor.split(id: chapter.id) }
                        .disabled(editor.draft?.splitTime(for: chapter.id) == nil)
                    Button("Merge with Next Chapter") {
                        editor.edit { draft in
                            _ = draft.mergeWithNext(id: chapter.id)
                        }
                    }
                    .disabled(index + 1 >= count)
                    Button("Use Current Playback Position") {
                        guard player.currentTrack?.id == editor.trackID else { return }
                        let time = player.currentTime
                        editor.edit { draft in
                            if let position = draft.chapters.firstIndex(where: { $0.id == chapter.id }) {
                                draft.chapters[position].timeText = TranscriptChapterGenerator.formatTime(time)
                            }
                        }
                    }
                    .disabled(player.currentTrack?.id != editor.trackID)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel("Edit chapter")
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(chapter.reason.rawValue)
                    .font(.caption.weight(.medium))
                if !chapter.excerpt.isEmpty {
                    Text(chapter.excerpt)
                        .font(.caption)
                        .lineLimit(2)
                }
            }
            .foregroundStyle(.secondary)

            if let conflict = editor.draft?.conflict(for: chapter, retained: editor.retainedChapters) {
                Text("Existing chapter at this time: \(conflict.title)")
                    .font(.caption)
                    .foregroundStyle(chapter.isIncluded ? Color.red : Color.secondary)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(chapter.isIncluded ? 0.10 : 0.04)))
        .opacity(chapter.isIncluded ? 1 : 0.72)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let error = editor.error {
                Text(error)
                    .foregroundStyle(.red)
                    .font(.callout)
                    .accessibilityIdentifier("transcriptChapterGeneratorError")
            } else if !editor.saved, let problem = editor.validationProblem {
                Text(problem)
                    .foregroundStyle(.orange)
                    .font(.callout)
            }
            if let message = editor.message {
                Text(message)
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }
            HStack {
                Text("\(editor.draft?.selectedCount ?? 0) of \(editor.draft?.chapters.count ?? 0) chapters selected")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Copy Chapter List") { editor.copyChapters() }
                    .disabled(editor.draft == nil || (!editor.saved && editor.validationProblem != nil))
                if editor.saved {
                    Button("Undo Save") { editor.undoSave(player: player) }
                        .disabled(!player.canUndoTranscriptChapterSave)
                } else {
                    Button("Save Chapters") { editor.save(player: player) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(
                            editor.draft == nil ||
                            editor.validationProblem != nil ||
                            editor.staleReason(player: player) != nil
                        )
                        .accessibilityIdentifier("saveGeneratedTranscriptChapters")
                }
            }
        }
    }

    private func current(_ id: UUID) -> GeneratedTranscriptChapter? {
        editor.draft?.chapters.first { $0.id == id }
    }

    private func requestRegeneration(detail: TranscriptChapterDetail) {
        guard detail != editor.detail else { return }
        if editor.canUndoEdit {
            pendingDetail = detail
            confirmRegeneration = true
        } else {
            editor.load(player: player, detail: detail)
        }
    }
}
