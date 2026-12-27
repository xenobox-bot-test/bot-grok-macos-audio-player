import Combine
import Foundation
import AudioPlayerCore

public enum PodcastCookbookExportFormat: String, CaseIterable, Identifiable {
    case markdown
    case shopping
    case backup

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .markdown: return "Recipes as Markdown"
        case .shopping: return "Shopping List"
        case .backup: return "JSON Backup"
        }
    }
    public var fileExtension: String {
        self == .backup ? "json" : "md"
    }
}

@MainActor
public final class PodcastCookbookModel: ObservableObject {
    @Published public private(set) var saved = PodcastCookbookState()
    @Published public var filter = PodcastRecipeFilter()
    @Published public var draft: PodcastRecipe?
    @Published public var ingredientText = ""
    @Published public var stepsText = ""
    @Published public private(set) var selectedID: UUID?
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var undoStack: [PodcastCookbookState] = []
    @Published public private(set) var cookingRecipeID: UUID?
    @Published public private(set) var cookingStep = 0

    private var store: StudyFileStore<PodcastCookbookState>?
    private weak var player: PlayerViewModel?

    public init() {}

    public var now: Date { player?.currentDate() ?? Date() }
    public var tracks: [AudioTrack] { player?.portableToolTracks ?? [] }
    public var visible: [PodcastRecipe] { saved.filtered(filter) }
    public var selected: PodcastRecipe? { saved.items.first { $0.id == selectedID } }

    public func attach(_ store: StudyFileStore<PodcastCookbookState>) {
        self.store = store
        draft = nil
        selectedID = nil
        reload()
    }

    public func open(player: PlayerViewModel) {
        self.player = player
    }

    public func reload() {
        guard let store else { return }
        do {
            saved = try store.load() ?? PodcastCookbookState()
            loadFailed = false
            errorText = nil
            undoStack = []
            endCooking()
            repairSelection()
        } catch {
            loadFailed = true
            errorText = "Could not read the saved cookbook: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let value: PodcastCookbookState
            do {
                value = try store.load() ?? PodcastCookbookState()
            } catch is DecodingError {
                value = PodcastCookbookState()
            } catch is PodcastCookbookError {
                value = PodcastCookbookState()
            } catch is PodcastGlossaryError {
                value = PodcastCookbookState()
            }
            try store.save(value)
            saved = value
            loadFailed = false
            errorText = nil
            undoStack = []
            endCooking()
            repairSelection()
            statusText = "Cookbook recovered"
            return true
        } catch {
            errorText = "Could not recover the cookbook: \(error.localizedDescription)"
            return false
        }
    }

    private func repairSelection() {
        if !saved.items.contains(where: { $0.id == selectedID }) {
            selectedID = saved.items.first?.id
        }
        if let cookingRecipeID {
            guard let recipe = saved.items.first(where: { $0.id == cookingRecipeID }), !recipe.steps.isEmpty else {
                endCooking()
                return
            }
            cookingStep = min(cookingStep, recipe.steps.count - 1)
        }
    }

    @discardableResult
    public func change(_ message: String, savingDraft: Bool = false, _ body: (inout PodcastCookbookState) throws -> Void) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved cookbook before making changes"
            return false
        }
        guard draft == nil || savingDraft else {
            errorText = "Save or cancel the recipe you are editing first"
            return false
        }
        do {
            var next = saved
            try body(&next)
            try next.validate()
            if next != saved {
                try store?.save(next)
                undoStack.append(saved)
                if undoStack.count > 30 { undoStack.removeFirst() }
                saved = next
            }
            repairSelection()
            errorText = nil
            statusText = message
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    public func select(_ id: UUID?) {
        guard draft == nil else { return }
        selectedID = id
        endCooking()
    }

    @discardableResult
    public func beginNew(trackID: UUID?, timeText: String?) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved cookbook before making changes"
            return false
        }
        guard draft == nil else {
            errorText = "Save or cancel the recipe you are editing first"
            return false
        }
        do {
            let source = try makeSource(trackID: trackID, timeText: timeText)
            draft = PodcastRecipe(sources: [source], createdAt: now)
            ingredientText = ""
            stepsText = ""
            endCooking()
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    private func makeSource(trackID: UUID?, timeText: String?) throws -> PodcastGlossarySource {
        guard let trackID, let track = tracks.first(where: { $0.id == trackID }) else {
            throw PodcastCookbookError.invalid("Choose an episode that is still in the library")
        }
        let time: TimeInterval
        if let timeText {
            time = try PodcastGlossaryText.parseTimestamp(timeText)
        } else {
            guard let player, player.currentTrack?.id == trackID else {
                throw PodcastCookbookError.invalid("This episode is not the current episode")
            }
            time = player.currentTime
        }
        return try PodcastGlossarySource(track: track, timestamp: time)
    }

    public func beginEditing(_ id: UUID) {
        guard !loadFailed, draft == nil else { return }
        guard let item = saved.items.first(where: { $0.id == id }) else {
            errorText = "This recipe no longer exists"
            return
        }
        draft = item
        ingredientText = item.ingredients.map(\.editableLine).joined(separator: "\n")
        stepsText = item.steps.joined(separator: "\n")
        endCooking()
        errorText = nil
    }

    public func cancelDraft() {
        draft = nil
        ingredientText = ""
        stepsText = ""
        if !loadFailed { errorText = nil }
    }

    @discardableResult
    public func saveDraft() -> Bool {
        guard var value = draft else {
            errorText = "Create or edit a recipe first"
            return false
        }
        do {
            value.ingredients = try PodcastCookbookText.parseIngredients(ingredientText)
            value.steps = PodcastCookbookText.lines(stepsText)
        } catch {
            errorText = error.localizedDescription
            return false
        }
        let final = value
        let date = now
        let success = change("Saved recipe", savingDraft: true) { try $0.save(final, now: date) }
        if success {
            selectedID = final.id
            draft = nil
            ingredientText = ""
            stepsText = ""
        }
        return success
    }

    @discardableResult
    public func addReference(trackID: UUID?, timeText: String?) -> Bool {
        guard var value = draft else {
            errorText = "Edit a recipe before adding an episode reference"
            return false
        }
        do {
            let source = try makeSource(trackID: trackID, timeText: timeText)
            guard !value.sources.contains(where: { $0.trackID == source.trackID && abs($0.timestamp - source.timestamp) < 2 }) else {
                throw PodcastCookbookError.invalid("This episode moment is already linked")
            }
            guard value.sources.count < 100 else {
                throw PodcastCookbookError.invalid("A recipe can have up to 100 episode references")
            }
            value.sources.append(source)
            draft = value
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func removeReference(_ id: UUID) -> Bool {
        guard let value = draft else { return false }
        guard value.sources.count > 1 else {
            errorText = "Keep at least one episode reference"
            return false
        }
        draft?.sources.removeAll { $0.id == id }
        return true
    }

    @discardableResult
    public func setPantry(quantityText: String, unit: PodcastRecipeUnit, name: String) -> Bool {
        change("Updated pantry") { state in
            let amount = try PodcastCookbookText.quantity(quantityText)
            try state.setPantry(PodcastRecipeIngredient(name: name, quantity: amount, unit: unit))
        }
    }

    @discardableResult
    public func duplicate(_ id: UUID) -> Bool {
        var created: UUID?
        let date = now
        let success = change("Duplicated recipe") { created = try $0.duplicate(id, now: date) }
        if success {
            selectedID = created
            endCooking()
        }
        return success
    }

    @discardableResult
    public func startCooking(_ id: UUID) -> Bool {
        guard draft == nil, !loadFailed,
              let recipe = saved.items.first(where: { $0.id == id }), !recipe.steps.isEmpty else {
            errorText = "Add cooking steps before starting guided cooking"
            return false
        }
        cookingRecipeID = id
        cookingStep = 0
        errorText = nil
        return true
    }

    public func moveCookingStep(by offset: Int) {
        guard let id = cookingRecipeID, let recipe = saved.items.first(where: { $0.id == id }), !recipe.steps.isEmpty else {
            endCooking()
            return
        }
        cookingStep = max(0, min(recipe.steps.count - 1, cookingStep + offset))
    }

    public func endCooking() {
        cookingRecipeID = nil
        cookingStep = 0
    }

    @discardableResult
    public func undo() -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved cookbook before making changes"
            return false
        }
        guard draft == nil else {
            errorText = "Save or cancel the recipe you are editing first"
            return false
        }
        guard let previous = undoStack.last else { return false }
        do {
            try store?.save(previous)
            saved = previous
            undoStack.removeLast()
            endCooking()
            repairSelection()
            errorText = nil
            statusText = "Undid the last cookbook change"
            return true
        } catch {
            errorText = "Could not undo the change: \(error.localizedDescription)"
            return false
        }
    }

    public func isAvailable(_ trackID: UUID) -> Bool {
        tracks.contains { $0.id == trackID }
    }

    @discardableResult
    public func play(_ source: PodcastGlossarySource) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved cookbook before continuing"
            return false
        }
        guard let player, let track = tracks.first(where: { $0.id == source.trackID }) else {
            errorText = "This episode is no longer in the library"
            return false
        }
        guard track.duration == 0 || source.timestamp <= track.duration else {
            errorText = "The saved timestamp is beyond the end of this episode"
            return false
        }
        guard player.playFromLibrary(trackID: track.id), player.seek(to: source.timestamp) else {
            errorText = "Could not play this episode"
            return false
        }
        errorText = nil
        return true
    }

    @discardableResult
    public func export(to url: URL, format: PodcastCookbookExportFormat) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved cookbook before exporting"
            return false
        }
        guard url.isFileURL, url.pathExtension.lowercased() == format.fileExtension else {
            errorText = "Save this export as a .\(format.fileExtension) file"
            return false
        }
        let destination = url.standardizedFileURL.resolvingSymlinksInPath()
        var protected = tracks.map { $0.url.standardizedFileURL.resolvingSymlinksInPath() }
        if let store {
            protected += [store.fileURL, store.backupURL].map { $0.standardizedFileURL.resolvingSymlinksInPath() }
        }
        guard !protected.contains(destination) else {
            errorText = "Choose another file to avoid overwriting audio or saved cookbook data"
            return false
        }
        do {
            let data: Data
            switch format {
            case .markdown:
                data = Data(PodcastCookbookState.markdown(visible).utf8)
            case .shopping:
                data = Data(saved.shoppingMarkdown.utf8)
            case .backup:
                try saved.validate()
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                data = try encoder.encode(saved)
            }
            try data.write(to: url, options: .atomic)
            errorText = nil
            statusText = "Exported cookbook data"
            return true
        } catch {
            errorText = "Could not export cookbook data: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func restoreBackup(from url: URL) -> Bool {
        guard url.isFileURL else {
            errorText = "Choose a local cookbook backup"
            return false
        }
        let success = change("Restored cookbook backup") { state in
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 20_000_000 else {
                throw PodcastCookbookError.invalid("The backup is larger than 20 MB")
            }
            let data = try Data(contentsOf: url)
            guard data.count <= 20_000_000 else {
                throw PodcastCookbookError.invalid("The backup is larger than 20 MB")
            }
            let incoming = try JSONDecoder().decode(PodcastCookbookState.self, from: data)
            try incoming.validate()
            state = incoming
        }
        if success { endCooking() }
        return success
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }
}
