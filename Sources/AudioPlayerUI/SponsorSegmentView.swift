import SwiftUI
import AudioPlayerCore

public struct SponsorSegmentView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void

    @State private var startText = ""
    @State private var endText = ""
    @State private var selectedCategory: SponsorSegmentCategory = .sponsor
    @State private var labelText = ""
    @State private var newKeywordText = ""

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerBar
            summaryStrip

            if let errorText = model.sponsorSkipErrorText {
                Text(errorText)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.1))
                    .cornerRadius(6)
            }

            if let statusText = model.sponsorSkipStatusText {
                Text(statusText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            if let lastSkipped = model.lastAutoSkippedSponsorSegment {
                HStack {
                    Text("Auto-skipped \(lastSkipped.displayTitle) (\(SponsorSegmentEngine.formatTimestamp(lastSkipped.startTime)) - \(SponsorSegmentEngine.formatTimestamp(lastSkipped.endTime)))")
                        .font(.callout)
                    Spacer()
                    Button("Undo Skip") {
                        model.undoLastSponsorAutoSkip()
                    }
                    .buttonStyle(.bordered)
                }
                .padding(8)
                .background(Color.accentColor.opacity(0.1))
                .cornerRadius(6)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    categoryControls
                    addSegmentBox
                    segmentsListBox
                    keywordBox
                }
            }
        }
        .padding(18)
        .frame(minWidth: 660, minHeight: 540)
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Sponsor & Ad Auto-Skipper")
                    .font(.title2.bold())
                if let track = model.currentTrack {
                    Text(model.displayTitle(for: track))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text("No episode currently loaded")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Toggle(
                "Auto-Skip",
                isOn: Binding(
                    get: { model.sponsorSkipPreferences.isAutoSkipEnabled },
                    set: { model.setSponsorAutoSkipEnabled($0) }
                )
            )
            .toggleStyle(.switch)
            Button("Copy Markdown") {
                model.copySponsorSegmentsMarkdown()
            }
            Button("Done") {
                onClose()
            }
            .keyboardShortcut(.cancelAction)
        }
    }

    private var summaryStrip: some View {
        let summary = model.sponsorSkipSummary
        return HStack(spacing: 16) {
            metricTile(title: "Episode Segments", value: "\(summary.trackActiveSegmentCount)/\(summary.trackSegmentCount)")
            metricTile(title: "Episode Saved", value: SponsorSegmentEngine.formatTimestamp(summary.trackSkippableSeconds))
            metricTile(title: "Effective Length", value: SponsorSegmentEngine.formatTimestamp(model.currentTrackEffectiveDuration))
            metricTile(title: "Lifetime Saved", value: "\(SponsorSegmentEngine.formatTimestamp(summary.lifetimeSkippedSeconds)) (\(summary.lifetimeSkipCount))")
        }
    }

    private func metricTile(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline.monospacedDigit())
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private var categoryControls: some View {
        GroupBox("Auto-Skip Categories") {
            HStack(spacing: 8) {
                ForEach(SponsorSegmentCategory.allCases) { category in
                    let isOn = model.sponsorSkipPreferences.enabledCategories.contains(category)
                    Button {
                        model.toggleSponsorCategory(category)
                    } label: {
                        Label(category.displayName, systemImage: category.systemImage)
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .tint(isOn ? .accentColor : .secondary)
                }
            }
            .padding(.top, 4)
        }
    }

    private var addSegmentBox: some View {
        GroupBox("Add Segment for Current Episode") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    TextField("Start (e.g. 1:30)", text: $startText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 110)
                    Button("Now") {
                        startText = SponsorSegmentEngine.formatTimestamp(model.currentTime)
                    }
                    .buttonStyle(.bordered)
                    TextField("End (e.g. 2:45)", text: $endText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 110)
                    Button("Now") {
                        endText = SponsorSegmentEngine.formatTimestamp(model.currentTime)
                    }
                    .buttonStyle(.bordered)
                    Picker("Category", selection: $selectedCategory) {
                        ForEach(SponsorSegmentCategory.allCases) { category in
                            Text(category.displayName).tag(category)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 110)
                    TextField("Optional label", text: $labelText)
                        .textFieldStyle(.roundedBorder)
                }
                HStack {
                    Button("Add Segment") {
                        if model.addSponsorSegmentForCurrentTrack(
                            startText: startText,
                            endText: endText,
                            category: selectedCategory,
                            label: labelText
                        ) != nil {
                            startText = ""
                            endText = ""
                            labelText = ""
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.currentTrack == nil)

                    Button("Detect from Chapters") {
                        model.detectSponsorSegmentsFromCurrentTrackChapters()
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.currentTrack == nil)

                    Spacer()

                    Button("Test Skip at Current Time") {
                        _ = model.evaluateSponsorAutoSkip()
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.currentTrack == nil)
                }
            }
            .padding(.top, 4)
        }
    }

    private var segmentsListBox: some View {
        GroupBox("Episode Segments") {
            let items = model.currentTrackSponsorSegments
            if items.isEmpty {
                Text("No segments for the current episode yet.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 6) {
                    ForEach(items) { segment in
                        HStack(spacing: 10) {
                            Toggle(
                                "",
                                isOn: Binding(
                                    get: { segment.isEnabled },
                                    set: { _ in model.toggleSponsorSegmentEnabled(id: segment.id) }
                                )
                            )
                            .labelsHidden()
                            VStack(alignment: .leading, spacing: 2) {
                                Text(segment.displayTitle)
                                    .font(.body.weight(.medium))
                                Text("\(SponsorSegmentEngine.formatTimestamp(segment.startTime)) - \(SponsorSegmentEngine.formatTimestamp(segment.endTime)) (\(segment.category.displayName), \(SponsorSegmentEngine.formatTimestamp(segment.duration)))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Jump") {
                                model.jumpToSponsorSegment(id: segment.id)
                            }
                            .buttonStyle(.bordered)
                            Button(role: .destructive) {
                                model.deleteSponsorSegment(id: segment.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(.vertical, 2)
                        Divider()
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    private var keywordBox: some View {
        GroupBox("Chapter Auto-Detection Keywords") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField("Add keyword (e.g. mid-roll)", text: $newKeywordText)
                        .textFieldStyle(.roundedBorder)
                    Button("Add") {
                        if model.addSponsorChapterKeyword(newKeywordText) {
                            newKeywordText = ""
                        }
                    }
                    .buttonStyle(.bordered)
                }
                HStack(spacing: 6) {
                    ForEach(model.sponsorSkipPreferences.chapterTitleKeywords, id: \.self) { keyword in
                        HStack(spacing: 4) {
                            Text(keyword)
                                .font(.caption)
                            Button {
                                model.removeSponsorChapterKeyword(keyword)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption2)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.secondary.opacity(0.12))
                        .cornerRadius(12)
                    }
                }
            }
            .padding(.top, 4)
        }
    }
}
