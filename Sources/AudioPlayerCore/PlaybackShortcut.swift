import Foundation

public enum PlaybackShortcutAction: String, CaseIterable, Codable, Identifiable, Sendable {
    case togglePlayPause
    case stop
    case skipBackward
    case skipForward
    case previousTrack
    case nextTrack
    case previousChapter
    case nextChapter
    case previousBookmark
    case nextBookmark
    case volumeUp
    case volumeDown
    case toggleMute
    case speedUp
    case speedDown
    case toggleShuffle
    case cycleRepeat
    case toggleFavorite
    case addBookmark
    case showShortcutList

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .togglePlayPause: return "Play or Pause"
        case .stop: return "Stop"
        case .skipBackward: return "Skip Backward"
        case .skipForward: return "Skip Forward"
        case .previousTrack: return "Previous Track"
        case .nextTrack: return "Next Track"
        case .previousChapter: return "Previous Chapter"
        case .nextChapter: return "Next Chapter"
        case .previousBookmark: return "Previous Bookmark"
        case .nextBookmark: return "Next Bookmark"
        case .volumeUp: return "Volume Up"
        case .volumeDown: return "Volume Down"
        case .toggleMute: return "Mute or Unmute"
        case .speedUp: return "Faster Playback"
        case .speedDown: return "Slower Playback"
        case .toggleShuffle: return "Shuffle On or Off"
        case .cycleRepeat: return "Change Repeat Mode"
        case .toggleFavorite: return "Favorite Current Track"
        case .addBookmark: return "Add Bookmark at Current Time"
        case .showShortcutList: return "Show Keyboard Shortcuts"
        }
    }

    public var group: PlaybackShortcutGroup {
        switch self {
        case .togglePlayPause, .stop, .skipBackward, .skipForward:
            return .playback
        case .previousTrack, .nextTrack, .previousChapter, .nextChapter, .previousBookmark, .nextBookmark:
            return .navigation
        case .volumeUp, .volumeDown, .toggleMute, .speedUp, .speedDown:
            return .soundAndSpeed
        case .toggleShuffle, .cycleRepeat, .toggleFavorite, .addBookmark, .showShortcutList:
            return .libraryAndView
        }
    }
}

public enum PlaybackShortcutGroup: String, CaseIterable, Identifiable, Sendable {
    case playback
    case navigation
    case soundAndSpeed
    case libraryAndView

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .playback: return "Playback"
        case .navigation: return "Navigation"
        case .soundAndSpeed: return "Sound and Speed"
        case .libraryAndView: return "Library and View"
        }
    }

    public var actions: [PlaybackShortcutAction] {
        PlaybackShortcutAction.allCases.filter { $0.group == self }
    }
}

public enum PlaybackShortcutModifier: String, CaseIterable, Codable, Sendable {
    case control
    case option
    case shift
    case command

    public var symbol: String {
        switch self {
        case .control: return "⌃"
        case .option: return "⌥"
        case .shift: return "⇧"
        case .command: return "⌘"
        }
    }

    public var name: String {
        switch self {
        case .control: return "Control"
        case .option: return "Option"
        case .shift: return "Shift"
        case .command: return "Command"
        }
    }

    public static let displayOrder: [PlaybackShortcutModifier] = [.control, .option, .shift, .command]
}

public enum PlaybackShortcutKey: Hashable, Sendable {
    case character(Character)
    case space
    case leftArrow
    case rightArrow
    case upArrow
    case downArrow

    public static let selectableCharacters: [Character] = Array("abcdefghijklmnopqrstuvwxyz0123456789[]/.,")

    public var storageValue: String {
        switch self {
        case .character(let character): return String(character)
        case .space: return "space"
        case .leftArrow: return "left"
        case .rightArrow: return "right"
        case .upArrow: return "up"
        case .downArrow: return "down"
        }
    }

    public init?(storageValue: String) {
        switch storageValue {
        case "space": self = .space
        case "left": self = .leftArrow
        case "right": self = .rightArrow
        case "up": self = .upArrow
        case "down": self = .downArrow
        default:
            let lowered = storageValue.lowercased()
            guard lowered.count == 1, let character = lowered.first,
                  Self.selectableCharacters.contains(character) else { return nil }
            self = .character(character)
        }
    }

    public var displaySymbol: String {
        switch self {
        case .character(let character): return String(character).uppercased()
        case .space: return "Space"
        case .leftArrow: return "←"
        case .rightArrow: return "→"
        case .upArrow: return "↑"
        case .downArrow: return "↓"
        }
    }

    public var pickerTitle: String {
        switch self {
        case .character(let character): return String(character).uppercased()
        case .space: return "Space"
        case .leftArrow: return "Left Arrow"
        case .rightArrow: return "Right Arrow"
        case .upArrow: return "Up Arrow"
        case .downArrow: return "Down Arrow"
        }
    }

    public static let selectableKeys: [PlaybackShortcutKey] =
        selectableCharacters.map { .character($0) } + [.space, .leftArrow, .rightArrow, .upArrow, .downArrow]
}

extension PlaybackShortcutKey: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let key = PlaybackShortcutKey(storageValue: raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "unknown shortcut key")
        }
        self = key
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(storageValue)
    }
}

public struct PlaybackShortcutBinding: Codable, Equatable, Hashable, Sendable {
    public var key: PlaybackShortcutKey
    public var modifiers: Set<PlaybackShortcutModifier>

    public init(key: PlaybackShortcutKey, modifiers: Set<PlaybackShortcutModifier>) {
        self.key = key
        self.modifiers = modifiers
    }

    public static func character(_ character: Character, _ modifiers: PlaybackShortcutModifier...) -> PlaybackShortcutBinding {
        PlaybackShortcutBinding(key: .character(character), modifiers: Set(modifiers))
    }

    public var orderedModifiers: [PlaybackShortcutModifier] {
        PlaybackShortcutModifier.displayOrder.filter { modifiers.contains($0) }
    }

    public var displayText: String {
        orderedModifiers.map(\.symbol).joined() + key.displaySymbol
    }

    public var spokenText: String {
        (orderedModifiers.map(\.name) + [key.pickerTitle]).joined(separator: " ")
    }

    public var hasNonShiftModifier: Bool {
        modifiers.contains(.command) || modifiers.contains(.option) || modifiers.contains(.control)
    }

    public var isReservedBySystem: Bool {
        guard modifiers.contains(.command) else { return false }
        let reserved: Set<PlaybackShortcutKey> = [
            .character("q"), .character("w"), .character("h"), .character("m"), .character(","),
            .character("c"), .character("v"), .character("x"), .character("a"), .character("z"),
            .character("n"), .character("o"), .character("s"), .character("p"), .character("f"),
            .character("g"), .space
        ]
        if modifiers == [.command] || modifiers == [.command, .shift] {
            return reserved.contains(key)
        }
        return false
    }

    private enum CodingKeys: String, CodingKey {
        case key
        case modifiers
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decode(PlaybackShortcutKey.self, forKey: .key)
        let rawModifiers = try container.decodeIfPresent([String].self, forKey: .modifiers) ?? []
        modifiers = Set(rawModifiers.compactMap(PlaybackShortcutModifier.init(rawValue:)))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(key, forKey: .key)
        try container.encode(orderedModifiers.map(\.rawValue), forKey: .modifiers)
    }
}

public enum PlaybackShortcutAssignment: Codable, Equatable, Hashable, Sendable {
    case bound(PlaybackShortcutBinding)
    case cleared

    private enum CodingKeys: String, CodingKey {
        case bound
        case cleared
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if container.contains(.bound) {
            self = .bound(try container.decode(PlaybackShortcutBinding.self, forKey: .bound))
        } else if try container.decodeIfPresent(Bool.self, forKey: .cleared) == true {
            self = .cleared
        } else {
            throw DecodingError.dataCorruptedError(forKey: .cleared, in: container, debugDescription: "shortcut assignment is neither bound nor cleared")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .bound(let binding):
            try container.encode(binding, forKey: .bound)
        case .cleared:
            try container.encode(true, forKey: .cleared)
        }
    }
}

public enum PlaybackShortcutChangeResult: Equatable, Sendable {
    case changed
    case unchanged
    case needsModifier
    case reservedBySystem
    case conflictsWith(PlaybackShortcutAction)
}

public enum PlaybackShortcutMap {
    public static let defaults: [PlaybackShortcutAction: PlaybackShortcutBinding] = [
        .togglePlayPause: .character("k", .command),
        .stop: .character(".", .command),
        .skipBackward: PlaybackShortcutBinding(key: .leftArrow, modifiers: [.command, .option]),
        .skipForward: PlaybackShortcutBinding(key: .rightArrow, modifiers: [.command, .option]),
        .previousTrack: PlaybackShortcutBinding(key: .leftArrow, modifiers: [.command]),
        .nextTrack: PlaybackShortcutBinding(key: .rightArrow, modifiers: [.command]),
        .previousChapter: PlaybackShortcutBinding(key: .leftArrow, modifiers: [.command, .shift]),
        .nextChapter: PlaybackShortcutBinding(key: .rightArrow, modifiers: [.command, .shift]),
        .previousBookmark: PlaybackShortcutBinding(key: .leftArrow, modifiers: [.command, .option, .shift]),
        .nextBookmark: PlaybackShortcutBinding(key: .rightArrow, modifiers: [.command, .option, .shift]),
        .volumeUp: PlaybackShortcutBinding(key: .upArrow, modifiers: [.command]),
        .volumeDown: PlaybackShortcutBinding(key: .downArrow, modifiers: [.command]),
        .toggleMute: .character("m", .command, .option),
        .speedUp: .character("]", .command),
        .speedDown: .character("[", .command),
        .toggleShuffle: .character("s", .command, .option),
        .cycleRepeat: .character("r", .command, .shift),
        .toggleFavorite: .character("d", .command, .shift),
        .addBookmark: .character("b", .command, .shift),
        .showShortcutList: .character("/", .command)
    ]

    public static func normalized(
        _ stored: [String: PlaybackShortcutAssignment]
    ) -> [PlaybackShortcutAction: PlaybackShortcutAssignment] {
        var result: [PlaybackShortcutAction: PlaybackShortcutAssignment] = [:]
        for action in PlaybackShortcutAction.allCases {
            guard let assignment = stored[action.rawValue] else { continue }
            if case .bound(let binding) = assignment {
                if binding == defaults[action] { continue }
                if !binding.hasNonShiftModifier || binding.isReservedBySystem { continue }
            }
            result[action] = assignment
        }
        var claimed = Set<PlaybackShortcutBinding>()
        for action in PlaybackShortcutAction.allCases {
            guard case .bound(let binding)? = result[action] else { continue }
            if claimed.contains(binding) {
                result[action] = nil
            } else {
                claimed.insert(binding)
            }
        }
        for action in PlaybackShortcutAction.allCases where result[action] == nil {
            guard let fallback = defaults[action] else { continue }
            if claimed.contains(fallback) {
                result[action] = .cleared
            } else {
                claimed.insert(fallback)
            }
        }
        return result
    }

    public static func binding(
        for action: PlaybackShortcutAction,
        in assignments: [PlaybackShortcutAction: PlaybackShortcutAssignment]
    ) -> PlaybackShortcutBinding? {
        switch assignments[action] {
        case .bound(let binding): return binding
        case .cleared: return nil
        case nil: return defaults[action]
        }
    }

    public static func storage(
        _ assignments: [PlaybackShortcutAction: PlaybackShortcutAssignment]
    ) -> [String: PlaybackShortcutAssignment] {
        Dictionary(uniqueKeysWithValues: assignments.map { ($0.key.rawValue, $0.value) })
    }

    public static func action(
        using binding: PlaybackShortcutBinding,
        excluding excluded: PlaybackShortcutAction?,
        in assignments: [PlaybackShortcutAction: PlaybackShortcutAssignment]
    ) -> PlaybackShortcutAction? {
        PlaybackShortcutAction.allCases.first { action in
            action != excluded && self.binding(for: action, in: assignments) == binding
        }
    }

    public static func assigning(
        _ binding: PlaybackShortcutBinding,
        to action: PlaybackShortcutAction,
        in assignments: [PlaybackShortcutAction: PlaybackShortcutAssignment]
    ) -> (result: PlaybackShortcutChangeResult, assignments: [PlaybackShortcutAction: PlaybackShortcutAssignment]) {
        guard binding.hasNonShiftModifier else { return (.needsModifier, assignments) }
        guard !binding.isReservedBySystem else { return (.reservedBySystem, assignments) }
        if self.binding(for: action, in: assignments) == binding { return (.unchanged, assignments) }
        if let other = self.action(using: binding, excluding: action, in: assignments) {
            return (.conflictsWith(other), assignments)
        }
        var updated = assignments
        updated[action] = binding == defaults[action] ? nil : .bound(binding)
        return (.changed, updated)
    }

    public static func clearing(
        _ action: PlaybackShortcutAction,
        in assignments: [PlaybackShortcutAction: PlaybackShortcutAssignment]
    ) -> (result: PlaybackShortcutChangeResult, assignments: [PlaybackShortcutAction: PlaybackShortcutAssignment]) {
        guard binding(for: action, in: assignments) != nil else { return (.unchanged, assignments) }
        var updated = assignments
        updated[action] = .cleared
        return (.changed, updated)
    }

    public static func resetting(
        _ action: PlaybackShortcutAction,
        in assignments: [PlaybackShortcutAction: PlaybackShortcutAssignment]
    ) -> (result: PlaybackShortcutChangeResult, assignments: [PlaybackShortcutAction: PlaybackShortcutAssignment]) {
        guard assignments[action] != nil else { return (.unchanged, assignments) }
        if let fallback = defaults[action],
           let other = self.action(using: fallback, excluding: action, in: assignments) {
            return (.conflictsWith(other), assignments)
        }
        var updated = assignments
        updated[action] = nil
        return (.changed, updated)
    }

    public static func matches(_ action: PlaybackShortcutAction, query: String, bindingText: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return true }
        return action.title.lowercased().contains(needle)
            || action.group.title.lowercased().contains(needle)
            || bindingText.lowercased().contains(needle)
    }
}
