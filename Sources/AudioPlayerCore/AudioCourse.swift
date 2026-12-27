import Foundation

public struct AudioCourseQuestion: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var prompt: String
    public var choices: [String]
    public var correctIndex: Int
    public var explanation: String

    public init(prompt: String = "", choices: [String] = ["", ""], correctIndex: Int = 0, explanation: String = "") {
        self.id = UUID()
        self.prompt = prompt
        self.choices = choices
        self.correctIndex = correctIndex
        self.explanation = explanation
    }

    public func validate() throws {
        _ = try AudioToolText.name(prompt, label: "question", limit: 1000)
        guard (2...6).contains(choices.count), choices.indices.contains(correctIndex) else {
            throw AudioToolError.invalid("Add 2 to 6 answers and choose the correct answer")
        }
        var seen = Set<String>()
        for choice in choices {
            let value = try AudioToolText.name(choice, label: "answer", limit: 500).lowercased()
            guard seen.insert(value).inserted else {
                throw AudioToolError.invalid("Each answer must be different")
            }
        }
        guard explanation.count <= 2000 else {
            throw AudioToolError.invalid("Enter an explanation of up to 2,000 characters")
        }
    }
}

public struct AudioCourseLesson: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var summary: String
    public var audio: AudioToolSegment
    public var prerequisites: [UUID]
    public var questions: [AudioCourseQuestion]
    public var passingPercent: Int
    public var requiredListeningPercent: Int
    public var optional: Bool

    public init(title: String, audio: AudioToolSegment, prerequisites: [UUID] = []) {
        self.id = UUID()
        self.title = title
        self.summary = ""
        self.audio = audio
        self.prerequisites = prerequisites
        self.questions = []
        self.passingPercent = 80
        self.requiredListeningPercent = 90
        self.optional = false
    }

    public func validate() throws {
        _ = try AudioToolText.name(title, label: "lesson title")
        try audio.validate()
        guard summary.count <= 4000 else {
            throw AudioToolError.invalid("Enter a lesson summary of up to 4,000 characters")
        }
        guard Set(prerequisites).count == prerequisites.count, !prerequisites.contains(id) else {
            throw AudioToolError.invalid("A lesson cannot repeat a prerequisite or depend on itself")
        }
        guard questions.count <= 30, Set(questions.map(\.id)).count == questions.count else {
            throw AudioToolError.invalid("A lesson can contain up to 30 distinct questions")
        }
        guard (1...100).contains(passingPercent), (0...100).contains(requiredListeningPercent) else {
            throw AudioToolError.invalid("Choose valid listening and passing percentages")
        }
        for question in questions { try question.validate() }
    }
}

public struct AudioCourseInterval: Codable, Equatable, Sendable {
    public var start: TimeInterval
    public var end: TimeInterval

    public init(start: TimeInterval, end: TimeInterval) {
        self.start = start
        self.end = end
    }
}

public struct AudioCourseAttempt: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    public var answers: [Int]
    public var score: Int
    public var passed: Bool

    public init(answers: [Int], score: Int, passed: Bool, date: Date = Date()) {
        self.id = UUID()
        self.date = date
        self.answers = answers
        self.score = score
        self.passed = passed
    }
}

public struct AudioCourseProgress: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var position: TimeInterval
    public var listened: [AudioCourseInterval]
    public var attempts: [AudioCourseAttempt]
    public var completed: Bool
    public var notes: String

    public init(lesson: AudioCourseLesson) {
        self.id = lesson.id
        self.position = lesson.audio.start
        self.listened = []
        self.attempts = []
        self.completed = false
        self.notes = ""
    }

    public var listenedDuration: TimeInterval {
        listened.reduce(0) { $0 + $1.end - $1.start }
    }

    public mutating func record(from start: TimeInterval, to end: TimeInterval, in audio: AudioToolSegment) {
        guard start.isFinite, end.isFinite else { return }
        let lower = max(audio.start, min(start, end))
        let upper = min(audio.end, max(start, end))
        guard upper > lower else { return }
        let sorted = (listened + [AudioCourseInterval(start: lower, end: upper)]).sorted { $0.start < $1.start }
        var merged: [AudioCourseInterval] = []
        for interval in sorted {
            if let last = merged.last, interval.start <= last.end + 0.001 {
                merged[merged.count - 1].end = max(last.end, interval.end)
            } else {
                merged.append(interval)
            }
        }
        listened = merged
    }
}

public enum AudioCourseLessonStatus: String, Sendable {
    case locked
    case available
    case inProgress
    case awaitingQuiz
    case completed

    public var title: String {
        switch self {
        case .locked: return "Locked"
        case .available: return "Available"
        case .inProgress: return "In Progress"
        case .awaitingQuiz: return "Ready for Quiz"
        case .completed: return "Completed"
        }
    }
}

public struct AudioCourse: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var summary: String
    public var lessons: [AudioCourseLesson]
    public var progress: [AudioCourseProgress]
    public var selectedLessonID: UUID?

    public init(name: String, summary: String = "") throws {
        self.id = UUID()
        self.name = try AudioToolText.name(name, label: "course name")
        self.summary = AudioToolText.clean(summary)
        self.lessons = []
        self.progress = []
        self.selectedLessonID = nil
        try validate()
    }

    public func lesson(_ id: UUID?) -> AudioCourseLesson? {
        guard let id else { return nil }
        return lessons.first(where: { $0.id == id })
    }

    public func progress(for id: UUID) -> AudioCourseProgress? {
        progress.first(where: { $0.id == id })
    }

    public var requiredLessons: [AudioCourseLesson] {
        lessons.filter { !$0.optional }
    }

    public var completedCount: Int {
        progress.filter(\.completed).count
    }

    public var isFinished: Bool {
        !lessons.isEmpty && (requiredLessons.isEmpty ? lessons : requiredLessons).allSatisfy {
            progress(for: $0.id)?.completed == true
        }
    }

    public var nextLesson: AudioCourseLesson? {
        let available = lessons.filter {
            let value = status(of: $0.id)
            return value != .locked && value != .completed
        }
        return available.first(where: { !$0.optional }) ?? available.first
    }

    public func missingPrerequisites(for id: UUID) -> [AudioCourseLesson] {
        guard let lesson = lesson(id) else { return [] }
        return lesson.prerequisites.compactMap { prerequisite in
            progress(for: prerequisite)?.completed == true ? nil : self.lesson(prerequisite)
        }
    }

    public func listeningFraction(for id: UUID) -> Double {
        guard let lesson = lesson(id), let progress = progress(for: id), lesson.audio.duration > 0 else { return 0 }
        return min(1, max(0, progress.listenedDuration / lesson.audio.duration))
    }

    public func hasEnoughListening(for id: UUID) -> Bool {
        guard let lesson = lesson(id) else { return false }
        return listeningFraction(for: id) + 0.000001 >= Double(lesson.requiredListeningPercent) / 100
    }

    public func status(of id: UUID) -> AudioCourseLessonStatus {
        guard let lesson = lesson(id), let progress = progress(for: id) else { return .locked }
        if progress.completed { return .completed }
        if !missingPrerequisites(for: id).isEmpty { return .locked }
        if !lesson.questions.isEmpty && hasEnoughListening(for: id) &&
            (!progress.listened.isEmpty || !progress.attempts.isEmpty) {
            return .awaitingQuiz
        }
        if !progress.listened.isEmpty || progress.position > lesson.audio.start || !progress.attempts.isEmpty {
            return .inProgress
        }
        return .available
    }

    public func dependents(of id: UUID) -> Set<UUID> {
        var result: Set<UUID> = [id]
        var changed = true
        while changed {
            changed = false
            for lesson in lessons where !result.contains(lesson.id) {
                if lesson.prerequisites.contains(where: { result.contains($0) }) {
                    result.insert(lesson.id)
                    changed = true
                }
            }
        }
        result.remove(id)
        return result
    }

    public func validate() throws {
        _ = try AudioToolText.name(name, label: "course name")
        guard summary.count <= 4000 else {
            throw AudioToolError.invalid("Enter a course description of up to 4,000 characters")
        }
        guard lessons.count <= 200 else {
            throw AudioToolError.invalid("A course can contain up to 200 lessons")
        }
        let ids = Set(lessons.map(\.id))
        guard ids.count == lessons.count,
              Set(progress.map(\.id)) == ids, progress.count == lessons.count else {
            throw AudioToolError.invalid("The course lessons and saved progress do not match")
        }
        if let selectedLessonID, !ids.contains(selectedLessonID) {
            throw AudioToolError.invalid("The selected lesson no longer exists")
        }
        for lesson in lessons {
            try lesson.validate()
            guard lesson.prerequisites.allSatisfy({ ids.contains($0) }) else {
                throw AudioToolError.invalid("\(lesson.title) refers to a missing prerequisite")
            }
            guard let value = progress(for: lesson.id) else {
                throw AudioToolError.invalid("The lesson progress is missing")
            }
            guard value.position.isFinite, value.position >= lesson.audio.start,
                  value.position <= lesson.audio.end else {
                throw AudioToolError.invalid("The saved position is outside \(lesson.title)")
            }
            guard value.notes.count <= 8000 else {
                throw AudioToolError.invalid("Enter lesson notes of up to 8,000 characters")
            }
            var previousEnd = lesson.audio.start
            for interval in value.listened {
                guard interval.start.isFinite, interval.end.isFinite,
                      interval.start >= previousEnd, interval.end > interval.start,
                      interval.end <= lesson.audio.end else {
                    throw AudioToolError.invalid("The listening history for \(lesson.title) is invalid")
                }
                previousEnd = interval.end
            }
            guard value.attempts.count <= 50,
                  Set(value.attempts.map(\.id)).count == value.attempts.count else {
                throw AudioToolError.invalid("The quiz history for \(lesson.title) is invalid")
            }
            for attempt in value.attempts {
                guard (0...100).contains(attempt.score),
                      attempt.answers.count == lesson.questions.count else {
                    throw AudioToolError.invalid("The quiz history for \(lesson.title) is invalid")
                }
                for (i, answer) in attempt.answers.enumerated() {
                    guard lesson.questions[i].choices.indices.contains(answer) else {
                        throw AudioToolError.invalid("A saved quiz answer is invalid")
                    }
                }
            }
            if value.completed {
                guard hasEnoughListening(for: lesson.id),
                      lesson.questions.isEmpty || value.attempts.contains(where: \.passed),
                      missingPrerequisites(for: lesson.id).isEmpty else {
                    throw AudioToolError.invalid("The completion record for \(lesson.title) is inconsistent")
                }
            }
        }
        var visited = Set<UUID>()
        var visiting = Set<UUID>()
        let byID = Dictionary(uniqueKeysWithValues: lessons.map { ($0.id, $0) })
        func visit(_ id: UUID) throws {
            if visited.contains(id) { return }
            guard visiting.insert(id).inserted else {
                throw AudioToolError.invalid("Lesson prerequisites cannot form a cycle")
            }
            for prerequisite in byID[id]?.prerequisites ?? [] {
                try visit(prerequisite)
            }
            visiting.remove(id)
            visited.insert(id)
        }
        for lesson in lessons { try visit(lesson.id) }
    }

    public mutating func saveLesson(_ lesson: AudioCourseLesson) throws {
        var value = lesson
        value.title = try AudioToolText.name(value.title, label: "lesson title")
        value.summary = AudioToolText.clean(value.summary)
        try value.validate()
        if let i = lessons.firstIndex(where: { $0.id == value.id }) {
            let old = lessons[i]
            lessons[i] = value
            let contentChanged = old.audio.trackID != value.audio.trackID ||
                old.audio.start != value.audio.start || old.audio.end != value.audio.end ||
                old.questions != value.questions || old.passingPercent != value.passingPercent ||
                old.requiredListeningPercent != value.requiredListeningPercent
            if contentChanged {
                try reset(value.id, keepNotes: true)
            } else if old.prerequisites != value.prerequisites {
                if !missingPrerequisites(for: value.id).isEmpty {
                    try reset(value.id, keepNotes: true)
                }
            }
        } else {
            lessons.append(value)
            progress.append(AudioCourseProgress(lesson: value))
            if selectedLessonID == nil { selectedLessonID = value.id }
        }
        try validate()
    }

    public mutating func removeLesson(_ id: UUID) throws {
        guard lesson(id) != nil else {
            throw AudioToolError.invalid("This lesson no longer exists")
        }
        let affected = dependents(of: id)
        for dependent in affected {
            clearProgress(dependent, keepNotes: true)
        }
        lessons.removeAll { $0.id == id }
        progress.removeAll { $0.id == id }
        for i in lessons.indices {
            lessons[i].prerequisites.removeAll { $0 == id }
        }
        if selectedLessonID == id { selectedLessonID = lessons.first?.id }
    }

    public mutating func moveLesson(_ id: UUID, by delta: Int) throws {
        guard let source = lessons.firstIndex(where: { $0.id == id }),
              lessons.indices.contains(source + delta), delta != 0 else {
            throw AudioToolError.invalid("This lesson cannot move further")
        }
        let value = lessons.remove(at: source)
        lessons.insert(value, at: source + delta)
    }

    public mutating func reset(_ id: UUID, keepNotes: Bool = true) throws {
        guard lesson(id) != nil else {
            throw AudioToolError.invalid("This lesson no longer exists")
        }
        clearProgress(id, keepNotes: keepNotes)
        for dependent in dependents(of: id) {
            clearProgress(dependent, keepNotes: keepNotes)
        }
    }

    private mutating func clearProgress(_ id: UUID, keepNotes: Bool) {
        guard let i = progress.firstIndex(where: { $0.id == id }), let lesson = lesson(id) else { return }
        let notes = progress[i].notes
        progress[i] = AudioCourseProgress(lesson: lesson)
        if keepNotes { progress[i].notes = notes }
    }

    public mutating func updatePlayback(_ id: UUID, from: TimeInterval?, to: TimeInterval) throws {
        guard let lesson = lesson(id), let i = progress.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This lesson no longer exists")
        }
        guard to.isFinite else {
            throw AudioToolError.invalid("The current playback time is unavailable")
        }
        progress[i].position = min(lesson.audio.end, max(lesson.audio.start, to))
        if let from {
            progress[i].record(from: from, to: progress[i].position, in: lesson.audio)
        }
    }

    public mutating func finishListening(_ id: UUID) throws {
        guard let lesson = lesson(id), let i = progress.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This lesson no longer exists")
        }
        guard missingPrerequisites(for: id).isEmpty else {
            throw AudioToolError.invalid("Complete the prerequisite lessons first")
        }
        guard hasEnoughListening(for: id) else {
            throw AudioToolError.invalid("Listen to at least \(lesson.requiredListeningPercent)% of this lesson")
        }
        if lesson.questions.isEmpty {
            progress[i].completed = true
        }
    }

    @discardableResult
    public mutating func submit(_ id: UUID, answers: [Int], date: Date = Date()) throws -> AudioCourseAttempt {
        guard let lesson = lesson(id), let i = progress.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This lesson no longer exists")
        }
        guard missingPrerequisites(for: id).isEmpty else {
            throw AudioToolError.invalid("Complete the prerequisite lessons first")
        }
        guard hasEnoughListening(for: id) else {
            throw AudioToolError.invalid("Listen to at least \(lesson.requiredListeningPercent)% of this lesson before taking the quiz")
        }
        guard !lesson.questions.isEmpty, answers.count == lesson.questions.count else {
            throw AudioToolError.invalid("Answer every question before submitting")
        }
        var correct = 0
        for (index, question) in lesson.questions.enumerated() {
            guard question.choices.indices.contains(answers[index]) else {
                throw AudioToolError.invalid("Answer every question before submitting")
            }
            if answers[index] == question.correctIndex { correct += 1 }
        }
        let passed = correct * 100 >= lesson.passingPercent * lesson.questions.count
        let score = Int((Double(correct) * 100 / Double(lesson.questions.count)).rounded())
        let attempt = AudioCourseAttempt(answers: answers, score: score, passed: passed, date: date)
        progress[i].attempts.append(attempt)
        if progress[i].attempts.count > 50 {
            let preservePassed = progress[i].completed && !progress[i].attempts.dropFirst().contains(where: \.passed)
            if preservePassed {
                progress[i].attempts.remove(at: 1)
            } else {
                progress[i].attempts.removeFirst()
            }
        }
        if passed { progress[i].completed = true }
        return attempt
    }

    public func freshCopy() -> AudioCourse {
        var copy = self
        copy.id = UUID()
        copy.progress = lessons.map { AudioCourseProgress(lesson: $0) }
        copy.selectedLessonID = lessons.first?.id
        return copy
    }

    public func report() -> String {
        var lines = [name]
        if !summary.isEmpty { lines.append(summary) }
        lines.append("\(completedCount) of \(lessons.count) lessons completed")
        for lesson in lessons {
            lines.append("")
            lines.append("\(lesson.title): \(status(of: lesson.id).title)")
            if let value = progress(for: lesson.id) {
                if let best = value.attempts.map(\.score).max() {
                    lines.append("Best quiz score: \(best)%")
                }
                if !value.notes.isEmpty { lines.append(value.notes) }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

public struct AudioCourseState: StudyPersistedState {
    public var courses: [AudioCourse] = []
    public var selectedID: UUID?

    public init() {}

    public var selected: AudioCourse? {
        courses.first(where: { $0.id == selectedID })
    }

    public func validate() throws {
        guard courses.count <= 100 else {
            throw AudioToolError.invalid("You can save up to 100 courses")
        }
        guard Set(courses.map(\.id)).count == courses.count else {
            throw AudioToolError.invalid("Saved courses contain duplicate identifiers")
        }
        if let selectedID, !courses.contains(where: { $0.id == selectedID }) {
            throw AudioToolError.invalid("The selected course no longer exists")
        }
        for course in courses { try course.validate() }
    }
}
