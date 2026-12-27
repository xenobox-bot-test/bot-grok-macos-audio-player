import SwiftUI
import AudioPlayerCore

public struct TranscriptView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(spacing: 0) {
            TranscriptHeader(model: model)
            Divider()
            if let status = model.transcriptPanelStatusText {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "text.quote")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text(status)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("transcriptStatusText")
                    Button("Reload Transcript") { model.reloadTranscriptForCurrentTrack() }
                        .disabled(model.currentTrack == nil)
                        .accessibilityIdentifier("reloadTranscriptButton")
                    Spacer()
                }
                .padding()
                .frame(maxWidth: .infinity)
            } else {
                TranscriptCueList(model: model)
            }
        }
        .frame(minWidth: 240)
        .accessibilityIdentifier("transcriptPanel")
    }
}

struct TranscriptHeader: View {
    @ObservedObject var model: PlayerViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Transcript")
                    .font(.headline)
                Spacer()
                Button { model.jumpToPreviousTranscriptCue() } label: { Image(systemName: "chevron.backward") }
                    .buttonStyle(.borderless)
                    .disabled(!model.canJumpToPreviousTranscriptCue)
                    .help("Previous transcript line")
                    .accessibilityIdentifier("previousTranscriptCueButton")
                Button { model.jumpToNextTranscriptCue() } label: { Image(systemName: "chevron.forward") }
                    .buttonStyle(.borderless)
                    .disabled(!model.canJumpToNextTranscriptCue)
                    .help("Next transcript line")
                    .accessibilityIdentifier("nextTranscriptCueButton")
                Menu {
                    Button(model.copyVisibleTranscriptLinesTitle) { model.copyVisibleTranscriptLines() }
                        .disabled(!model.canCopyVisibleTranscriptLines)
                    Button(model.copyVisibleTranscriptLinesTitle + " as Markdown") { model.copyVisibleTranscriptLines(style: .markdown) }
                        .disabled(!model.canCopyVisibleTranscriptLines)
                    if model.isTranscriptLineFilterActive {
                        Button("Copy Full Transcript") { model.copyTranscript() }
                            .disabled(!model.canCopyTranscript)
                        Button("Copy Full Transcript as Markdown") { model.copyTranscript(style: .markdown) }
                            .disabled(!model.canCopyTranscript)
                    }
                    Divider()
                    Button("Copy Current Line") { model.copyCurrentTranscriptLine() }
                        .disabled(!model.canCopyCurrentTranscriptLine)
                    Button("Copy Current Line as Markdown") { model.copyCurrentTranscriptLine(style: .markdown) }
                        .disabled(!model.canCopyCurrentTranscriptLine)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(!model.canCopyTranscript)
                .help("Copy transcript lines with timestamps")
                .accessibilityLabel("Copy transcript")
                .accessibilityIdentifier("transcriptCopyMenu")
                Button { model.toggleTranscriptChapterHeaders() } label: {
                    Image(systemName: model.showsTranscriptChapterHeaders ? "list.bullet.indent" : "list.bullet")
                }
                .buttonStyle(.borderless)
                .disabled(!model.canToggleTranscriptChapterHeaders)
                .help(model.transcriptChapterHeadersButtonTitle)
                .accessibilityLabel(model.transcriptChapterHeadersButtonTitle)
                .accessibilityIdentifier("transcriptChapterHeadersButton")
                Button { model.toggleBookmarkedTranscriptLinesOnly() } label: {
                    Image(systemName: model.showsBookmarkedTranscriptLinesOnly ? "bookmark.circle.fill" : "bookmark.circle")
                }
                .buttonStyle(.borderless)
                .disabled(!model.canShowBookmarkedTranscriptLinesOnly)
                .help(model.bookmarkedTranscriptLinesOnlyButtonTitle)
                .accessibilityLabel(model.bookmarkedTranscriptLinesOnlyButtonTitle)
                .accessibilityIdentifier("bookmarkedTranscriptLinesOnlyButton")
                Button { model.toggleBookmarkForCurrentTranscriptLine() } label: {
                    Image(systemName: model.activeTranscriptCue.map { model.hasBookmark(forTranscriptCue: $0) } == true ? "bookmark.fill" : "bookmark")
                }
                .buttonStyle(.borderless)
                .disabled(!model.canBookmarkCurrentTranscriptLine)
                    .help(model.currentTranscriptLineBookmarkActionTitle)
                    .accessibilityLabel(model.currentTranscriptLineBookmarkActionTitle)
                    .accessibilityIdentifier("bookmarkCurrentTranscriptLineButton")
                Button { model.reloadTranscriptForCurrentTrack() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .disabled(model.currentTrack == nil)
                    .help("Reload transcript from disk")
                    .accessibilityIdentifier("reloadTranscriptHeaderButton")
                Button { model.isTranscriptPanelPresented = false } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help("Hide transcript")
                    .accessibilityIdentifier("hideTranscriptButton")
            }
            if let source = model.transcriptSourceText {
                HStack(spacing: 6) {
                    Text(source)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("transcriptSourceText")
                    Spacer(minLength: 4)
                    TranscriptChapterGeneratorButton(model: model)
                    BatchTranscriptChapterButton(model: model, showsTitle: false)
                }
            }
            TranscriptTimingControls(model: model)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search transcript", text: $model.transcriptSearchText)
                    .textFieldStyle(.plain)
                    .accessibilityIdentifier("transcriptSearchField")
                if !model.transcriptSearchText.isEmpty {
                    Button { model.clearTranscriptSearch() } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless)
                        .help("Clear transcript search")
                        .accessibilityIdentifier("clearTranscriptSearchButton")
                }
                Button { model.jumpToPreviousTranscriptMatch() } label: { Image(systemName: "chevron.up") }
                    .buttonStyle(.borderless)
                    .disabled(!model.canStepThroughTranscriptMatches)
                    .help("Previous match")
                    .accessibilityIdentifier("previousTranscriptMatchButton")
                Button { model.jumpToNextTranscriptMatch() } label: { Image(systemName: "chevron.down") }
                    .buttonStyle(.borderless)
                    .disabled(!model.canStepThroughTranscriptMatches)
                    .help("Next match")
                    .accessibilityIdentifier("nextTranscriptMatchButton")
            }
            if let summary = model.transcriptSearchSummaryText {
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("transcriptSearchSummaryText")
            }
            if let status = model.transcriptCopyStatus {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("transcriptCopyStatus")
            }
        }
        .padding(10)
    }
}

struct TranscriptCueList: View {
    @ObservedObject var model: PlayerViewModel

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if model.visibleTranscriptCues.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.transcriptNoVisibleLinesText)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("transcriptNoMatchesText")
                        if model.showsBookmarkedTranscriptLinesOnly {
                            Button("Show All Lines") { model.showAllTranscriptLines() }
                                .accessibilityIdentifier("showAllTranscriptLinesButton")
                        }
                    }
                }
                ForEach(model.visibleTranscriptCues) { cue in
                    ForEach(model.transcriptChapterHeaders(before: cue)) { header in
                        TranscriptChapterHeaderRow(
                            header: header,
                            isCurrent: model.isCurrentTranscriptChapterHeader(header),
                            help: model.transcriptChapterHeaderHelp(header)
                        ) {
                            model.seek(toTranscriptChapterHeader: header)
                        }
                    }
                    TranscriptCueRow(
                        cue: cue,
                        displayTime: model.transcriptDisplayTime(for: cue),
                        isActive: cue.id == model.activeTranscriptCue?.id,
                        isFocusedMatch: cue.id == model.focusedTranscriptMatchCueID,
                        isRevealedFromBookmark: cue.id == model.revealedTranscriptCueID,
                        matchRanges: model.transcriptMatchRanges(in: cue),
                        isBookmarked: model.bookmarkedTranscriptCueIDs.contains(cue.id)
                    ) {
                        model.seek(toTranscriptCue: cue)
                    }
                    .contextMenu {
                        Button("Copy Line with Time") { model.copyTranscriptLine(cue) }
                        Button("Copy Line as Markdown Quote") { model.copyTranscriptLine(cue, style: .markdown) }
                        Divider()
                        Button(model.transcriptCueBookmarkActionTitle(for: cue)) { model.toggleBookmark(forTranscriptCue: cue) }
                        Divider()
                        Button("This Line Is Playing Now") { model.alignTranscriptCueWithPlayback(cue) }
                            .disabled(!model.canAlignTranscriptCueWithPlayback(cue))
                    }
                    .id(cue.id)
                }
                ForEach(model.trailingTranscriptChapterHeaders) { header in
                    TranscriptChapterHeaderRow(
                        header: header,
                        isCurrent: model.isCurrentTranscriptChapterHeader(header),
                        help: model.transcriptChapterHeaderHelp(header)
                    ) {
                        model.seek(toTranscriptChapterHeader: header)
                    }
                }
            }
            .onChange(of: model.transcriptRevealRequest) { _ in
                if let revealed = model.revealedTranscriptCueID {
                    withAnimation { proxy.scrollTo(revealed, anchor: .center) }
                }
            }
            .onChange(of: model.focusedTranscriptMatchCueID) { focused in
                if let focused {
                    withAnimation { proxy.scrollTo(focused, anchor: .center) }
                }
            }
            .onChange(of: model.followedTranscriptCueID) { followed in
                if let followed, !model.isTranscriptLineFilterActive {
                    withAnimation { proxy.scrollTo(followed, anchor: .center) }
                }
            }
            .onAppear {
                if let revealed = model.revealedTranscriptCueID {
                    proxy.scrollTo(revealed, anchor: .center)
                } else if let followed = model.followedTranscriptCueID {
                    proxy.scrollTo(followed, anchor: .center)
                }
            }
        }
    }
}

struct TranscriptCueRow: View {
    let cue: TranscriptCue
    let displayTime: TimeInterval
    let isActive: Bool
    let isFocusedMatch: Bool
    let isRevealedFromBookmark: Bool
    let matchRanges: [Range<String.Index>]
    let isBookmarked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(TimeFormatting.clock(displayTime))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
                    .frame(minWidth: 40, alignment: .trailing)
                Text(highlightedText)
                    .fontWeight(isActive ? .semibold : .regular)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isBookmarked {
                    Image(systemName: "bookmark.fill")
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                        .accessibilityLabel("Bookmarked line")
                        .accessibilityIdentifier("transcriptCueBookmarkBadge-\(cue.id)")
                }
            }
            .padding(.vertical, 3)
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isActive ? Color.accentColor.opacity(0.15) : (isFocusedMatch ? Color.yellow.opacity(0.18) : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(isRevealedFromBookmark ? Color.accentColor : Color.clear, lineWidth: 2)
        )
        .buttonStyle(.plain)
        .help("Jump to \(TimeFormatting.clock(displayTime))")
        .accessibilityIdentifier("transcriptCueRow-\(cue.id)")
    }

    private var highlightedText: AttributedString {
        var attributed = AttributedString(cue.text)
        for range in matchRanges {
            guard let lower = AttributedString.Index(range.lowerBound, within: attributed),
                  let upper = AttributedString.Index(range.upperBound, within: attributed) else { continue }
            attributed[lower..<upper].backgroundColor = Color.yellow.opacity(0.45)
        }
        return attributed
    }
}

struct TranscriptChapterHeaderRow: View {
    let header: TranscriptChapterHeader
    let isCurrent: Bool
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "bookmark.square")
                    .font(.caption)
                    .foregroundStyle(isCurrent ? Color.accentColor : Color.secondary)
                Text(header.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isCurrent ? Color.accentColor : Color.primary)
                    .lineLimit(1)
                Text(TimeFormatting.clock(header.startTime))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                Rectangle()
                    .fill(Color.secondary.opacity(0.25))
                    .frame(height: 1)
            }
            .padding(.top, 6)
            .padding(.bottom, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel("Chapter \(header.title)")
        .accessibilityIdentifier("transcriptChapterHeader-\(header.chapterID.uuidString)")
    }
}

public struct LiveTranscriptCaption: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        if let caption = model.liveTranscriptCaptionText {
            Button {
                model.isTranscriptPanelPresented = true
            } label: {
                Text(caption)
                    .font(.callout)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .padding(.horizontal, 8)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.1)))
            }
            .buttonStyle(.plain)
            .help("Show transcript")
            .accessibilityIdentifier("liveTranscriptCaption")
            .contextMenu {
                Button("Copy Current Line with Time") { model.copyCurrentTranscriptLine() }
                Button("Copy Current Line as Markdown Quote") { model.copyCurrentTranscriptLine(style: .markdown) }
            }
        }
    }
}

struct TranscriptTimingControls: View {
    @ObservedObject var model: PlayerViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Button("Later") { model.makeTranscriptLater() }
                    .disabled(!model.canMakeTranscriptLater)
                    .help("Show transcript lines later")
                    .accessibilityIdentifier("transcriptLaterButton")
                Text(model.transcriptTimingOffsetText)
                    .font(.caption)
                    .monospacedDigit()
                    .accessibilityIdentifier("transcriptTimingOffsetText")
                Button("Earlier") { model.makeTranscriptEarlier() }
                    .disabled(!model.canMakeTranscriptEarlier)
                    .help("Show transcript lines earlier")
                    .accessibilityIdentifier("transcriptEarlierButton")
                Button("Reset") { model.resetTranscriptTimingOffset() }
                    .disabled(!model.canResetTranscriptTimingOffset)
                    .accessibilityIdentifier("resetTranscriptTimingButton")
                Spacer()
                Menu {
                    Picker("Step", selection: Binding(
                        get: { model.transcriptTimingOffsetSettings.stepSeconds },
                        set: { model.setTranscriptTimingStep($0) }
                    )) {
                        ForEach(model.transcriptTimingStepChoices, id: \.self) { step in
                            Text(model.transcriptTimingStepLabel(step)).tag(step)
                        }
                    }
                    Toggle("Show shifted line times", isOn: Binding(
                        get: { model.transcriptTimingOffsetSettings.showsShiftedTimestamps },
                        set: { model.setShowsShiftedTranscriptTimestamps($0) }
                    ))
                    Divider()
                    Button(model.applyTranscriptTimingOffsetToShowTitle) { model.applyTranscriptTimingOffsetToCurrentShow() }
                        .disabled(!model.canApplyTranscriptTimingOffsetToShow)
                    Button("Clear Timing for All Tracks") { model.clearAllTranscriptTimingOffsets() }
                        .disabled(!model.canClearAllTranscriptTimingOffsets)
                } label: {
                    Image(systemName: "timer")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Transcript timing options")
                .accessibilityLabel("Transcript timing options")
                .accessibilityIdentifier("transcriptTimingMenu")
            }
            .controlSize(.small)
            Text(model.transcriptTimingSummaryText)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("transcriptTimingSummaryText")
            if let status = model.transcriptTimingStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("transcriptTimingStatusText")
            }
            if let error = model.transcriptTimingErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("transcriptTimingErrorText")
            }
            if let warning = model.transcriptTimingRecoveryWarningText {
                HStack(spacing: 6) {
                    Text(warning)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .accessibilityIdentifier("transcriptTimingRecoveryWarningText")
                    Button("Dismiss") { model.dismissTranscriptTimingRecoveryWarning() }
                        .controlSize(.small)
                        .accessibilityIdentifier("dismissTranscriptTimingRecoveryButton")
                }
            }
        }
        .disabled(!model.canAdjustTranscriptTiming && !model.canClearAllTranscriptTimingOffsets)
    }
}
