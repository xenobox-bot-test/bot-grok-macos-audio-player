import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

public struct EpisodeDigestView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void

    @State private var presetName = ""

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerBar
            statsStrip

            if let errorText = model.episodeDigestErrorText {
                Text(errorText)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.1))
                    .cornerRadius(6)
            }

            if let statusText = model.episodeDigestStatusText {
                Text(statusText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    scopeAndFormatBox
                    sectionsBox
                    presetsBox
                }
                .frame(width: 280)

                previewBox
            }
        }
        .padding(18)
        .frame(minWidth: 780, minHeight: 580)
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Episode Show Notes & Digest Builder")
                    .font(.title2.bold())
                Text("Compile notes, bookmarks, chapters and links into Markdown, Plain Text or JSON")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Copy Digest") {
                _ = model.copyEpisodeDigestToClipboard()
            }
            .buttonStyle(.borderedProminent)
            Button("Export File...") {
                presentSavePanel()
            }
            .buttonStyle(.bordered)
            Button("Done") {
                onClose()
            }
            .keyboardShortcut(.cancelAction)
        }
    }

    private var statsStrip: some View {
        let out = model.episodeDigestOutput
        return HStack(spacing: 12) {
            statBadge(label: "Episodes", value: "\(out.includedEpisodeCount)")
            statBadge(label: "Notes", value: "\(out.totalNoteCount)")
            statBadge(label: "Bookmarks", value: "\(out.totalBookmarkCount)")
            statBadge(label: "Chapters", value: "\(out.totalChapterCount)")
            statBadge(label: "Links", value: "\(out.totalLinkCount)")
            statBadge(label: "Chars", value: "\(out.characterCount)")
        }
    }

    private func statBadge(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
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

    private var scopeAndFormatBox: some View {
        GroupBox("Scope & Format") {
            VStack(alignment: .leading, spacing: 8) {
                Picker(
                    "Format",
                    selection: Binding(
                        get: { model.episodeDigestPreferences.selectedFormat },
                        set: { model.setEpisodeDigestFormat($0) }
                    )
                ) {
                    ForEach(EpisodeDigestFormat.allCases) { format in
                        Text(format.displayName).tag(format)
                    }
                }

                Picker(
                    "Scope",
                    selection: Binding(
                        get: { model.episodeDigestPreferences.selectedScope },
                        set: { model.setEpisodeDigestScope($0) }
                    )
                ) {
                    ForEach(EpisodeDigestScope.allCases) { scope in
                        Text(scope.displayName).tag(scope)
                    }
                }

                if model.episodeDigestPreferences.selectedScope == .selectedShow {
                    Picker(
                        "Show",
                        selection: Binding(
                            get: { model.episodeDigestPreferences.selectedShowKey ?? "" },
                            set: { model.setEpisodeDigestSelectedShowKey($0.isEmpty ? nil : $0) }
                        )
                    ) {
                        ForEach(model.episodeDigestAvailableShows, id: \.key) { show in
                            Text(show.name).tag(show.key)
                        }
                    }
                }

                Toggle(
                    "Newest Played First",
                    isOn: Binding(
                        get: { model.episodeDigestPreferences.sortNewestFirst },
                        set: { model.setEpisodeDigestSortNewestFirst($0) }
                    )
                )
            }
            .padding(.top, 4)
        }
    }

    private var sectionsBox: some View {
        let sections = model.episodeDigestPreferences.sections
        return GroupBox("Included Sections") {
            VStack(alignment: .leading, spacing: 6) {
                sectionToggle("Metadata", value: sections.includeMetadata) { updated in
                    var next = sections
                    next.includeMetadata = updated
                    model.setEpisodeDigestSections(next)
                }
                sectionToggle("Episode Notes", value: sections.includeNotes) { updated in
                    var next = sections
                    next.includeNotes = updated
                    model.setEpisodeDigestSections(next)
                }
                sectionToggle("Bookmarks", value: sections.includeBookmarks) { updated in
                    var next = sections
                    next.includeBookmarks = updated
                    model.setEpisodeDigestSections(next)
                }
                sectionToggle("Chapters", value: sections.includeChapters) { updated in
                    var next = sections
                    next.includeChapters = updated
                    model.setEpisodeDigestSections(next)
                }
                sectionToggle("Episode Links", value: sections.includeLinks) { updated in
                    var next = sections
                    next.includeLinks = updated
                    model.setEpisodeDigestSections(next)
                }
                sectionToggle("Tags", value: sections.includeTags) { updated in
                    var next = sections
                    next.includeTags = updated
                    model.setEpisodeDigestSections(next)
                }
                sectionToggle("Timestamps", value: sections.includeTimestamps) { updated in
                    var next = sections
                    next.includeTimestamps = updated
                    model.setEpisodeDigestSections(next)
                }
            }
            .padding(.top, 4)
        }
    }

    private func sectionToggle(_ title: String, value: Bool, onChange: @escaping (Bool) -> Void) -> some View {
        Toggle(title, isOn: Binding(get: { value }, set: onChange))
    }

    private var presetsBox: some View {
        GroupBox("Saved Presets") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField("Preset name", text: $presetName)
                        .textFieldStyle(.roundedBorder)
                    Button("Save") {
                        if model.saveEpisodeDigestPreset(name: presetName) != nil {
                            presetName = ""
                        }
                    }
                    .buttonStyle(.bordered)
                }
                if model.episodeDigestPreferences.presets.isEmpty {
                    Text("No saved presets yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.episodeDigestPreferences.presets) { preset in
                        HStack {
                            Button(preset.name) {
                                _ = model.applyEpisodeDigestPreset(id: preset.id)
                            }
                            .buttonStyle(.link)
                            Spacer()
                            Button {
                                model.deleteEpisodeDigestPreset(id: preset.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.top, 4)
        }
    }

    private var previewBox: some View {
        GroupBox("Live Preview (\(model.episodeDigestOutput.format.displayName))") {
            ScrollView {
                Text(model.episodeDigestOutput.renderedText)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func presentSavePanel() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = EpisodeDigestBuilder.suggestedFileName(
            scope: model.episodeDigestPreferences.selectedScope,
            format: model.episodeDigestPreferences.selectedFormat
        )
        switch model.episodeDigestPreferences.selectedFormat {
        case .markdown:
            panel.allowedContentTypes = [.plainText]
        case .plainText:
            panel.allowedContentTypes = [.plainText]
        case .json:
            panel.allowedContentTypes = [.json]
        }
        if panel.runModal() == .OK, let url = panel.url {
            _ = model.exportEpisodeDigest(to: url)
        }
    }
}
