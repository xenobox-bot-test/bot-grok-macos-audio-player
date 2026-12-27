import SwiftUI
import AudioPlayerCore

struct AudioCourseLauncherButton: View {
    @ObservedObject var player: PlayerViewModel
    @State private var presented = false

    var body: some View {
        Button {
            player.chapterPlaylists.audioCourses.connect(player: player)
            presented = true
        } label: {
            Label("Audio Courses", systemImage: "graduationcap")
        }
        .help("Build a listening course with prerequisites and lesson quizzes")
        .accessibilityIdentifier("openAudioCourses")
        .sheet(isPresented: $presented) {
            AudioCourseView(player: player, model: player.chapterPlaylists.audioCourses,
                            close: { presented = false })
        }
    }
}

private struct AudioCourseDetailsDraft: Identifiable {
    let id = UUID()
    var courseID: UUID?
    var name: String
    var summary: String
}

private struct AudioCourseLessonDraft: Identifiable {
    let id = UUID()
    let courseID: UUID
    var lesson: AudioCourseLesson
}

private struct AudioCourseAddRequest: Identifiable {
    let id: UUID
}

struct AudioCourseView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: AudioCourseModel
    let close: () -> Void

    @State private var details: AudioCourseDetailsDraft?
    @State private var lessonDraft: AudioCourseLessonDraft?
    @State private var adding: AudioCourseAddRequest?
    @State private var confirmingDelete = false
    @State private var confirmingReset = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Audio Courses").font(.title2.weight(.semibold))
                Spacer()
                Button("Undo") { model.undo() }.disabled(!model.canUndo)
                Button("Import…") {
                    if let url = audioToolOpenJSONPanel() { model.importCourse(from: url) }
                }.disabled(model.loadFailed)
                Button("New Course") {
                    details = AudioCourseDetailsDraft(courseID: nil, name: "", summary: "")
                }.disabled(model.loadFailed)
                Button("Done", action: close).keyboardShortcut(.cancelAction)
            }
            AudioToolMessages(error: model.errorText, status: model.statusText, loadFailed: model.loadFailed,
                              retry: { model.reload() }, recover: { model.recoverUnreadableData() },
                              dismiss: { model.dismissError() })
            HSplitView {
                List {
                    ForEach(model.state.courses) { course in
                        Button {
                            model.select(course.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(course.name)
                                    .fontWeight(model.state.selectedID == course.id ? .semibold : .regular)
                                Text(course.isFinished ? "Course completed" :
                                        "\(course.completedCount) of \(course.lessons.count) lessons completed")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(minWidth: 180, idealWidth: 210, maxWidth: 280)
                Group {
                    if let course = model.state.selected {
                        courseDetail(course).disabled(model.loadFailed)
                    } else {
                        Text("Create a course to turn recordings into lessons that unlock as you learn")
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(minWidth: 600, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(16)
        .frame(minWidth: 900, idealWidth: 1040, minHeight: 620, idealHeight: 740)
        .sheet(item: $details) { draft in
            AudioCourseDetailsEditor(model: model, draft: draft, close: { details = nil })
        }
        .sheet(item: $lessonDraft) { draft in
            AudioCourseLessonEditor(player: player, model: model, draft: draft, close: { lessonDraft = nil })
        }
        .sheet(item: $adding) { request in
            AudioCourseAddLessons(player: player, model: model, courseID: request.id, close: { adding = nil })
        }
    }

    private func courseDetail(_ course: AudioCourse) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(course.name).font(.headline)
                    if !course.summary.isEmpty {
                        Text(course.summary).foregroundColor(.secondary).lineLimit(3)
                    }
                }
                Spacer()
                Button("Add Lessons…") { adding = AudioCourseAddRequest(id: course.id) }
                    .disabled(player.library.isEmpty)
                Menu("Course") {
                    Button("Edit Course Details") {
                        details = AudioCourseDetailsDraft(courseID: course.id, name: course.name, summary: course.summary)
                    }
                    Button("Export Course Template…") {
                        if let url = audioToolSavePanel(name: course.name, extension: "json") {
                            model.export(course.id, to: url, template: true)
                        }
                    }
                    Button("Export Progress Report…") {
                        if let url = audioToolSavePanel(name: course.name, extension: "txt") {
                            model.export(course.id, to: url, template: false)
                        }
                    }
                    Divider()
                    Button("Delete Course", role: .destructive) { confirmingDelete = true }
                }.fixedSize()
            }
            if course.lessons.isEmpty {
                Text("Add recordings to create the first lessons")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HSplitView {
                    VStack(alignment: .leading, spacing: 6) {
                        if let next = course.nextLesson {
                            Button("Go to Next Lesson") { model.selectLesson(next.id, in: course.id) }
                        }
                        List {
                            ForEach(Array(course.lessons.enumerated()), id: \.element.id) { index, lesson in
                                Button {
                                    model.selectLesson(lesson.id, in: course.id)
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(index + 1). \(lesson.title)")
                                            .fontWeight(course.selectedLessonID == lesson.id ? .semibold : .regular)
                                        Text(course.status(of: lesson.id).title + (lesson.optional ? ", optional" : ""))
                                            .font(.caption).foregroundColor(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button("Move Up") {
                                        model.edit(course.id) { try $0.moveLesson(lesson.id, by: -1) }
                                    }.disabled(index == 0)
                                    Button("Move Down") {
                                        model.edit(course.id) { try $0.moveLesson(lesson.id, by: 1) }
                                    }.disabled(index == course.lessons.count - 1)
                                }
                            }
                        }
                    }
                    .frame(minWidth: 200, idealWidth: 240, maxWidth: 320)
                    Group {
                        if let lesson = course.lesson(course.selectedLessonID) ?? course.lessons.first {
                            AudioCourseLessonPanel(
                                model: model, course: course, lesson: lesson,
                                edit: { lessonDraft = AudioCourseLessonDraft(courseID: course.id, lesson: lesson) }
                            )
                            .id(lesson.id)
                        }
                    }
                    .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .padding(.leading, 10)
        .confirmationDialog("Delete this course?", isPresented: $confirmingDelete) {
            Button("Delete Course", role: .destructive) { model.delete(course.id) }
            Button("Cancel", role: .cancel) {}
        }
    }
}

private struct AudioCourseLessonPanel: View {
    @ObservedObject var model: AudioCourseModel
    let course: AudioCourse
    let lesson: AudioCourseLesson
    let edit: () -> Void

    @State private var answers: [Int] = []
    @State private var notes = ""
    @State private var confirmingDelete = false
    @State private var confirmingReset = false

    private var progress: AudioCourseProgress {
        course.progress(for: lesson.id) ?? AudioCourseProgress(lesson: lesson)
    }

    private var active: Bool {
        model.activeID == course.id && model.activeLessonID == lesson.id
    }

    private var locked: Bool {
        !course.missingPrerequisites(for: lesson.id).isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(lesson.title).font(.title3.weight(.semibold))
                    Spacer()
                    Button("Edit Lesson", action: edit)
                }
                if !lesson.summary.isEmpty { Text(lesson.summary) }
                if let reason = model.unavailableReason(lesson) {
                    Label(reason, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                }
                if !lesson.prerequisites.isEmpty {
                    Text("Prerequisites").font(.headline)
                    ForEach(lesson.prerequisites, id: \.self) { id in
                        if let prerequisite = course.lesson(id) {
                            Button {
                                model.selectLesson(id, in: course.id)
                            } label: {
                                Label(prerequisite.title,
                                      systemImage: course.progress(for: id)?.completed == true ?
                                        "checkmark.circle.fill" : "circle")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                playback
                Divider()
                if !lesson.questions.isEmpty {
                    quiz
                    Divider()
                }
                Text("Your Notes").font(.headline)
                TextEditor(text: $notes).frame(minHeight: 90)
                Button("Save Notes") {
                    model.edit(course.id, undo: false) { value in
                        guard let i = value.progress.firstIndex(where: { $0.id == lesson.id }) else {
                            throw AudioToolError.invalid("This lesson no longer exists")
                        }
                        value.progress[i].notes = notes
                    }
                }
                .disabled(notes == progress.notes)
                Divider()
                HStack {
                    Button("Reset Lesson Progress") { confirmingReset = true }
                    Spacer()
                    Button("Delete Lesson", role: .destructive) { confirmingDelete = true }
                }
            }
            .padding(.leading, 10)
            .padding(.trailing, 4)
        }
        .onAppear {
            notes = progress.notes
            answers = Array(repeating: -1, count: lesson.questions.count)
        }
        .onChange(of: lesson.questions) { questions in
            answers = Array(repeating: -1, count: questions.count)
        }
        .onChange(of: progress.notes) { value in notes = value }
        .confirmationDialog("Reset this lesson and dependent lessons?", isPresented: $confirmingReset) {
            Button("Reset Progress", role: .destructive) {
                model.edit(course.id, stopping: true) { try $0.reset(lesson.id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your notes will be kept.")
        }
        .confirmationDialog("Delete this lesson?", isPresented: $confirmingDelete) {
            Button("Delete Lesson", role: .destructive) {
                model.edit(course.id, stopping: true) { try $0.removeLesson(lesson.id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Progress in dependent lessons will be reset. Their notes will be kept.")
        }
    }

    private var playback: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(AudioToolText.format(progress.position - lesson.audio.start)) of \(AudioToolText.format(lesson.audio.duration))")
                .monospacedDigit()
            Slider(
                value: Binding(
                    get: { min(progress.position, lesson.audio.end) },
                    set: { value in
                        let upper = max(lesson.audio.start, lesson.audio.end - 0.01)
                        model.seek(lesson.id, in: course.id, to: min(max(value, lesson.audio.start), upper))
                    }
                ),
                in: lesson.audio.start...lesson.audio.end
            )
            .disabled(locked)
            ProgressView(value: course.listeningFraction(for: lesson.id))
            Text("Listened to \(Int((course.listeningFraction(for: lesson.id) * 100).rounded(.down)))%. Required: \(lesson.requiredListeningPercent)%")
                .font(.caption).foregroundColor(.secondary)
            HStack {
                if active {
                    Button(model.isPlaying ? "Pause" : "Resume") { model.togglePause() }
                    Button("Stop") { model.stop() }
                } else {
                    Button("Play") { model.play(lesson.id, in: course.id) }
                        .disabled(locked)
                }
                Button("Start Over") { model.play(lesson.id, in: course.id, restart: true) }
                    .disabled(locked)
            }
            if lesson.questions.isEmpty && !progress.completed {
                Button("Complete Lesson") { model.finishListening(lesson.id, in: course.id) }
                    .disabled(locked || !course.hasEnoughListening(for: lesson.id))
            }
        }
    }

    private var quiz: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Quiz").font(.headline)
            Text("Pass with \(lesson.passingPercent)% or higher").font(.caption).foregroundColor(.secondary)
            ForEach(Array(lesson.questions.enumerated()), id: \.element.id) { index, question in
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(index + 1). \(question.prompt)").fontWeight(.medium)
                    ForEach(Array(question.choices.enumerated()), id: \.offset) { choiceIndex, choice in
                        Button {
                            if answers.count != lesson.questions.count {
                                answers = Array(repeating: -1, count: lesson.questions.count)
                            }
                            answers[index] = choiceIndex
                        } label: {
                            Label(choice, systemImage: answers.indices.contains(index) && answers[index] == choiceIndex ?
                                  "largecircle.fill.circle" : "circle")
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Button("Submit Answers") {
                if model.submit(lesson.id, in: course.id, answers: answers) {
                    answers = Array(repeating: -1, count: lesson.questions.count)
                }
            }
            .disabled(locked || !course.hasEnoughListening(for: lesson.id) ||
                      answers.count != lesson.questions.count || answers.contains(-1))
            if let last = progress.attempts.last {
                Text("Last attempt: \(last.score)%, \(last.passed ? "passed" : "not passed")")
                    .foregroundColor(last.passed ? .green : .orange)
                ForEach(Array(lesson.questions.enumerated()), id: \.element.id) { index, question in
                    if last.answers.indices.contains(index),
                       question.choices.indices.contains(question.correctIndex) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(index + 1). \(last.answers[index] == question.correctIndex ? "Correct" : "Incorrect"): \(question.choices[question.correctIndex])")
                            if !question.explanation.isEmpty {
                                Text(question.explanation).foregroundColor(.secondary)
                            }
                        }
                        .font(.caption)
                    }
                }
            }
        }
    }
}

private struct AudioCourseDetailsEditor: View {
    @ObservedObject var model: AudioCourseModel
    @State var draft: AudioCourseDetailsDraft
    let close: () -> Void
    @State private var localError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(draft.courseID == nil ? "New Audio Course" : "Edit Audio Course").font(.title2)
            TextField("Course name", text: $draft.name).textFieldStyle(.roundedBorder)
            Text("Description")
            TextEditor(text: $draft.summary).frame(height: 100)
            if let localError { Text(localError).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save") {
                    let success: Bool
                    if let id = draft.courseID {
                        success = model.edit(id) { course in
                            course.name = try AudioToolText.name(draft.name, label: "course name")
                            course.summary = AudioToolText.clean(draft.summary)
                        }
                    } else {
                        success = model.create(name: draft.name, summary: draft.summary) != nil
                    }
                    if success { close() } else { localError = model.errorText }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(AudioToolText.clean(draft.name).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 500)
    }
}

private struct AudioCourseAddLessons: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: AudioCourseModel
    let courseID: UUID
    let close: () -> Void
    @State private var selected: [UUID] = []
    @State private var search = ""
    @State private var sequential = true
    @State private var localError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Add Lessons").font(.title2)
            TextField("Search recordings", text: $search).textFieldStyle(.roundedBorder)
            List(player.library.filter {
                search.isEmpty || $0.title.localizedCaseInsensitiveContains(search)
            }) { track in
                Toggle(isOn: Binding(
                    get: { selected.contains(track.id) },
                    set: { value in
                        if value {
                            if !selected.contains(track.id) { selected.append(track.id) }
                        } else {
                            selected.removeAll { $0 == track.id }
                        }
                    }
                )) {
                    Text(track.title)
                }
                .disabled(track.duration < 0.1)
            }
            Toggle("Require each previous lesson", isOn: $sequential)
            if let localError { Text(localError).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Add") {
                    if model.addLessons(selected, to: courseID, sequential: sequential) {
                        close()
                    } else {
                        localError = model.errorText
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selected.isEmpty)
            }
        }
        .padding(18)
        .frame(width: 560, height: 500)
    }
}

private struct AudioCourseLessonEditor: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: AudioCourseModel
    @State var draft: AudioCourseLessonDraft
    let close: () -> Void
    @State private var trackID: UUID?
    @State private var start = ""
    @State private var end = ""
    @State private var localError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Edit Lesson").font(.title2)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Lesson title", text: $draft.lesson.title).textFieldStyle(.roundedBorder)
                    Text("Summary")
                    TextEditor(text: $draft.lesson.summary).frame(height: 70)
                    AudioToolSegmentFields(player: player, trackID: $trackID, start: $start, end: $end)
                    Toggle("Optional lesson", isOn: $draft.lesson.optional)
                    Stepper("Required listening: \(draft.lesson.requiredListeningPercent)%",
                            value: $draft.lesson.requiredListeningPercent, in: 0...100, step: 5)
                    Stepper("Passing quiz score: \(draft.lesson.passingPercent)%",
                            value: $draft.lesson.passingPercent, in: 1...100, step: 5)
                    if let course = model.state.courses.first(where: { $0.id == draft.courseID }) {
                        let candidates = course.lessons.filter {
                            $0.id != draft.lesson.id && !course.dependents(of: draft.lesson.id).contains($0.id)
                        }
                        if !candidates.isEmpty {
                            Text("Prerequisites").font(.headline)
                            ForEach(candidates) { candidate in
                                Toggle(candidate.title, isOn: Binding(
                                    get: { draft.lesson.prerequisites.contains(candidate.id) },
                                    set: { value in
                                        if value {
                                            if !draft.lesson.prerequisites.contains(candidate.id) {
                                                draft.lesson.prerequisites.append(candidate.id)
                                            }
                                        } else {
                                            draft.lesson.prerequisites.removeAll { $0 == candidate.id }
                                        }
                                    }
                                ))
                            }
                        }
                    }
                    Divider()
                    HStack {
                        Text("Quiz Questions").font(.headline)
                        Spacer()
                        Button("Add Question") { draft.lesson.questions.append(AudioCourseQuestion()) }
                            .disabled(draft.lesson.questions.count >= 30)
                    }
                    ForEach($draft.lesson.questions) { $question in
                        GroupBox {
                            VStack(alignment: .leading, spacing: 6) {
                                TextField("Question", text: $question.prompt).textFieldStyle(.roundedBorder)
                                ForEach(question.choices.indices, id: \.self) { index in
                                    HStack {
                                        Button {
                                            question.correctIndex = index
                                        } label: {
                                            Image(systemName: question.correctIndex == index ?
                                                  "checkmark.circle.fill" : "circle")
                                        }
                                        .buttonStyle(.plain)
                                        .help("Mark as the correct answer")
                                        TextField("Answer \(index + 1)", text: Binding(
                                            get: { question.choices.indices.contains(index) ? question.choices[index] : "" },
                                            set: { value in
                                                if question.choices.indices.contains(index) { question.choices[index] = value }
                                            }
                                        ))
                                        .textFieldStyle(.roundedBorder)
                                        Button {
                                            guard question.choices.count > 2, question.choices.indices.contains(index) else { return }
                                            question.choices.remove(at: index)
                                            if question.correctIndex == index {
                                                question.correctIndex = 0
                                            } else if question.correctIndex > index {
                                                question.correctIndex -= 1
                                            }
                                        } label: {
                                            Image(systemName: "minus.circle")
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(question.choices.count <= 2)
                                        .help("Remove answer")
                                    }
                                }
                                TextField("Explanation", text: $question.explanation).textFieldStyle(.roundedBorder)
                                HStack {
                                    Button("Add Answer") { question.choices.append("") }
                                        .disabled(question.choices.count >= 6)
                                    Spacer()
                                    Button("Delete Question", role: .destructive) {
                                        let id = question.id
                                        draft.lesson.questions.removeAll { $0.id == id }
                                    }
                                }
                            }
                            .padding(4)
                        }
                    }
                }
            }
            Text("Changing the audio or completion requirements resets progress for this lesson and dependent lessons.")
                .font(.caption).foregroundColor(.secondary)
            if let localError { Text(localError).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save") {
                    do {
                        var lesson = draft.lesson
                        let parsedStart = try AudioToolText.parse(start)
                        let parsedEnd = try AudioToolText.parse(end)
                        if trackID == lesson.audio.trackID &&
                            abs(parsedStart - lesson.audio.start) <= 0.001 &&
                            abs(parsedEnd - lesson.audio.end) <= 0.001 {
                            guard let track = player.library.first(where: { $0.id == trackID }) else {
                                throw AudioToolError.invalid("Choose audio from the library")
                            }
                            _ = try lesson.audio.validate(in: [track])
                        } else {
                            lesson.audio = try audioToolEditedSegment(player: player, original: lesson.audio,
                                trackID: trackID, start: start, end: end)
                        }
                        if model.saveLesson(lesson, in: draft.courseID) {
                            close()
                        } else {
                            localError = model.errorText
                        }
                    } catch {
                        localError = error.localizedDescription
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 680, height: 680)
        .onAppear {
            trackID = draft.lesson.audio.trackID
            start = audioToolTimeField(draft.lesson.audio.start)
            end = audioToolTimeField(draft.lesson.audio.end)
        }
    }
}
