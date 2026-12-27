import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class AudioCourseModel: ObservableObject {
    @Published public private(set) var state = AudioCourseState()
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var activeID: UUID?
    @Published public private(set) var activeLessonID: UUID?
    @Published private var undoHistory: [AudioCourseState] = []

    private var store: StudyFileStore<AudioCourseState>?
    private weak var player: PlayerViewModel?
    private let driver = AudioToolPlaybackDriver()
    private var lastPosition: TimeInterval = 0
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

    public func attach(_ store: StudyFileStore<AudioCourseState>) {
        stop()
        self.store = store
        reload()
    }

    public func reload() {
        guard let store else { return }
        stop()
        do {
            state = try store.load() ?? AudioCourseState()
            loadFailed = false
            errorText = nil
            undoHistory = []
        } catch {
            loadFailed = true
            errorText = "Could not read saved audio courses: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recoverUnreadableData() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let empty = AudioCourseState()
            try store.save(empty)
            state = empty
            loadFailed = false
            errorText = nil
            undoHistory = []
            statusText = "Audio courses were reset. The unreadable file was backed up"
            return true
        } catch {
            errorText = "Could not recover audio courses: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }

    @discardableResult
    private func commit(_ next: AudioCourseState, undo: Bool = true) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved audio courses before making changes"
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
            errorText = "Could not save audio courses: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func edit(_ id: UUID, stopping: Bool = false, undo: Bool = true,
                     _ body: (inout AudioCourse) throws -> Void) -> Bool {
        capture()
        guard let i = state.courses.firstIndex(where: { $0.id == id }) else {
            errorText = "This audio course no longer exists"
            return false
        }
        do {
            var next = state
            try body(&next.courses[i])
            try next.validate()
            if stopping && activeID == id {
                stop()
                next = state
                try body(&next.courses[i])
            }
            return commit(next, undo: undo)
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func create(name: String, summary: String = "") -> UUID? {
        do {
            let course = try AudioCourse(name: name, summary: summary)
            capture()
            var next = state
            next.courses.append(course)
            next.selectedID = course.id
            guard commit(next) else { return nil }
            statusText = "Created \(course.name)"
            return course.id
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    public func select(_ id: UUID) {
        guard state.selectedID != id, state.courses.contains(where: { $0.id == id }) else { return }
        capture()
        var next = state
        next.selectedID = id
        _ = commit(next, undo: false)
    }

    @discardableResult
    public func selectLesson(_ lessonID: UUID, in id: UUID) -> Bool {
        edit(id, undo: false) { course in
            guard course.lesson(lessonID) != nil else {
                throw AudioToolError.invalid("This lesson no longer exists")
            }
            course.selectedLessonID = lessonID
        }
    }

    @discardableResult
    public func saveLesson(_ lesson: AudioCourseLesson, in id: UUID) -> Bool {
        do {
            guard let player else { throw AudioToolError.invalid("The player is not connected") }
            _ = try lesson.audio.validate(in: player.library)
        } catch {
            errorText = error.localizedDescription
            return false
        }
        return edit(id, stopping: true) { course in
            try course.saveLesson(lesson)
            course.selectedLessonID = lesson.id
        }
    }

    @discardableResult
    public func addLessons(_ trackIDs: [UUID], to id: UUID, sequential: Bool = true) -> Bool {
        edit(id) { course in
            guard !trackIDs.isEmpty else {
                throw AudioToolError.invalid("Choose audio for the lessons")
            }
            var previous = course.lessons.last?.id
            for trackID in trackIDs {
                guard let track = self.player?.library.first(where: { $0.id == trackID }) else {
                    throw AudioToolError.invalid("A selected recording was removed from the library")
                }
                let prerequisites = sequential ? previous.map { [$0] } ?? [] : []
                let lesson = AudioCourseLesson(title: String(track.title.prefix(200)),
                                               audio: AudioToolSegment(track: track),
                                               prerequisites: prerequisites)
                try course.saveLesson(lesson)
                previous = lesson.id
            }
        }
    }

    @discardableResult
    public func delete(_ id: UUID) -> Bool {
        guard state.courses.contains(where: { $0.id == id }) else {
            errorText = "This audio course no longer exists"
            return false
        }
        if activeID == id { stop() }
        capture()
        var next = state
        next.courses.removeAll { $0.id == id }
        if next.selectedID == id { next.selectedID = next.courses.first?.id }
        return commit(next)
    }

    public func undo() {
        guard canUndo, let previous = undoHistory.last else { return }
        stop()
        if commit(previous, undo: false) {
            undoHistory.removeLast()
            statusText = "Undid the last course change"
        }
    }

    public func unavailableReason(_ lesson: AudioCourseLesson) -> String? {
        guard let player else { return "The player is not connected" }
        do {
            let track = try lesson.audio.validate(in: player.library)
            if track.url.isFileURL && !FileManager.default.fileExists(atPath: track.url.path) {
                return "The audio file is missing. Edit the lesson to choose replacement audio"
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    @discardableResult
    public func play(_ lessonID: UUID, in id: UUID, restart: Bool = false) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved audio courses before playing"
            return false
        }
        capture()
        guard let course = state.courses.first(where: { $0.id == id }),
              let lesson = course.lesson(lessonID),
              let progress = course.progress(for: lessonID) else {
            errorText = "This lesson no longer exists"
            return false
        }
        do {
            let missing = course.missingPrerequisites(for: lessonID)
            guard missing.isEmpty else {
                throw AudioToolError.invalid("Complete these lessons first: \(missing.map(\.title).joined(separator: ", "))")
            }
            var time = progress.position
            if restart || time >= lesson.audio.end - 0.001 {
                time = lesson.audio.start
                if !restart && !course.hasEnoughListening(for: lessonID),
                   let first = progress.listened.first, first.start <= lesson.audio.start + 0.001 {
                    time = min(first.end, lesson.audio.end)
                    if time >= lesson.audio.end { time = lesson.audio.start }
                }
            }
            _ = try driver.preflight(lesson.audio, at: time)
            stop()
            try driver.start(lesson.audio, at: time)
            activeID = id
            activeLessonID = lessonID
            lastPosition = time
            lastSaved = time
            guard edit(id, undo: false, { course in
                course.selectedLessonID = lessonID
                try course.updatePlayback(lessonID, from: nil, to: time)
            }) else {
                driver.end(pause: true)
                clearActive()
                return false
            }
            statusText = "Playing \(lesson.title)"
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func seek(_ lessonID: UUID, in id: UUID, to time: TimeInterval) -> Bool {
        guard let course = state.courses.first(where: { $0.id == id }),
              let lesson = course.lesson(lessonID) else {
            errorText = "This lesson no longer exists"
            return false
        }
        guard time.isFinite, time >= lesson.audio.start, time < lesson.audio.end else {
            errorText = "Choose a position inside the lesson"
            return false
        }
        guard course.missingPrerequisites(for: lessonID).isEmpty else {
            errorText = "Complete the prerequisite lessons first"
            return false
        }
        capture()
        do {
            if activeID == id && activeLessonID == lessonID {
                try driver.seek(to: time)
                lastPosition = time
            }
            return edit(id, undo: false) { try $0.updatePlayback(lessonID, from: nil, to: time) }
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func finishListening(_ lessonID: UUID, in id: UUID) -> Bool {
        if activeID == id && activeLessonID == lessonID { stop() }
        let result = edit(id, undo: false) { course in
            guard course.lesson(lessonID)?.questions.isEmpty == true else {
                throw AudioToolError.invalid("Answer the lesson quiz to complete this lesson")
            }
            try course.finishListening(lessonID)
        }
        if result { statusText = "Lesson completed" }
        return result
    }

    @discardableResult
    public func submit(_ lessonID: UUID, in id: UUID, answers: [Int]) -> Bool {
        if activeID == id && activeLessonID == lessonID { stop() }
        var attempt: AudioCourseAttempt?
        let result = edit(id, undo: false) { course in
            attempt = try course.submit(lessonID, answers: answers)
        }
        if result, let attempt {
            statusText = attempt.passed ? "Quiz passed with \(attempt.score)%" :
                "Quiz score \(attempt.score)%. Review the lesson and try again"
        }
        return result
    }

    public func togglePause() {
        capture()
        do {
            try driver.togglePause()
            capture()
            saveProgress()
            statusText = driver.isPlaying ? "Playing lesson" : "Paused lesson"
        } catch {
            errorText = error.localizedDescription
        }
    }

    public func stop() {
        guard isActive else { return }
        capture()
        driver.end(pause: true)
        saveProgress()
        clearActive()
        statusText = "Lesson stopped"
    }

    public func relinquish() {
        guard isActive else { return }
        capture()
        driver.end(pause: false)
        saveProgress()
        clearActive()
        statusText = "Lesson playback ended because another player tool started"
    }

    public func check() {
        driver.check()
    }

    private func clearActive() {
        activeID = nil
        activeLessonID = nil
    }

    private func capture() {
        guard driver.isActive else { return }
        driver.capture()
        record(driver.position)
    }

    private func record(_ time: TimeInterval) {
        guard let activeID, let activeLessonID,
              let i = state.courses.firstIndex(where: { $0.id == activeID }) else { return }
        do {
            let delta = time - lastPosition
            let continuous = delta > 0 && delta <= 2
            try state.courses[i].updatePlayback(activeLessonID, from: continuous ? lastPosition : nil, to: time)
            lastPosition = time
        } catch {
            errorText = error.localizedDescription
        }
    }

    @discardableResult
    private func saveProgress() -> Bool {
        guard !loadFailed else { return false }
        do {
            try state.validate()
            try store?.save(state)
            lastSaved = lastPosition
            return true
        } catch {
            errorText = "Could not save course progress: \(error.localizedDescription)"
            return false
        }
    }

    private func handle(_ event: AudioToolPlaybackEvent) {
        guard let id = activeID, let lessonID = activeLessonID,
              let i = state.courses.firstIndex(where: { $0.id == id }) else { return }
        record(driver.position)
        switch event {
        case .tick:
            if abs(lastPosition - lastSaved) >= 5, !saveProgress() {
                driver.end(pause: true)
                clearActive()
                statusText = "Lesson paused because progress could not be saved"
            }
        case .completed:
            clearActive()
            guard let lesson = state.courses[i].lesson(lessonID) else { return }
            if state.courses[i].hasEnoughListening(for: lessonID) {
                if lesson.questions.isEmpty {
                    do {
                        try state.courses[i].finishListening(lessonID)
                        statusText = "Completed \(lesson.title)"
                    } catch {
                        errorText = error.localizedDescription
                    }
                } else {
                    statusText = "Listening finished. Take the quiz for \(lesson.title)"
                }
            } else {
                statusText = "Listen to the skipped sections of \(lesson.title) to complete it"
            }
            saveProgress()
        case .interrupted(let message, let failed):
            saveProgress()
            clearActive()
            statusText = message
            if failed { errorText = message }
        }
    }

    @discardableResult
    public func export(_ id: UUID, to url: URL, template: Bool) -> Bool {
        capture()
        do {
            guard let course = state.courses.first(where: { $0.id == id }) else {
                throw AudioToolError.invalid("This audio course no longer exists")
            }
            try course.validate()
            let data: Data
            if template {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                data = try encoder.encode(course.freshCopy())
            } else {
                data = Data(course.report().utf8)
            }
            try writeAudioToolExport(data, to: url, player: player, storage: store?.fileURL)
            if !loadFailed { errorText = nil }
            statusText = "Exported \(course.name)"
            return true
        } catch {
            errorText = "Could not export the audio course: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func importCourse(from url: URL) -> UUID? {
        do {
            let data = try readAudioToolImport(url)
            let decoded: AudioCourse
            do {
                decoded = try JSONDecoder().decode(AudioCourse.self, from: data)
            } catch {
                throw AudioToolError.invalid("This file is not a valid audio course")
            }
            try decoded.validate()
            var course = decoded.freshCopy()
            let library = player?.library ?? []
            for i in course.lessons.indices {
                let audio = course.lessons[i].audio
                if library.contains(where: { $0.id == audio.trackID }) { continue }
                let matches = library.filter {
                    String($0.title.prefix(200)).caseInsensitiveCompare(audio.sourceTitle) == .orderedSame &&
                        $0.duration + 0.001 >= audio.end
                }
                if matches.count == 1, let match = matches.first {
                    course.lessons[i].audio.trackID = match.id
                }
            }
            capture()
            var next = state
            next.courses.append(course)
            next.selectedID = course.id
            guard commit(next) else { return nil }
            let missing = course.lessons.filter { unavailableReason($0) != nil }.count
            statusText = missing == 0 ? "Imported \(course.name)" :
                "Imported \(course.name). \(missing) lessons need replacement audio"
            return course.id
        } catch {
            errorText = "Could not import the audio course: \(error.localizedDescription)"
            return nil
        }
    }
}
