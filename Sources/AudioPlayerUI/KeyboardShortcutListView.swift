import SwiftUI
import AudioPlayerCore

extension PlaybackShortcutBinding {
    public var keyEquivalent: KeyEquivalent {
        switch key {
        case .character(let character): return KeyEquivalent(character)
        case .space: return .space
        case .leftArrow: return .leftArrow
        case .rightArrow: return .rightArrow
        case .upArrow: return .upArrow
        case .downArrow: return .downArrow
        }
    }

    public var eventModifiers: EventModifiers {
        var result: EventModifiers = []
        if modifiers.contains(.command) { result.insert(.command) }
        if modifiers.contains(.option) { result.insert(.option) }
        if modifiers.contains(.shift) { result.insert(.shift) }
        if modifiers.contains(.control) { result.insert(.control) }
        return result
    }
}

public struct PlaybackShortcutButton: View {
    @ObservedObject private var model: PlayerViewModel
    private let action: PlaybackShortcutAction
    private let title: String

    public init(model: PlayerViewModel, action: PlaybackShortcutAction, title: String? = nil) {
        self.model = model
        self.action = action
        self.title = title ?? action.title
    }

    public var body: some View {
        if let binding = model.shortcutBinding(for: action) {
            Button(title) { model.performShortcut(action) }
                .keyboardShortcut(binding.keyEquivalent, modifiers: binding.eventModifiers)
        } else {
            Button(title) { model.performShortcut(action) }
        }
    }
}

public struct PlaybackShortcutCommands: Commands {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some Commands {
        CommandMenu("Playback") {
            ForEach(PlaybackShortcutGroup.allCases) { group in
                Section(group.title) {
                    ForEach(group.actions) { action in
                        PlaybackShortcutButton(model: model, action: action)
                    }
                }
                if group != PlaybackShortcutGroup.allCases.last {
                    Divider()
                }
            }
        }
    }
}

public struct KeyboardShortcutListView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onClose: () -> Void
    @State private var editingAction: PlaybackShortcutAction?
    @State private var message: String?

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Keyboard Shortcuts")
                    .font(.title2.bold())
                Spacer()
                Button("Reset All") {
                    model.resetAllShortcuts()
                    message = nil
                }
                .disabled(!model.hasCustomizedShortcuts)
                .accessibilityIdentifier("resetAllShortcutsButton")
                Button("Done", action: onClose)
                    .keyboardShortcut(.cancelAction)
            }
            TextField("Search shortcuts", text: $model.shortcutSearchText)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("shortcutSearchField")
            if let message {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("shortcutChangeMessage")
            }
            if model.hasNoShortcutSearchMatches {
                VStack(spacing: 8) {
                    Text("No shortcuts match \"\(model.shortcutSearchText)\"")
                        .foregroundStyle(.secondary)
                    Button("Clear Search") { model.clearShortcutSearch() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(model.visibleShortcutGroups) { group in
                        Section(group.title) {
                            ForEach(model.shortcutActions(in: group)) { action in
                                KeyboardShortcutRow(
                                    model: model,
                                    action: action,
                                    onEdit: { editingAction = action },
                                    onMessage: { message = $0 }
                                )
                            }
                        }
                    }
                }
            }
            Text("Shortcuts need Command, Option or Control. Changes are saved and used by the Playback menu.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(minWidth: 520, minHeight: 520)
        .sheet(item: $editingAction) { action in
            KeyboardShortcutEditor(model: model, action: action) { result in
                message = result
                editingAction = nil
            }
        }
    }
}

private struct KeyboardShortcutRow: View {
    @ObservedObject var model: PlayerViewModel
    let action: PlaybackShortcutAction
    let onEdit: () -> Void
    let onMessage: (String?) -> Void

    var body: some View {
        HStack {
            Text(action.title)
            if model.isShortcutCustomized(action) {
                Text("Custom")
                    .font(.caption2)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.accentColor.opacity(0.18)))
            }
            Spacer()
            Text(model.shortcutDisplayText(for: action))
                .font(.body.monospaced())
                .foregroundStyle(model.shortcutBinding(for: action) == nil ? .secondary : .primary)
                .frame(minWidth: 90, alignment: .trailing)
                .accessibilityLabel(model.shortcutBinding(for: action)?.spokenText ?? "No shortcut")
            Button("Edit", action: onEdit)
            Button("Clear") {
                onMessage(model.shortcutChangeMessage(model.clearShortcut(for: action), for: action))
            }
            .disabled(model.shortcutBinding(for: action) == nil)
            Button("Reset") {
                onMessage(model.shortcutChangeMessage(model.resetShortcut(for: action), for: action))
            }
            .disabled(!model.isShortcutCustomized(action))
        }
        .accessibilityIdentifier("shortcutRow-\(action.rawValue)")
    }
}

private struct KeyboardShortcutEditor: View {
    @ObservedObject var model: PlayerViewModel
    let action: PlaybackShortcutAction
    let onFinished: (String?) -> Void
    @State private var key: PlaybackShortcutKey
    @State private var modifiers: Set<PlaybackShortcutModifier>
    @State private var errorText: String?

    init(model: PlayerViewModel, action: PlaybackShortcutAction, onFinished: @escaping (String?) -> Void) {
        self.model = model
        self.action = action
        self.onFinished = onFinished
        let current = model.shortcutBinding(for: action) ?? PlaybackShortcutMap.defaults[action]
        _key = State(initialValue: current?.key ?? .character("k"))
        _modifiers = State(initialValue: current?.modifiers ?? [.command])
    }

    private var draft: PlaybackShortcutBinding {
        PlaybackShortcutBinding(key: key, modifiers: modifiers)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit Shortcut for \(action.title)")
                .font(.headline)
            Picker("Key", selection: $key) {
                ForEach(PlaybackShortcutKey.selectableKeys, id: \.self) { candidate in
                    Text(candidate.pickerTitle).tag(candidate)
                }
            }
            HStack {
                ForEach(PlaybackShortcutModifier.displayOrder, id: \.self) { modifier in
                    Toggle(modifier.name, isOn: Binding(
                        get: { modifiers.contains(modifier) },
                        set: { isOn in
                            if isOn { modifiers.insert(modifier) } else { modifiers.remove(modifier) }
                        }
                    ))
                    .toggleStyle(.checkbox)
                }
            }
            HStack {
                Text("New shortcut")
                Text(draft.displayText)
                    .font(.title3.monospaced())
                    .accessibilityIdentifier("shortcutDraftPreview")
            }
            if let errorText {
                Text(errorText)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("shortcutEditorError")
            }
            HStack {
                Spacer()
                Button("Cancel") { onFinished(nil) }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    let result = model.assignShortcut(draft, to: action)
                    if let message = model.shortcutChangeMessage(result, for: action) {
                        errorText = message
                    } else {
                        onFinished(nil)
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
