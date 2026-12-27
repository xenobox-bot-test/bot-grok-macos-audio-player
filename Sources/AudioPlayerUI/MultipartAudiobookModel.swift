import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class MultipartAudiobookModel: ObservableObject {
    @Published public private(set) var state = MultipartAudiobookState()
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var activeID: UUID?
    @Published private var undoHistory: [MultipartAudiobookState] = []

    private var store: StudyFileStore<MultipartAudiobookState>?
    private weak var player: PlayerViewModel?
    private let driver = AudioToolPlaybackDriver()
    private var lastSaved: TimeInterval = 0

    public init() {
        driver.onEvent = { [weak self] event in self?.handle(event) }
    }

    public var isActive: Bool { activeID != nil }
    public var isPlaying: Bool { driver.isPlaying }
    public var canUndo: Bool { !undoHistory.isEmpty && !loadFailed }

    public func connect(player: PlayerViewModel) {
        if let current = self.player, current !== player { stop() }
        self.player = player
        driver.player = player
    }

    public func attach(_ store: StudyFileStore<MultipartAudiobookState>) {
        stop()
        self.store = store
        reload()
    }

    public func reload() {
        guard let store else { return }
        stop()
        do {
            state = try store.load() ?? MultipartAudiobookState()
            loadFailed = false
            errorText = nil
            undoHistory = []
        } catch {
            loadFailed = true
            errorText = "Could not read saved audiobooks: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recoverUnreadableData() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let empty = MultipartAudiobookState()
            try store.save(empty)
            state = empty
            loadFailed = false
            errorText = nil
            undoHistory = []
            statusText = "Audiobooks were reset. The unreadable file was backed up"
            return true
        } catch {
            errorText = "Could not recover audiobooks: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }

    public func report(_ error: Error) {
        errorText = error.localizedDescription
    }

    @discardableResult
    private func commit(_ next: MultipartAudiobookState, undo: Bool = true) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved audiobooks before making changes"
            return false
        }
        do {
            try next.validate()
            try store?.save(next)
            if undo && state != next {
                undoHistory.append(state)
                if undoHistory.count > 30 { undoHistory.removeFirst() }
            }
            state = next
            errorText = nil
            return true
        } catch {
            errorText = "Could not save audiobooks: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func edit(_ id: UUID, stopping: Bool = false, undo: Bool = true,
                     _ body: (inout MultipartAudiobook) throws -> Void) -> Bool {
        guard let index = state.books.firstIndex(where: { $0.id == id }) else {
            errorText = "This audiobook no longer exists"
            return false
        }
        capture()
        do {
            var next = state
            try body(&next.books[index])
            try next.validate()
            if stopping && activeID == id {
                stop()
                next = state
                try body(&next.books[index])
            }
            return commit(next, undo: undo)
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    private func resolve(_ ids: [UUID]) throws -> [AudioTrack] {
        let library = player?.library ?? []
        return try ids.map { id in
            guard let track = library.first(where: { $0.id == id }) else {
                throw AudioToolError.invalid("A selected recording was removed from the library")
            }
            return track
        }
    }

    @discardableResult
    public func create(name: String, author: String = "", trackIDs: [UUID]) -> UUID? {
        do {
            guard !trackIDs.isEmpty else {
                throw AudioToolError.invalid("Choose at least one recording")
            }
            let book = try MultipartAudiobook(name: name, author: author, tracks: resolve(trackIDs))
            var next = state
            next.books.append(book)
            next.selectedID = book.id
            captureInto(&next)
            guard commit(next) else { return nil }
            statusText = "Created \(book.name)"
            return book.id
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    public func select(_ id: UUID) {
        guard state.selectedID != id, state.books.contains(where: { $0.id == id }) else { return }
        capture()
        var next = state
        next.selectedID = id
        _ = commit(next, undo: false)
    }

    @discardableResult
    public func add(_ trackIDs: [UUID], to id: UUID) -> Bool {
        do {
            let tracks = try resolve(trackIDs)
            let wasFinished = state.books.first(where: { $0.id == id })?.finished ?? false
            return edit(id, stopping: wasFinished) { try $0.append(tracks) }
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func replaceAudio(_ partID: UUID, with trackID: UUID, in id: UUID) -> Bool {
        do {
            guard let track = try resolve([trackID]).first else {
                throw AudioToolError.invalid("Choose replacement audio")
            }
            return edit(id, stopping: true) { try $0.replaceAudio(partID, with: track) }
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    public func unavailableReason(_ part: AudiobookPart) -> String? {
        guard let player else { return "The player is not connected" }
        do {
            let track = try part.audio.validate(in: player.library)
            if track.url.isFileURL && !FileManager.default.fileExists(atPath: track.url.path) {
                return "The audio file is missing"
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    @discardableResult
    public func delete(_ id: UUID) -> Bool {
        guard state.books.contains(where: { $0.id == id }) else {
            errorText = "This audiobook no longer exists"
            return false
        }
        if activeID == id { stop() }
        capture()
        var next = state
        next.books.removeAll { $0.id == id }
        if next.selectedID == id { next.selectedID = next.books.first?.id }
        return commit(next)
    }

    public func undo() {
        guard canUndo, let previous = undoHistory.last else { return }
        stop()
        if commit(previous, undo: false) {
            undoHistory.removeLast()
            statusText = "Undid the last audiobook change"
        }
    }

    @discardableResult
    public func play(_ id: UUID) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved audiobooks before playing"
            return false
        }
        capture()
        guard var book = state.books.first(where: { $0.id == id }) else {
            errorText = "This audiobook no longer exists"
            return false
        }
        do {
            guard !book.parts.isEmpty else {
                throw AudioToolError.invalid("Add audio to this audiobook first")
            }
            if book.finished {
                try book.seek(global: 0)
            }
            if let i = book.currentIndex, book.position >= book.parts[i].audio.end {
                if i + 1 < book.parts.count {
                    try book.completeCurrentPart()
                } else {
                    try book.seek(global: 0)
                }
            }
            guard let part = book.currentPart else {
                throw AudioToolError.invalid("Add audio to this audiobook first")
            }
            _ = try driver.preflight(part.audio, at: book.position)
            stop()
            guard edit(id, undo: false, { $0 = book }) else { return false }
            return start(id)
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    private func start(_ id: UUID) -> Bool {
        guard let book = state.books.first(where: { $0.id == id }), let part = book.currentPart else {
            return false
        }
        do {
            try driver.start(part.audio, at: book.position)
            activeID = id
            lastSaved = book.position
            errorText = nil
            statusText = "Playing \(part.title)"
            return true
        } catch {
            activeID = nil
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func seek(_ id: UUID, to global: TimeInterval) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved audiobooks before moving"
            return false
        }
        guard let book = state.books.first(where: { $0.id == id }) else {
            errorText = "This audiobook no longer exists"
            return false
        }
        do {
            var candidate = book
            try candidate.seek(global: global)
            let wasActive = activeID == id
            let wasPlaying = wasActive && driver.isPlaying
            if wasActive && !candidate.finished,
               candidate.currentPartID == book.currentPartID,
               driver.isActive {
                try driver.seek(to: candidate.position)
                capture()
                return edit(id, undo: false) { try $0.seek(global: global) }
            }
            if wasActive { stop() }
            guard edit(id, undo: false, { try $0.seek(global: global) }) else { return false }
            if wasActive && !candidate.finished {
                let started = start(id)
                if started && !wasPlaying {
                    togglePause()
                }
                return started
            }
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func skip(_ id: UUID, by seconds: TimeInterval) -> Bool {
        capture()
        guard seconds.isFinite, let book = state.books.first(where: { $0.id == id }) else {
            errorText = "Choose an audiobook and a valid time"
            return false
        }
        return seek(id, to: min(book.duration, max(0, book.globalPosition + seconds)))
    }

    @discardableResult
    public func openBookmark(_ bookmarkID: UUID, in id: UUID) -> Bool {
        guard let book = state.books.first(where: { $0.id == id }),
              let bookmark = book.bookmarks.first(where: { $0.id == bookmarkID }),
              let global = book.globalPosition(of: bookmark) else {
            errorText = "This bookmark no longer exists"
            return false
        }
        return seek(id, to: global)
    }

    @discardableResult
    public func addBookmark(to id: UUID, title: String, note: String = "") -> Bool {
        edit(id) { book in
            guard let part = book.currentPart else {
                throw AudioToolError.invalid("Add audio before creating a bookmark")
            }
            try book.saveBookmark(AudiobookBookmark(partID: part.id, time: book.position, title: title, note: note))
        }
    }

    public func togglePause() {
        do {
            try driver.togglePause()
            capture()
            saveProgress()
            statusText = driver.isPlaying ? "Playing audiobook" : "Paused audiobook"
        } catch {
            errorText = error.localizedDescription
        }
    }

    public func stop() {
        guard isActive else { return }
        capture()
        driver.end(pause: true)
        saveProgress()
        activeID = nil
        statusText = errorText == nil ? "Audiobook stopped. Your place was saved" : "Audiobook stopped"
    }

    public func relinquish() {
        guard isActive else { return }
        capture()
        driver.end(pause: false)
        saveProgress()
        activeID = nil
        statusText = "Audiobook playback ended because another player tool started"
    }

    public func check() {
        driver.check()
    }

    private func capture() {
        guard let activeID, driver.isActive,
              let i = state.books.firstIndex(where: { $0.id == activeID }) else { return }
        driver.capture()
        state.books[i].updatePosition(driver.position)
    }

    private func captureInto(_ next: inout MultipartAudiobookState) {
        capture()
        if let activeID, let current = state.books.first(where: { $0.id == activeID }),
           let i = next.books.firstIndex(where: { $0.id == activeID }) {
            next.books[i].position = current.position
            next.books[i].currentPartID = current.currentPartID
            next.books[i].finished = current.finished
        }
    }

    @discardableResult
    private func saveProgress() -> Bool {
        guard !loadFailed else { return false }
        do {
            try state.validate()
            try store?.save(state)
            if let activeID, let book = state.books.first(where: { $0.id == activeID }) {
                lastSaved = book.position
            }
            return true
        } catch {
            errorText = "Could not save audiobook progress: \(error.localizedDescription)"
            return false
        }
    }

    private func handle(_ event: AudioToolPlaybackEvent) {
        guard let id = activeID, let i = state.books.firstIndex(where: { $0.id == id }) else { return }
        state.books[i].updatePosition(driver.position)
        switch event {
        case .tick:
            if abs(driver.position - lastSaved) >= 5, !saveProgress() {
                driver.end(pause: true)
                activeID = nil
                statusText = "Audiobook paused because progress could not be saved"
            }
        case .completed:
            activeID = nil
            do {
                try state.books[i].completeCurrentPart()
                guard saveProgress() else { return }
                if state.books[i].finished {
                    statusText = "Finished \(state.books[i].name)"
                } else if state.books[i].stopAtEndOfPart {
                    statusText = "Stopped at the end of the part"
                } else {
                    _ = start(id)
                }
            } catch {
                errorText = error.localizedDescription
            }
        case .interrupted(let message, let failed):
            saveProgress()
            activeID = nil
            statusText = message
            if failed { errorText = message }
        }
    }

    @discardableResult
    public func export(_ id: UUID, to url: URL, portable: Bool) -> Bool {
        capture()
        do {
            guard let book = state.books.first(where: { $0.id == id }) else {
                throw AudioToolError.invalid("This audiobook no longer exists")
            }
            try book.validate()
            let data: Data
            if portable {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                data = try encoder.encode(book)
            } else {
                data = Data(book.report().utf8)
            }
            try writeAudioToolExport(data, to: url, player: player, storage: store?.fileURL)
            if !loadFailed { errorText = nil }
            statusText = "Exported \(book.name)"
            return true
        } catch {
            errorText = "Could not export the audiobook: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func importBook(from url: URL) -> UUID? {
        do {
            let data = try readAudioToolImport(url)
            var book: MultipartAudiobook
            do {
                book = try JSONDecoder().decode(MultipartAudiobook.self, from: data)
            } catch {
                throw AudioToolError.invalid("This file is not a valid audiobook")
            }
            try book.validate()
            book.id = UUID()
            let library = player?.library ?? []
            for i in book.parts.indices {
                let audio = book.parts[i].audio
                if library.contains(where: { $0.id == audio.trackID }) { continue }
                let matches = library.filter {
                    String($0.title.prefix(200)).caseInsensitiveCompare(audio.sourceTitle) == .orderedSame &&
                        $0.duration + 0.001 >= audio.end
                }
                if matches.count == 1, let match = matches.first {
                    book.parts[i].audio.trackID = match.id
                }
            }
            capture()
            var next = state
            next.books.append(book)
            next.selectedID = book.id
            guard commit(next) else { return nil }
            let missing = book.parts.filter { unavailableReason($0) != nil }.count
            statusText = missing == 0 ? "Imported \(book.name)" :
                "Imported \(book.name). \(missing) parts need replacement audio"
            return book.id
        } catch {
            errorText = "Could not import the audiobook: \(error.localizedDescription)"
            return nil
        }
    }
}
