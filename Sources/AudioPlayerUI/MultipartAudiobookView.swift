import SwiftUI
import AudioPlayerCore

struct MultipartAudiobookLauncherButton: View {
    @ObservedObject var player: PlayerViewModel
    @State private var presented = false

    var body: some View {
        Button {
            player.chapterPlaylists.audiobooks.connect(player: player)
            presented = true
        } label: {
            Label("Audiobooks", systemImage: "books.vertical")
        }
        .help("Listen to several audio files as one audiobook")
        .accessibilityIdentifier("openMultipartAudiobooks")
        .sheet(isPresented: $presented) {
            MultipartAudiobookView(player: player, model: player.chapterPlaylists.audiobooks,
                                   close: { presented = false })
        }
    }
}

private struct AudiobookPickerRequest: Identifiable {
    let id = UUID()
    let bookID: UUID?
}

private struct AudiobookPartDraft: Identifiable {
    let id: UUID
    let bookID: UUID
    var title: String
    var start: String
    var end: String
    var split: String
    var secondTitle: String
}

private struct AudiobookBookmarkDraft: Identifiable {
    let bookID: UUID
    var bookmark: AudiobookBookmark
    var time: String
    var id: UUID { bookmark.id }
}

struct MultipartAudiobookView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: MultipartAudiobookModel
    let close: () -> Void

    @State private var picker: AudiobookPickerRequest?
    @State private var partDraft: AudiobookPartDraft?
    @State private var bookmarkDraft: AudiobookBookmarkDraft?
    @State private var name = ""
    @State private var author = ""
    @State private var jump = ""
    @State private var bookmarkTitle = ""
    @State private var bookmarkNote = ""
    @State private var minutes = 30.0
    @State private var speed = 1.0
    @State private var tab = 0
    @State private var confirmingDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Audiobooks").font(.title2.weight(.semibold))
                Spacer()
                Button("Undo") { model.undo() }.disabled(!model.canUndo)
                Button("Import…") {
                    if let url = audioToolOpenJSONPanel() { model.importBook(from: url) }
                }.disabled(model.loadFailed)
                Button("New Audiobook") { picker = AudiobookPickerRequest(bookID: nil) }
                    .disabled(model.loadFailed || player.library.isEmpty)
                Button("Done", action: close).keyboardShortcut(.cancelAction)
            }
            AudioToolMessages(error: model.errorText, status: model.statusText, loadFailed: model.loadFailed,
                              retry: { model.reload() }, recover: { model.recoverUnreadableData() },
                              dismiss: { model.dismissError() })
            HSplitView {
                List {
                    ForEach(model.state.books) { book in
                        Button {
                            model.select(book.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(book.name)
                                    .fontWeight(model.state.selectedID == book.id ? .semibold : .regular)
                                Text("\(book.parts.count) parts, \(Int(book.progress * 100))%")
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
                    if let book = model.state.selected {
                        detail(book).disabled(model.loadFailed)
                    } else {
                        Text("Combine several recordings into an audiobook with one continuous timeline")
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(minWidth: 560, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(16)
        .frame(minWidth: 860, idealWidth: 980, minHeight: 600, idealHeight: 700)
        .onAppear { syncDetails() }
        .onChange(of: model.state.selectedID) { _ in syncDetails() }
        .sheet(item: $picker) { request in
            AudiobookTrackPicker(player: player, model: model, bookID: request.bookID,
                                 close: { picker = nil })
        }
        .sheet(item: $partDraft) { draft in
            AudiobookPartEditor(player: player, model: model, draft: draft, close: { partDraft = nil })
        }
        .sheet(item: $bookmarkDraft) { draft in
            AudiobookBookmarkEditor(model: model, draft: draft, close: { bookmarkDraft = nil })
        }
    }

    private func syncDetails() {
        name = model.state.selected?.name ?? ""
        author = model.state.selected?.author ?? ""
        jump = ""
        bookmarkTitle = ""
        bookmarkNote = ""
    }

    private func detail(_ book: MultipartAudiobook) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Audiobook name", text: $name).textFieldStyle(.roundedBorder)
                TextField("Author", text: $author).textFieldStyle(.roundedBorder)
                Button("Save Details") {
                    if model.edit(book.id, { value in
                        value.name = try AudioToolText.name(name, label: "audiobook name")
                        value.author = AudioToolText.clean(author)
                    }) { syncDetails() }
                }
                Menu("More") {
                    Button("Export Audiobook…") {
                        if let url = audioToolSavePanel(name: book.name, extension: "json") {
                            model.export(book.id, to: url, portable: true)
                        }
                    }
                    Button("Export Contents and Bookmarks…") {
                        if let url = audioToolSavePanel(name: book.name, extension: "txt") {
                            model.export(book.id, to: url, portable: false)
                        }
                    }
                    Divider()
                    Button("Delete Audiobook", role: .destructive) { confirmingDelete = true }
                }
            }
            playback(book)
            Picker("View", selection: $tab) {
                Text("Parts").tag(0)
                Text("Bookmarks").tag(1)
                Text("Listening Plan").tag(2)
            }
            .pickerStyle(.segmented)
            switch tab {
            case 1: bookmarks(book)
            case 2: plan(book)
            default: parts(book)
            }
        }
        .padding(.leading, 10)
        .confirmationDialog("Delete this audiobook?", isPresented: $confirmingDelete) {
            Button("Delete Audiobook", role: .destructive) { model.delete(book.id) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The original audio files will remain in your library.")
        }
    }

    private func playback(_ book: MultipartAudiobook) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(book.finished ? "Finished" : (book.currentPart?.title ?? "No audio"))
                .font(.headline)
            ProgressView(value: book.progress)
            HStack {
                Text("\(AudioToolText.format(book.globalPosition)) of \(AudioToolText.format(book.duration))")
                Spacer()
                Text("\(AudioToolText.format(book.remaining)) remaining")
            }
            .font(.caption.monospacedDigit())
            HStack {
                Button("Back 30 Seconds") { model.skip(book.id, by: -30) }
                if model.activeID == book.id {
                    Button(model.isPlaying ? "Pause" : "Resume") { model.togglePause() }
                    Button("Stop") { model.stop() }
                } else {
                    Button(book.finished ? "Play Again" : "Play") { model.play(book.id) }
                }
                Button("Forward 30 Seconds") { model.skip(book.id, by: 30) }
                Spacer()
                Toggle("Stop After Each Part", isOn: Binding(
                    get: { book.stopAtEndOfPart },
                    set: { value in model.edit(book.id, undo: false) { $0.stopAtEndOfPart = value } }
                ))
            }
            .disabled(book.parts.isEmpty)
            HStack {
                TextField("Go to time in the whole audiobook", text: $jump)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { go(book) }
                Button("Go") { go(book) }
            }
            .disabled(book.parts.isEmpty)
        }
    }

    private func go(_ book: MultipartAudiobook) {
        do {
            let time = try AudioToolText.parse(jump)
            if model.seek(book.id, to: time) { jump = "" }
        } catch {
            model.report(error)
        }
    }

    private func parts(_ book: MultipartAudiobook) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button("Add Audio…") { picker = AudiobookPickerRequest(bookID: book.id) }
                Button("Sort by Title") { model.edit(book.id, stopping: true) { $0.sortNaturally() } }
                    .disabled(book.parts.count < 2)
                Spacer()
            }
            if book.parts.isEmpty {
                Text("Add audio to continue this audiobook").foregroundColor(.secondary)
                Spacer()
            } else {
                List {
                    ForEach(Array(book.parts.enumerated()), id: \.element.id) { index, part in
                        HStack {
                            Button {
                                model.seek(book.id, to: book.offset(of: index))
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(index + 1). \(part.title)")
                                        .fontWeight(book.currentPartID == part.id ? .semibold : .regular)
                                    Text("\(AudioToolText.format(book.offset(of: index))), length \(AudioToolText.format(part.audio.duration))")
                                        .font(.caption).foregroundColor(.secondary)
                                    if let reason = model.unavailableReason(part) {
                                        Text(reason).font(.caption).foregroundColor(.red)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Button("Edit") {
                                partDraft = AudiobookPartDraft(
                                    id: part.id, bookID: book.id, title: part.title,
                                    start: audioToolTimeField(part.audio.start),
                                    end: audioToolTimeField(part.audio.end),
                                    split: audioToolTimeField(book.currentPartID == part.id ? book.position :
                                        part.audio.start + part.audio.duration / 2),
                                    secondTitle: String((part.title + " continued").prefix(200))
                                )
                            }
                            Menu("Actions") {
                                Button("Move Up") {
                                    model.edit(book.id, stopping: true) { try $0.move(part.id, by: -1) }
                                }.disabled(index == 0)
                                Button("Move Down") {
                                    model.edit(book.id, stopping: true) { try $0.move(part.id, by: 1) }
                                }.disabled(index == book.parts.count - 1)
                                Button("Merge with Next") {
                                    model.edit(book.id, stopping: true) { try $0.mergeWithNext(part.id) }
                                }.disabled(index == book.parts.count - 1)
                                Menu("Replace Audio") {
                                    ForEach(player.library) { track in
                                        Button(track.title) {
                                            model.replaceAudio(part.id, with: track.id, in: book.id)
                                        }
                                    }
                                }
                                Divider()
                                Button("Remove Part and Its Bookmarks", role: .destructive) {
                                    model.edit(book.id, stopping: true) { try $0.remove(part.id) }
                                }
                            }
                            .fixedSize()
                        }
                    }
                }
            }
        }
    }

    private func bookmarks(_ book: MultipartAudiobook) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Bookmark title", text: $bookmarkTitle).textFieldStyle(.roundedBorder)
            TextField("Note", text: $bookmarkNote).textFieldStyle(.roundedBorder)
            Button("Bookmark Current Position") {
                if model.addBookmark(to: book.id, title: bookmarkTitle, note: bookmarkNote) {
                    bookmarkTitle = ""
                    bookmarkNote = ""
                }
            }
            .disabled(book.parts.isEmpty || AudioToolText.clean(bookmarkTitle).isEmpty)
            List {
                ForEach(book.orderedBookmarks) { bookmark in
                    HStack(alignment: .top) {
                        Button {
                            model.openBookmark(bookmark.id, in: book.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(AudioToolText.format(book.globalPosition(of: bookmark) ?? 0))  \(bookmark.title)")
                                if !bookmark.note.isEmpty {
                                    Text(bookmark.note).font(.caption).foregroundColor(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Button("Edit") {
                            bookmarkDraft = AudiobookBookmarkDraft(
                                bookID: book.id, bookmark: bookmark, time: audioToolTimeField(bookmark.time)
                            )
                        }
                        Button("Delete") {
                            model.edit(book.id) { $0.bookmarks.removeAll { $0.id == bookmark.id } }
                        }
                    }
                }
            }
        }
    }

    private func plan(_ book: MultipartAudiobook) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Stepper("\(Int(minutes)) minutes per session", value: $minutes, in: 5...600, step: 5)
                Picker("Estimated speed", selection: $speed) {
                    ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0], id: \.self) { value in
                        Text(String(format: "%.2gx", value)).tag(value)
                    }
                }
            }
            switch Result(catching: { try book.sessions(minutes: minutes, speed: speed) }) {
            case .success(let sessions):
                if sessions.isEmpty {
                    Text(book.finished ? "You have finished this audiobook" : "Add audio to plan listening sessions")
                        .foregroundColor(.secondary)
                    Spacer()
                } else {
                    Text("\(sessions.count) sessions remain at the estimated speed")
                        .foregroundColor(.secondary)
                    List(sessions) { session in
                        HStack {
                            Text("Session \(session.id)")
                            Spacer()
                            Text("\(AudioToolText.format(session.start)) to \(AudioToolText.format(session.end))")
                                .monospacedDigit()
                            Button("Go to Start") { model.seek(book.id, to: session.start) }
                        }
                    }
                }
            case .failure(let error):
                Text(error.localizedDescription).foregroundColor(.red)
                Spacer()
            }
        }
    }
}

private struct AudiobookTrackPicker: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: MultipartAudiobookModel
    let bookID: UUID?
    let close: () -> Void
    @State private var name = ""
    @State private var author = ""
    @State private var search = ""
    @State private var selected: [UUID] = []
    @State private var localError: String?

    private var visible: [AudioTrack] {
        let query = AudioToolText.clean(search)
        return player.library.filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) ||
                ($0.album?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(bookID == nil ? "New Audiobook" : "Add Audio").font(.title2)
            if bookID == nil {
                TextField("Audiobook name", text: $name).textFieldStyle(.roundedBorder)
                TextField("Author", text: $author).textFieldStyle(.roundedBorder)
            }
            TextField("Search recordings or albums", text: $search).textFieldStyle(.roundedBorder)
            HStack {
                Button("Select Shown Recordings") {
                    for track in visible where track.duration >= 0.1 && !selected.contains(track.id) {
                        selected.append(track.id)
                    }
                }
                Button("Clear Selection") { selected = [] }
                Spacer()
                Text("\(selected.count) selected")
            }
            List(visible) { track in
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
                    Text("\(track.title) (\(AudioToolText.format(track.duration)))")
                }
                .disabled(track.duration < 0.1)
            }
            Text("Recordings are added in the order you select them.").font(.caption).foregroundColor(.secondary)
            if let localError { Text(localError).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button(bookID == nil ? "Create" : "Add") {
                    let success: Bool
                    if let bookID {
                        success = model.add(selected, to: bookID)
                    } else {
                        success = model.create(name: name, author: author, trackIDs: selected) != nil
                    }
                    if success { close() } else { localError = model.errorText }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selected.isEmpty || (bookID == nil && AudioToolText.clean(name).isEmpty) || model.loadFailed)
            }
        }
        .padding(18)
        .frame(width: 600, height: 560)
    }
}

private struct AudiobookPartEditor: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: MultipartAudiobookModel
    @State var draft: AudiobookPartDraft
    let close: () -> Void
    @State private var localError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit Audiobook Part").font(.title2)
            TextField("Part title", text: $draft.title).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Start in source audio", text: $draft.start)
                TextField("End in source audio", text: $draft.end)
            }.textFieldStyle(.roundedBorder)
            Button("Save Title and Range") {
                do {
                    let start = try AudioToolText.parse(draft.start)
                    let end = try AudioToolText.parse(draft.end)
                    let book = model.state.books.first(where: { $0.id == draft.bookID })
                    guard let part = book?.parts.first(where: { $0.id == draft.id }) else {
                        throw AudioToolError.invalid("This audiobook part no longer exists")
                    }
                    let adjustedEnd: TimeInterval
                    if draft.end == audioToolTimeField(part.audio.end) ||
                        (end > part.audio.end && end - part.audio.end <= 0.001) {
                        adjustedEnd = part.audio.end
                    } else {
                        adjustedEnd = end
                    }
                    let adjustedStart = draft.start == audioToolTimeField(part.audio.start) ||
                        abs(start - part.audio.start) <= 0.001 ? part.audio.start : start
                    let playerLibrary = player.library
                    finish(model.edit(draft.bookID, stopping: true) { book in
                        try book.trim(draft.id, title: draft.title, start: adjustedStart, end: adjustedEnd)
                        let i = try book.index(of: draft.id)
                        _ = try book.parts[i].audio.validate(in: playerLibrary)
                    })
                } catch {
                    localError = error.localizedDescription
                }
            }
            Divider()
            Text("Split this part").font(.headline)
            TextField("Split time in source audio", text: $draft.split).textFieldStyle(.roundedBorder)
            TextField("Title of the second part", text: $draft.secondTitle).textFieldStyle(.roundedBorder)
            Button("Split") {
                do {
                    let time = try AudioToolText.parse(draft.split)
                    finish(model.edit(draft.bookID, stopping: true) {
                        try $0.split(draft.id, at: time, secondTitle: draft.secondTitle)
                    })
                } catch {
                    localError = error.localizedDescription
                }
            }
            if let localError { Text(localError).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
            }
        }
        .padding(18)
        .frame(width: 520)
    }

    private func finish(_ success: Bool) {
        if success { close() } else { localError = model.errorText }
    }
}

private struct AudiobookBookmarkEditor: View {
    @ObservedObject var model: MultipartAudiobookModel
    @State var draft: AudiobookBookmarkDraft
    let close: () -> Void
    @State private var localError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit Bookmark").font(.title2)
            TextField("Title", text: $draft.bookmark.title).textFieldStyle(.roundedBorder)
            if let book = model.state.books.first(where: { $0.id == draft.bookID }) {
                Picker("Part", selection: $draft.bookmark.partID) {
                    ForEach(book.parts) { part in
                        Text(part.title).tag(part.id)
                    }
                }
            }
            TextField("Time in source audio", text: $draft.time).textFieldStyle(.roundedBorder)
            TextEditor(text: $draft.bookmark.note).frame(height: 120)
            if let localError { Text(localError).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save") {
                    do {
                        var bookmark = draft.bookmark
                        let parsed = try AudioToolText.parse(draft.time)
                        if abs(parsed - bookmark.time) > 0.001 { bookmark.time = parsed }
                        if model.edit(draft.bookID, { try $0.saveBookmark(bookmark) }) {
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
        .frame(width: 500)
    }
}
