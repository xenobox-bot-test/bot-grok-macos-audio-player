import SwiftUI
import AudioPlayerCore

public struct HighlightReelStudioView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void

    @State private var newReelTitle = ""
    @State private var newReelSubtitle = ""
    @State private var newReelCategory: HighlightReelCategory = .insights
    @State private var quoteInput = ""
    @State private var speakerInput = ""
    @State private var labelInput = ""
    @State private var startSecondsText = "0"
    @State private var endSecondsText = "30"
    @State private var selectedTrackID: UUID?
    @State private var importJSONText = ""
    @State private var isImportExpanded = false

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerBar
            bannerArea
            HStack(alignment: .top, spacing: 14) {
                reelListColumn
                    .frame(width: 240)
                Divider()
                reelDetailColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(16)
        .frame(minWidth: 780, minHeight: 540)
        .onAppear {
            if selectedTrackID == nil {
                selectedTrackID = model.currentTrack?.id ?? model.library.first?.id
            }
        }
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Highlight Reel Studio")
                    .font(.title2.bold())
                let stats = model.highlightReelSummary
                Text("\(stats.reelCount) reel(s) · \(stats.segmentCount) segment(s) · \(HighlightReelEngine.formatTimestamp(stats.totalDuration))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(isImportExpanded ? "Hide JSON Import" : "Import JSON") {
                isImportExpanded.toggle()
            }
            Button("Done", action: onClose)
                .keyboardShortcut(.cancelAction)
        }
    }

    @ViewBuilder
    private var bannerArea: some View {
        if let errorText = model.highlightReelErrorText {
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
        if let statusText = model.highlightReelStatusText {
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
                Text("Paste Highlight Reel JSON")
                    .font(.caption.bold())
                TextEditor(text: $importJSONText)
                    .font(.system(.caption, design: .monospaced))
                    .frame(height: 76)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
                HStack {
                    Spacer()
                    Button("Import Reel") {
                        if model.importHighlightReelJSON(importJSONText) != nil {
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

    private var reelListColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text("New Highlight Reel")
                    .font(.headline)
                TextField("Reel title", text: $newReelTitle)
                    .textFieldStyle(.roundedBorder)
                TextField("Subtitle (optional)", text: $newReelSubtitle)
                    .textFieldStyle(.roundedBorder)
                Picker("Category", selection: $newReelCategory) {
                    ForEach(HighlightReelCategory.allCases) { category in
                        Label(category.displayName, systemImage: category.symbolName).tag(category)
                    }
                }
                Button("Create Reel") {
                    if model.createHighlightReel(
                        title: newReelTitle,
                        subtitle: newReelSubtitle,
                        category: newReelCategory
                    ) != nil {
                        newReelTitle = ""
                        newReelSubtitle = ""
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            Divider()
            if model.highlightReelPreferences.reels.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "scissors")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("No highlight reels yet.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.highlightReelPreferences.reels) { reel in
                    let isSelected = model.selectedHighlightReel?.id == reel.id
                    Button {
                        model.selectHighlightReel(reel.id)
                    } label: {
                        HStack {
                            Image(systemName: reel.category.symbolName)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(reel.title)
                                    .font(.callout.weight(isSelected ? .semibold : .regular))
                                    .lineLimit(1)
                                Text("\(reel.segments.count) clip(s) · \(HighlightReelEngine.formatTimestamp(reel.totalDuration))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 3)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(isSelected ? Color.accentColor.opacity(0.15) : Color.clear)
                }
                .listStyle(.inset)
            }
        }
    }

    @ViewBuilder
    private var reelDetailColumn: some View {
        if let reel = model.selectedHighlightReel {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reel.title)
                            .font(.title3.bold())
                        Text("\(reel.category.displayName) · \(reel.uniqueTrackCount) episode(s) · \(HighlightReelEngine.formatTimestamp(reel.totalDuration))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Queue Episodes") { _ = model.queueHighlightReelTracks(reelID: reel.id) }
                    Button("Copy MD") { _ = model.copyHighlightReelMarkdown(reelID: reel.id) }
                    Button("Copy JSON") { _ = model.copyHighlightReelJSON(reelID: reel.id) }
                    Button("Duplicate") { _ = model.duplicateHighlightReel(id: reel.id) }
                    Button(role: .destructive) { _ = model.deleteHighlightReel(id: reel.id) } label: {
                        Image(systemName: "trash")
                    }
                }
                addSegmentSection(for: reel)
                Divider()
                if reel.segments.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "waveform.badge.plus")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("Capture a moment from the current track or add a timestamped range above.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(Array(reel.segments.enumerated()), id: \.element.id) { index, segment in
                            HStack(alignment: .top, spacing: 8) {
                                Text("#\(index + 1)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 26, alignment: .leading)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(segment.trackTitle)
                                        .font(.callout.bold())
                                    Text("\(segment.formattedRange)\(segment.speakerName.isEmpty ? "" : " · \(segment.speakerName)")\(segment.label.isEmpty ? "" : " · \(segment.label)")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if !segment.quoteText.isEmpty {
                                        Text("\"\(segment.quoteText)\"")
                                            .font(.caption)
                                            .italic()
                                    }
                                }
                                Spacer()
                                Button { _ = model.playHighlightSegment(segment) } label: {
                                    Image(systemName: "play.fill")
                                }
                                .help("Play from segment start")
                                Button { _ = model.moveHighlightSegment(segmentID: segment.id, inReelID: reel.id, direction: -1) } label: {
                                    Image(systemName: "arrow.up")
                                }
                                .disabled(index == 0)
                                Button { _ = model.moveHighlightSegment(segmentID: segment.id, inReelID: reel.id, direction: 1) } label: {
                                    Image(systemName: "arrow.down")
                                }
                                .disabled(index == reel.segments.count - 1)
                                Button(role: .destructive) {
                                    _ = model.removeHighlightSegment(segmentID: segment.id, fromReelID: reel.id)
                                } label: {
                                    Image(systemName: "xmark.circle")
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                    .listStyle(.inset)
                }
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "sparkles.rectangle.stack")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("Create or select a highlight reel to curate timestamped clips across episodes.")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func addSegmentSection(for reel: HighlightReel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button("Capture Current Position") {
                    if model.captureCurrentTrackHighlight(
                        toReelID: reel.id,
                        quoteText: quoteInput,
                        speakerName: speakerInput,
                        label: labelInput
                    ) != nil {
                        quoteInput = ""
                        speakerInput = ""
                        labelInput = ""
                    }
                }
                .disabled(model.currentTrack == nil)
                Button("Import Bookmarks") {
                    _ = model.importBookmarksIntoHighlightReel(reelID: reel.id)
                }
                .disabled(model.bookmarkStore.bookmarks.isEmpty)
                Spacer()
            }
            HStack(spacing: 8) {
                Picker("Episode", selection: $selectedTrackID) {
                    ForEach(model.library) { track in
                        Text(model.displayTitle(for: track)).tag(Optional(track.id))
                    }
                }
                .frame(maxWidth: 220)
                TextField("Start (s)", text: $startSecondsText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 72)
                TextField("End (s)", text: $endSecondsText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 72)
                TextField("Speaker", text: $speakerInput)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
            }
            HStack(spacing: 8) {
                TextField("Quote or takeaway note", text: $quoteInput)
                    .textFieldStyle(.roundedBorder)
                TextField("Label", text: $labelInput)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                Button("Add Segment") {
                    guard let trackID = selectedTrackID,
                          let start = Double(startSecondsText),
                          let end = Double(endSecondsText) else {
                        model.highlightReelErrorText = HighlightReelError.invalidTimeRange.localizedDescription
                        return
                    }
                    if model.addHighlightSegment(
                        toReelID: reel.id,
                        trackID: trackID,
                        startTime: start,
                        endTime: end,
                        quoteText: quoteInput,
                        speakerName: speakerInput,
                        label: labelInput
                    ) != nil {
                        quoteInput = ""
                        speakerInput = ""
                        labelInput = ""
                    }
                }
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}
