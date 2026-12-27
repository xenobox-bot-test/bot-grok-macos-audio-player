import SwiftUI
import AudioPlayerCore

public struct ToolLauncherSheetView: View {
    @ObservedObject private var launcher: ToolLauncherModel
    @FocusState private var searchFocused: Bool

    public init(model: PlayerViewModel) {
        self.launcher = model.toolLauncher
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let error = launcher.errorText {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundColor(.red)
                    Spacer()
                    if launcher.loadFailed {
                        Button("Retry") { launcher.reload() }
                    } else {
                        Button("Dismiss") { launcher.dismissError() }
                    }
                }
            }
            searchField
            filters
            if launcher.query.isEmpty && launcher.category == nil && !launcher.pinnedOnly && !launcher.saved.recentTools.isEmpty {
                recentTools
            }
            Divider()
            results
            Divider()
            footer
        }
        .padding(16)
        .frame(minWidth: 620, idealWidth: 680, minHeight: 460, idealHeight: 560)
        .onAppear { searchFocused = true }
    }

    private var header: some View {
        HStack {
            Label("Find Tools", systemImage: "square.grid.2x2")
                .font(.title2.bold())
            Spacer()
            Text("\(launcher.visibleEntries.count) tools")
                .font(.caption)
                .foregroundColor(.secondary)
            Button("Close") { launcher.cancel() }
                .keyboardShortcut(.cancelAction)
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(.secondary)
            TextField("Search tools by name, category, or keyword", text: $launcher.query)
                .textFieldStyle(.roundedBorder)
                .focused($searchFocused)
                .onSubmit { launcher.launchSelected() }
                .accessibilityIdentifier("toolLauncherSearchField")
            if !launcher.query.isEmpty {
                Button("Clear") {
                    launcher.query = ""
                    searchFocused = true
                }
            }
        }
    }

    private var filters: some View {
        HStack {
            Picker("Category", selection: $launcher.category) {
                Text("All Categories").tag(ToolLauncherCategory?.none)
                ForEach(ToolLauncherCategory.allCases) { category in
                    Text(category.title).tag(Optional(category))
                }
            }
            .frame(maxWidth: 280)
            .accessibilityIdentifier("toolLauncherCategoryPicker")
            Toggle("Pinned Only", isOn: $launcher.pinnedOnly)
                .toggleStyle(.checkbox)
            Spacer()
            Button("Reset Filters") {
                launcher.resetFilters()
                searchFocused = true
            }
            .disabled(launcher.query.isEmpty && launcher.category == nil && !launcher.pinnedOnly)
        }
    }

    private var recentTools: some View {
        HStack(spacing: 8) {
            Text("Recent")
                .font(.caption.bold())
                .foregroundColor(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(launcher.saved.recentTools) { tool in
                        Button {
                            launcher.requestLaunch(tool)
                        } label: {
                            Label(tool.entry.title, systemImage: tool.entry.systemImage)
                        }
                        .controlSize(.small)
                        .disabled(launcher.availabilityMessage(for: tool) != nil)
                    }
                }
            }
            Button("Clear Recent") { launcher.clearRecent() }
                .controlSize(.small)
                .disabled(launcher.loadFailed)
        }
    }

    private var results: some View {
        let entries = launcher.visibleEntries
        return ScrollViewReader { proxy in
            ScrollView {
                if entries.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text(launcher.pinnedOnly && launcher.saved.pinned.isEmpty ? "No pinned tools yet" : "No matching tools")
                            .font(.headline)
                        Text(launcher.pinnedOnly && launcher.saved.pinned.isEmpty
                             ? "Pin a tool to keep it at the top of the launcher and in the main player."
                             : "Try another search or reset the filters.")
                            .foregroundColor(.secondary)
                        Button("Show All Tools") {
                            launcher.resetFilters()
                            searchFocused = true
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                } else {
                    LazyVStack(spacing: 4) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            row(entry, index: index)
                                .id(entry.tool)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: launcher.selectedTool) { tool in
                if let tool {
                    proxy.scrollTo(tool)
                }
            }
        }
    }

    private func row(_ entry: ToolLauncherEntry, index: Int) -> some View {
        let selected = launcher.selectedTool == entry.tool
        let pinned = launcher.saved.isPinned(entry.tool)
        let unavailable = launcher.availabilityMessage(for: entry.tool)
        return HStack(spacing: 8) {
            Button {
                launcher.requestLaunch(entry.tool)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: entry.systemImage)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.title)
                            .font(.body.weight(selected ? .semibold : .regular))
                        Text(unavailable ?? entry.category.title)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    if index < 5 {
                        Text("⌘\(index + 1)")
                            .font(.caption.monospaced())
                            .foregroundColor(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(unavailable != nil)
            .accessibilityIdentifier("toolLauncherOpen-\(entry.tool.rawValue)")

            Button {
                launcher.togglePin(entry.tool)
            } label: {
                Image(systemName: pinned ? "pin.fill" : "pin")
            }
            .buttonStyle(.borderless)
            .disabled(launcher.loadFailed)
            .help(pinned ? "Unpin \(entry.title)" : "Pin \(entry.title)")
            .accessibilityLabel(pinned ? "Unpin \(entry.title)" : "Pin \(entry.title)")
            .accessibilityIdentifier("toolLauncherPin-\(entry.tool.rawValue)")
        }
        .padding(8)
        .background(selected ? Color.accentColor.opacity(0.15) : Color.clear)
        .cornerRadius(6)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button {
                launcher.moveSelection(by: -1)
            } label: {
                Image(systemName: "arrow.up")
            }
            .keyboardShortcut(.upArrow, modifiers: [])
            .help("Previous Tool")
            .accessibilityLabel("Previous Tool")
            .disabled(launcher.visibleEntries.isEmpty)

            Button {
                launcher.moveSelection(by: 1)
            } label: {
                Image(systemName: "arrow.down")
            }
            .keyboardShortcut(.downArrow, modifiers: [])
            .help("Next Tool")
            .accessibilityLabel("Next Tool")
            .disabled(launcher.visibleEntries.isEmpty)

            Button(selectedIsPinned ? "Unpin Selected" : "Pin Selected") {
                launcher.togglePinSelected()
            }
            .keyboardShortcut("d", modifiers: .command)
            .disabled(launcher.selectedEntry == nil || launcher.loadFailed)

            Spacer()

            Button("Open") {
                launcher.launchSelected()
            }
            .buttonStyle(.borderedProminent)
            .disabled(launcher.selectedEntry == nil || selectedUnavailable)
        }
        .background {
            HStack {
                ForEach(0..<5, id: \.self) { index in
                    Button("Open Tool \(index + 1)") {
                        launcher.launchVisible(at: index)
                    }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
                }
            }
            .hidden()
            .accessibilityHidden(true)
        }
    }

    private var selectedIsPinned: Bool {
        guard let tool = launcher.selectedEntry?.tool else { return false }
        return launcher.saved.isPinned(tool)
    }

    private var selectedUnavailable: Bool {
        guard let tool = launcher.selectedEntry?.tool else { return true }
        return launcher.availabilityMessage(for: tool) != nil
    }
}

struct ToolLauncherPresenter: ViewModifier {
    let player: PlayerViewModel
    @ObservedObject var launcher: ToolLauncherModel
    let open: (ToolLauncherTool) -> Void

    func body(content: Content) -> some View {
        content.sheet(
            isPresented: Binding(
                get: { launcher.isPresented },
                set: { presented in
                    if !presented && launcher.isPresented {
                        launcher.cancel()
                    }
                }
            ),
            onDismiss: {
                if let tool = launcher.takePendingLaunch() {
                    open(tool)
                }
            }
        ) {
            ToolLauncherSheetView(model: player)
        }
    }
}

struct ToolLauncherQuickAccessBar: View {
    let player: PlayerViewModel
    @ObservedObject var launcher: ToolLauncherModel
    let open: (ToolLauncherTool) -> Void

    private var recentUnpinned: [ToolLauncherTool] {
        Array(launcher.saved.recentTools.filter { !launcher.saved.isPinned($0) }.prefix(3))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    player.presentToolLauncher()
                } label: {
                    Label("Find Tools", systemImage: "magnifyingglass")
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])
                .help("Search, pin, and open tools (Command-Shift-K)")
                .accessibilityIdentifier("toolLauncherButton")

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(launcher.saved.pinnedTools) { tool in
                            quickButton(tool, pinned: true)
                        }
                        if !launcher.saved.pinnedTools.isEmpty && !recentUnpinned.isEmpty {
                            Divider().frame(height: 16)
                        }
                        ForEach(recentUnpinned) { tool in
                            quickButton(tool, pinned: false)
                        }
                        if launcher.saved.pinnedTools.isEmpty && recentUnpinned.isEmpty {
                            Text("Pin your favorite tools to open them here")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                Group {
                    ChapterNotebookLauncherButton(player: player)
                    ChapterInsightsLauncherButton(player: player)
                    ChapterArchiveLauncherButton(player: player)
                    ChapterAudioProfileLauncherButton(player: player)
                    SmartChapterPlaylistLauncherButton(player: player)
                    ListeningRoutineLauncherButton(player: player)
                    ChapterTimelineEditorLauncherButton(player: player)
                    LoopPracticeLauncherButton(player: player)
                }
                Group {
                    Group {
                        LibraryBackupLauncherButton(player: player)
                        AudioSnippetStudioLauncherButton(player: player)
                        PodcastKnowledgeSearchLauncherButton(player: player)
                        CueAlbumLauncherButton(player: player)
                        PLSPlaylistLauncherButton(player: player)
                        RecordingComparisonLauncherButton(player: player)
                    }
                    Group {
                        BranchingAudioStoryLauncherButton(player: player)
                        SoundboardLauncherButton(player: player)
                        ListeningTournamentLauncherButton(player: player)
                        ListeningClubLauncherButton(player: player)
                        AudioCourseLauncherButton(player: player)
                        MultipartAudiobookLauncherButton(player: player)
                    }
                    Group {
                        AudacityLabelsLauncherButton(player: player)
                        PodcastErrataLauncherButton(player: player)
                        ContentWarningsLauncherButton(player: player)
                        BilingualSubtitlesLauncherButton(player: player)
                        AudioIntervalLauncherButton(player: player)
                    }
                }
            }
            .controlSize(.small)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            Divider()
        }
        .background(.bar)
    }

    private func quickButton(_ tool: ToolLauncherTool, pinned: Bool) -> some View {
        Button {
            player.toolLauncher.unavailableReason = { [weak player] candidate in
                player?.toolLauncherAvailabilityMessage(for: candidate)
            }
            if launcher.prepareDirectLaunch(tool) {
                open(tool)
            }
        } label: {
            Label(tool.entry.title, systemImage: pinned ? "pin.fill" : "clock")
        }
        .disabled(player.toolLauncherAvailabilityMessage(for: tool) != nil)
        .help(player.toolLauncherAvailabilityMessage(for: tool) ?? "Open \(tool.entry.title)")
        .contextMenu {
            Button(pinned ? "Unpin" : "Pin") {
                launcher.togglePin(tool)
            }
            .disabled(launcher.loadFailed)
        }
    }
}
