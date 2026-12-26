import SwiftUI
import AudioPlayerCore

public struct CommandPaletteView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onDismiss: () -> Void

    public init(model: PlayerViewModel, onDismiss: @escaping () -> Void) {
        self.model = model
        self.onDismiss = onDismiss
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Command Palette", systemImage: "command")
                    .font(.title2.bold())
                Spacer()
                Text("\(model.visibleCommandPaletteMatches.count) matches")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Done") { onDismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Type a command, tool, episode, bookmark, chapter, or note...", text: $model.commandPaletteQuery)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        model.executeTopCommandPaletteMatch()
                    }
                    .accessibilityIdentifier("commandPaletteSearchField")
                if !model.commandPaletteQuery.isEmpty {
                    Button("Clear") {
                        model.commandPaletteQuery = ""
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    categoryButton(title: "All", category: nil)
                    ForEach(CommandPaletteCategory.allCases, id: \.self) { category in
                        categoryButton(title: category.displayName, category: category)
                    }
                }
            }

            HStack(spacing: 16) {
                Toggle(
                    "Pinned Only",
                    isOn: Binding(
                        get: { model.commandPalettePreferences.showPinnedOnly },
                        set: { model.setCommandPaletteShowPinnedOnly($0) }
                    )
                )
                Toggle(
                    "Include Library Tracks",
                    isOn: Binding(
                        get: { model.commandPalettePreferences.includeLibraryTracks },
                        set: { model.setCommandPaletteIncludeLibraryTracks($0) }
                    )
                )
                Toggle(
                    "Include Moments",
                    isOn: Binding(
                        get: { model.commandPalettePreferences.includeMoments },
                        set: { model.setCommandPaletteIncludeMoments($0) }
                    )
                )
                Spacer()
                if !model.commandPalettePreferences.recentQueries.isEmpty || !model.commandPalettePreferences.usageHistory.isEmpty {
                    Button("Clear History") {
                        model.clearCommandPaletteHistory()
                    }
                }
            }
            .font(.caption)

            if !model.commandPalettePreferences.recentQueries.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Text("Recent:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(model.commandPalettePreferences.recentQueries, id: \.self) { query in
                            Button(query) {
                                model.applyRecentCommandPaletteQuery(query)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            }

            if let errorText = model.commandPaletteErrorText {
                Text(errorText)
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if let statusText = model.commandPaletteStatusText {
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            List(model.visibleCommandPaletteMatches) { match in
                HStack(spacing: 10) {
                    Image(systemName: match.entry.symbolName)
                        .frame(width: 20)
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(match.entry.title)
                                .font(.body.weight(.medium))
                            Text(match.entry.category.displayName)
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.14))
                                .clipShape(Capsule())
                        }
                        Text(match.entry.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if match.executionCount > 0 {
                        Text("\(match.executionCount)x")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if let timestampText = match.entry.formattedTimestamp {
                        Text(timestampText)
                            .font(.caption2.monospacedDigit())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.15))
                            .foregroundStyle(Color.accentColor)
                            .clipShape(Capsule())
                    }
                    if let hint = match.entry.shortcutHint {
                        Text(hint)
                            .font(.caption2.monospaced())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    Button {
                        model.togglePinCommandPaletteEntry(entryID: match.entry.id)
                    } label: {
                        Image(systemName: match.isPinned ? "star.fill" : "star")
                            .foregroundStyle(match.isPinned ? .yellow : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help(match.isPinned ? "Unpin Command" : "Pin Command")
                    Button(match.entry.timestampSeconds != nil ? "Jump" : "Run") {
                        model.executeCommandPaletteEntry(match.entry)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(.vertical, 2)
            }
            .listStyle(.inset)

            HStack {
                let stats = model.commandPaletteStats
                Text("Total: \(stats.totalCommands) • Pinned: \(stats.pinnedCount) • Runs: \(stats.totalExecutions)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let top = stats.topEntryTitle {
                    Text("• Top: \(top)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .padding(16)
        .frame(minWidth: 640, minHeight: 520)
    }

    private func categoryButton(title: String, category: CommandPaletteCategory?) -> some View {
        let isSelected = model.commandPalettePreferences.selectedCategory == category
        return Button(title) {
            model.setCommandPaletteCategory(category)
        }
        .buttonStyle(.bordered)
        .tint(isSelected ? .accentColor : .secondary)
        .controlSize(.small)
    }
}
