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
                Button {
                    model.moveCommandPaletteSelection(delta: -1)
                } label: {
                    Image(systemName: "arrow.up")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .keyboardShortcut(.upArrow, modifiers: [])
                .help("Previous Match")
                Button {
                    model.moveCommandPaletteSelection(delta: 1)
                } label: {
                    Image(systemName: "arrow.down")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .keyboardShortcut(.downArrow, modifiers: [])
                .help("Next Match")
                Button(model.commandPaletteAuditionReturnPoint != nil ? "Return" : "Done") {
                    if model.commandPaletteAuditionReturnPoint != nil {
                        model.handleCommandPaletteEscape()
                    } else {
                        onDismiss()
                    }
                }
                .keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Type a command, tool, episode, bookmark, chapter, or note...", text: $model.commandPaletteQuery)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        model.executeSelectedCommandPaletteEntry()
                    }
                    .onChange(of: model.commandPaletteQuery) { _ in
                        model.reconcileCommandPaletteSelection()
                    }
                    .accessibilityIdentifier("commandPaletteSearchField")
                if !model.commandPaletteQuery.isEmpty {
                    Button("Clear") {
                        model.commandPaletteQuery = ""
                        model.reconcileCommandPaletteSelection()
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

            HStack(alignment: .top, spacing: 12) {
                List(model.visibleCommandPaletteMatches) { match in
                    let isSelected = model.selectedCommandPaletteMatch?.id == match.id
                    HStack(spacing: 10) {
                        Image(systemName: match.entry.symbolName)
                            .frame(width: 20)
                            .foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(match.entry.title)
                                    .font(.body.weight(isSelected ? .semibold : .medium))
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
                                .lineLimit(1)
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
                            model.selectCommandPaletteEntry(id: match.id)
                            model.executeCommandPaletteEntry(match.entry)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(isSelected ? Color.accentColor.opacity(0.45) : Color.clear, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        model.selectCommandPaletteEntry(id: match.id)
                    }
                }
                .listStyle(.inset)

                previewInspectorPanel
                    .frame(width: 248)
            }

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
                Text("↑↓ Navigate • Return Run • Esc Return/Close")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(minWidth: 780, minHeight: 540)
        .onAppear {
            model.reconcileCommandPaletteSelection()
        }
    }

    @ViewBuilder
    private var previewInspectorPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let context = model.selectedCommandPalettePreviewContext {
                HStack(spacing: 8) {
                    Image(systemName: context.symbolName)
                        .foregroundStyle(Color.accentColor)
                    Text(context.kind.displayName)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.14))
                        .foregroundStyle(Color.accentColor)
                        .clipShape(Capsule())
                    Spacer()
                    if context.isPinned {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                    }
                }

                Text(context.title)
                    .font(.headline)
                    .lineLimit(2)

                if let episodeTitle = context.episodeTitle {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(episodeTitle)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(2)
                        if let showOrArtist = context.episodeShowOrArtist {
                            Text(showOrArtist)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                } else {
                    Text(context.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let timestampText = context.formattedTimestamp {
                    VStack(alignment: .leading, spacing: 4) {
                        if let progress = context.progressRatio {
                            ProgressView(value: progress)
                                .tint(Color.accentColor)
                        }
                        HStack {
                            Text(timestampText)
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                            Spacer()
                            if let remaining = context.formattedRemainingTime {
                                Text("-\(remaining)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            } else if let duration = context.formattedDuration {
                                Text(duration)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } else if let duration = context.formattedDuration {
                    Text("Duration: \(duration)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if let chapterTitle = context.surroundingChapterTitle {
                    Label(chapterTitle, systemImage: "list.bullet.indent")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                if let detail = context.detailText, !detail.isEmpty {
                    Divider()
                    ScrollView {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 120)
                }

                if !context.tags.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(context.tags, id: \.self) { tag in
                                Text("#\(tag)")
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.secondary.opacity(0.14))
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }

                Spacer()

                HStack {
                    Text(context.categoryName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if context.executionCount > 0 {
                        Text("Used \(context.executionCount)x")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if let hint = context.shortcutHint {
                        Text(hint)
                            .font(.caption2.monospaced())
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }

                if let returnPoint = model.commandPaletteAuditionReturnPoint {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 4) {
                            Image(systemName: "waveform")
                                .font(.caption)
                                .foregroundStyle(Color.accentColor)
                            if let activeWindow = model.activeCommandPaletteAuditionWindow {
                                Text("Auditioning \(activeWindow.formattedRange)")
                                    .font(.caption.monospacedDigit().weight(.medium))
                            } else {
                                Text("Audition Active")
                                    .font(.caption.weight(.medium))
                            }
                        }
                        if let activeWindow = model.activeCommandPaletteAuditionWindow {
                            ProgressView(value: activeWindow.progress(at: model.currentTime))
                                .progressViewStyle(.linear)
                        }
                        HStack(spacing: 6) {
                            Button("Return to \(returnPoint.formattedPosition)") {
                                model.restoreCommandPaletteAuditionReturnPoint()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button("Stay Here") {
                                model.keepListeningAtCommandPaletteAuditionPosition()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.accentColor.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }

                if let auditionWindow = model.selectedCommandPaletteAuditionWindow {
                    let isAuditioningSelected = model.activeCommandPaletteAuditionWindow == auditionWindow
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Button {
                                model.toggleSelectedCommandPaletteAudition()
                            } label: {
                                Label(
                                    isAuditioningSelected
                                        ? "Stop Audition"
                                        : "Audition 15s (\(auditionWindow.formattedRange))",
                                    systemImage: isAuditioningSelected ? "stop.fill" : "waveform"
                                )
                                .lineLimit(1)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button {
                                model.queueSelectedCommandPaletteEntryNext()
                            } label: {
                                Label("Play Next", systemImage: "text.insert")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(!model.canQueueSelectedCommandPaletteEntryNext)
                        }

                        Picker(
                            "Audition End",
                            selection: Binding(
                                get: { model.commandPalettePreferences.auditionEndBehavior },
                                set: { model.setCommandPaletteAuditionEndBehavior($0) }
                            )
                        ) {
                            ForEach(CommandPaletteAuditionEndBehavior.allCases, id: \.self) { behavior in
                                Text(behavior.displayName).tag(behavior)
                            }
                        }
                        .pickerStyle(.menu)
                        .controlSize(.small)
                    }
                }

                Button(context.primaryActionLabel) {
                    model.executeSelectedCommandPaletteEntry()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: [])
                .frame(maxWidth: .infinity)
            } else {
                Spacer()
                Text("No matching command")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                Spacer()
            }
        }
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 8))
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
