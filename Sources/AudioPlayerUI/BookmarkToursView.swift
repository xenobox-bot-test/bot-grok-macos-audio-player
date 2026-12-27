import SwiftUI
import AudioPlayerCore

struct BookmarkTourNoteDraft: Identifiable {
    var id: UUID { bookmarkID }
    var tourID: UUID
    var bookmarkID: UUID
    var title: String
    var original: String
    var text: String
}

struct BookmarkTourRecapSource: Identifiable {
    let id: UUID
    var sessionID: UUID? = nil
}

struct BookmarkTourDeletedRecapsMenu: View {
    @ObservedObject var tours: BookmarkTourModel
    @ObservedObject var recaps: BookmarkTourRecapModel
    let open: (UUID) -> Void

    private var deleted: [BookmarkTourSessionRecap] {
        var seen = Set<UUID>()
        return recaps.allSessions.filter {
            tours.saved.tour($0.tourID) == nil && seen.insert($0.tourID).inserted
        }
    }

    var body: some View {
        if !deleted.isEmpty {
            Menu("Deleted Tour Recaps") {
                ForEach(deleted) { session in
                    Button(session.tourName) { open(session.tourID) }
                }
            }
            .fixedSize()
        }
    }
}

struct BookmarkToursView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var tours: BookmarkTourModel
    let onClose: () -> Void

    @State private var search = ""
    @State private var newName = ""
    @State private var chosen: [UUID] = []
    @State private var pickerSearch = ""
    @State private var showsPicker = false
    @State private var rename = ""
    @State private var includeNotes = true
    @State private var noteDraft: BookmarkTourNoteDraft?
    @State private var followUpSource: BookmarkTour?
    @State private var autoplaySource: BookmarkTour?
    @State private var recapSource: BookmarkTourRecapSource?
    @State private var confirmsDelete = false
    @State private var confirmsRecover = false

    private var tour: BookmarkTour? { tours.saved.selected }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Bookmark Tours").font(.title2)
                Spacer()
                Button("Done", action: onClose)
                    .keyboardShortcut(.cancelAction)
            }
            BookmarkTourRecoveryBanner(
                player: player,
                tours: tours,
                openRecap: { recap in
                    recapSource = BookmarkTourRecapSource(id: recap.tourID, sessionID: recap.id)
                },
                onResumed: { id in
                    autoplaySource = tours.saved.tour(id)
                }
            )
            if let error = tours.errorText {
                HStack(alignment: .top) {
                    Text(error).foregroundColor(.red)
                    Spacer()
                    if tours.loadFailed {
                        Button("Try Again") { tours.reload() }
                        Button("Recover…") { confirmsRecover = true }
                    } else {
                        Button("Dismiss") { tours.errorText = nil }
                    }
                }
            } else if let status = tours.statusText {
                Text(status).font(.caption).foregroundColor(.secondary)
            }
            HStack {
                if !tours.saved.tours.isEmpty {
                    Picker("Tour", selection: Binding<UUID?>(
                        get: { tour?.id },
                        set: { id in
                            tours.change(nil) { $0.selectedTourID = id }
                            search = ""
                            chosen = []
                            rename = tours.saved.selected?.name ?? ""
                        }
                    )) {
                        ForEach(tours.saved.tours) { value in
                            Text(value.name).tag(Optional(value.id))
                        }
                    }
                }
                Spacer()
                BookmarkTourDeletedRecapsMenu(tours: tours, recaps: tours.recaps) { id in
                    recapSource = BookmarkTourRecapSource(id: id)
                }
                Button(showsPicker ? "Close Bookmark Picker" : "Choose Bookmarks…") {
                    showsPicker.toggle()
                    chosen = []
                }
            }
            .disabled(tours.loadFailed)
            if showsPicker {
                picker
            }
            if let tour {
                tourContent(tour)
            } else {
                Text("Create a tour from your bookmarks to listen through them in your own order and continue later.")
                    .foregroundColor(.secondary)
                if !showsPicker {
                    Button("Choose Bookmarks for a New Tour") { showsPicker = true }
                        .disabled(tours.loadFailed || player.bookmarkStore.bookmarks.isEmpty)
                }
                Spacer()
            }
        }
        .padding()
        .frame(minWidth: 720, minHeight: 540)
        .onAppear { rename = tour?.name ?? "" }
        .onChange(of: tour?.id) { _ in rename = tour?.name ?? "" }
        .sheet(item: $noteDraft) { draft in
            BookmarkTourNoteEditor(tours: tours, draft: draft)
        }
        .sheet(item: $autoplaySource) { source in
            BookmarkTourAutoplayView(player: player, tours: tours, tour: source)
        }
        .sheet(item: $recapSource) { source in
            BookmarkTourRecapSheet(
                player: player,
                tours: tours,
                tourID: source.id,
                sessionID: source.sessionID,
                onClose: { recapSource = nil },
                onFollowUpCreated: {
                    search = ""
                    chosen = []
                    showsPicker = false
                    rename = tours.saved.selected?.name ?? ""
                    recapSource = nil
                }
            )
        }
        .sheet(item: $followUpSource) { source in
            BookmarkTourFollowUpView(player: player, tours: tours, source: source) {
                search = ""
                chosen = []
                showsPicker = false
                rename = tours.saved.selected?.name ?? ""
            }
        }
        .confirmationDialog("Delete this bookmark tour?", isPresented: $confirmsDelete) {
            Button("Delete Tour", role: .destructive) {
                if let id = tour?.id {
                    tours.change("Deleted bookmark tour") { try $0.delete(id) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The bookmarks themselves will remain in your library.")
        }
        .confirmationDialog("Recover bookmark tours?", isPresented: $confirmsRecover) {
            Button("Back Up and Recover", role: .destructive) { tours.recover() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("If the saved tours cannot be read, a backup will be kept and an empty list will be created.")
        }
    }

    private var picker: some View {
        let tokens = pickerSearch.split(whereSeparator: { $0.isWhitespace }).map { BookmarkTourState.key(String($0)) }
        let entries = AllBookmarksLog.sorted(player.allBookmarksEntries, by: .trackThenTime).filter { entry in
            let text = BookmarkTourState.key([
                entry.bookmark.title, entry.bookmark.note ?? "",
                entry.displayTrackTitle, entry.showName ?? ""
            ].joined(separator: "\n"))
            return tokens.allSatisfy { text.contains($0) }
        }
        let existing = Set(tour?.items.map { $0.bookmarkID } ?? [])
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Search bookmarks", text: $pickerSearch)
                    .textFieldStyle(.roundedBorder)
                Button("Select All Shown") {
                    for entry in entries where !chosen.contains(entry.id) && chosen.count < 200 {
                        chosen.append(entry.id)
                    }
                }
                .disabled(entries.isEmpty)
                Button("Clear Selection") { chosen = [] }
                    .disabled(chosen.isEmpty)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if entries.isEmpty {
                        Text("No bookmarks match this search.").foregroundColor(.secondary)
                    }
                    ForEach(entries) { entry in
                        Toggle(isOn: Binding(
                            get: { chosen.contains(entry.id) },
                            set: { include in
                                if include {
                                    if !chosen.contains(entry.id) { chosen.append(entry.id) }
                                } else {
                                    chosen.removeAll { $0 == entry.id }
                                }
                            }
                        )) {
                            HStack {
                                Text(entry.bookmark.title)
                                Text("\(player.allBookmarksTrackText(entry)), \(AllBookmarksLog.clock(entry.bookmark.time))")
                                    .font(.caption).foregroundColor(.secondary)
                                if existing.contains(entry.id) {
                                    Text("In current tour").font(.caption).foregroundColor(.secondary)
                                }
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                }
            }
            .frame(height: 150)
            HStack {
                TextField("New tour name", text: $newName)
                    .textFieldStyle(.roundedBorder)
                Button("Create Tour (\(chosen.count))") {
                    if tours.create(name: newName, bookmarkIDs: chosen, player: player) != nil {
                        newName = ""
                        chosen = []
                        showsPicker = false
                        search = ""
                    }
                }
                .disabled(chosen.isEmpty || BookmarkTour.clean(newName).isEmpty)
                if let tour {
                    Button("Add to Current Tour") {
                        if tours.add(bookmarkIDs: chosen, to: tour.id, player: player) {
                            chosen = []
                            showsPicker = false
                        }
                    }
                    .disabled(chosen.isEmpty || chosen.contains(where: { existing.contains($0) }))
                }
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(6)
        .disabled(tours.loadFailed)
    }

    @ViewBuilder
    private func tourContent(_ tour: BookmarkTour) -> some View {
        let all = tours.stops(for: tour, player: player)
        let shown = BookmarkTourState.visible(all, filter: tour.filter, search: search)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Tour name", text: $rename)
                    .textFieldStyle(.roundedBorder)
                Button("Rename") {
                    tours.update(tour.id, status: "Renamed bookmark tour") {
                        $0.name = BookmarkTour.clean(rename)
                    }
                }
                .disabled(BookmarkTour.clean(rename).isEmpty || BookmarkTour.clean(rename) == tour.name)
                Stepper("Start \(tour.leadIn) seconds before bookmark", value: Binding(
                    get: { tours.saved.tour(tour.id)?.leadIn ?? 0 },
                    set: { value in tours.update(tour.id) { $0.leadIn = value } }
                ), in: 0...30)
                Button("Delete Tour…", role: .destructive) { confirmsDelete = true }
            }
            ProgressView(value: tour.progress)
            HStack {
                Text("Reviewed \(tour.reviewedCount) of \(tour.items.count). Not reviewed: \(tour.pendingCount).")
                    .font(.caption)
                Spacer()
                Button(tour.reviewedCount == 0 && tour.currentBookmarkID == tour.items.first?.bookmarkID
                       ? "Start Tour" : "Continue Tour") {
                    tours.resume(tour.id, player: player)
                }
                .disabled(!all.contains { $0.isAvailable && $0.item.status == .pending })
                Button("Restart Tour") {
                    tours.update(tour.id, status: "Restarted bookmark tour") { $0.restart() }
                }
                .disabled(tour.items.isEmpty)
                if all.contains(where: { !$0.isAvailable }) {
                    Button("Remove Unavailable") { tours.removeUnavailable(from: tour.id, player: player) }
                }
            }
            HStack {
                if let parentID = tour.followUpOf {
                    if let parent = tours.saved.tour(parentID) {
                        Button("Back to \(parent.name)") {
                            if tours.selectRelatedTour(parent.id) { search = "" }
                        }
                    } else {
                        Text("The original tour was deleted").font(.caption).foregroundColor(.secondary)
                    }
                }
                let children = tours.saved.tours.filter { $0.followUpOf == tour.id }
                if !children.isEmpty {
                    Menu("Open Follow-up Tour") {
                        ForEach(children) { child in
                            Button(child.name) {
                                if tours.selectRelatedTour(child.id) { search = "" }
                            }
                        }
                    }
                    .fixedSize()
                }
                Spacer()
                Button("Autoplay…") {
                    tours.errorText = nil
                    autoplaySource = tour
                }
                .disabled(tour.items.isEmpty)
                Button("Session History…") {
                    recapSource = BookmarkTourRecapSource(id: tour.id)
                }
                Button("Create Follow-up Tour…") {
                    tours.errorText = nil
                    followUpSource = tour
                }
                .disabled(tour.items.isEmpty)
            }
            HStack {
                TextField("Search this tour", text: $search)
                    .textFieldStyle(.roundedBorder)
                Picker("Show", selection: Binding(
                    get: { tours.saved.tour(tour.id)?.filter ?? .all },
                    set: { value in tours.update(tour.id) { $0.filter = value } }
                )) {
                    ForEach(BookmarkTourFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .frame(maxWidth: 220)
                Toggle("Include notes in export", isOn: $includeNotes)
                    .toggleStyle(.checkbox)
                Button("Export…") {
                    if let url = SpeakerToolExportPanel.choose(name: "Bookmark Tour") {
                        tours.export(tour.id, to: url, search: search, includeNotes: includeNotes, player: player)
                    }
                }
                .disabled(shown.isEmpty)
            }
        }
        .disabled(tours.loadFailed)

        List {
            if shown.isEmpty {
                Text(tour.items.isEmpty
                     ? "This tour is empty. Choose bookmarks to add stops."
                     : "No stops match these filters.")
                    .foregroundColor(.secondary)
            }
            ForEach(shown) { stop in
                stopRow(stop, tour: tour)
            }
        }
        .disabled(tours.loadFailed)
    }

    private func stopRow(_ stop: BookmarkTourStop, tour: BookmarkTour) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("\(stop.position). \(stop.title)")
                    .font(tour.currentBookmarkID == stop.id ? .body.bold() : .body)
                if tour.currentBookmarkID == stop.id {
                    Text("Current").font(.caption).foregroundColor(.accentColor)
                }
                Spacer()
                Button("Play") { tours.play(stop.id, in: tour.id, player: player) }
                    .disabled(!stop.isAvailable)
                Button {
                    tours.update(tour.id) { try $0.move(stop.id, by: -1) }
                } label: {
                    Image(systemName: "arrow.up")
                }
                .help("Move up")
                .accessibilityLabel("Move up")
                .disabled(stop.position == 1)
                Button {
                    tours.update(tour.id) { try $0.move(stop.id, by: 1) }
                } label: {
                    Image(systemName: "arrow.down")
                }
                .help("Move down")
                .accessibilityLabel("Move down")
                .disabled(stop.position == tour.items.count)
                Button("Remove") {
                    tours.update(tour.id, status: "Removed stop") { try $0.remove([stop.id]) }
                }
            }
            if let entry = stop.entry {
                Text("\(player.allBookmarksTrackText(entry)), \(AllBookmarksLog.clock(entry.bookmark.time))")
                    .font(.caption).foregroundColor(.secondary)
                if let note = entry.bookmark.note, !note.isEmpty {
                    Text(note).font(.caption)
                }
            }
            if let problem = stop.problem {
                Text(problem).font(.caption).foregroundColor(.red)
            }
            HStack {
                Picker("Status", selection: Binding(
                    get: {
                        tours.saved.tour(tour.id)?.items.first(where: { $0.id == stop.id })?.status ?? .pending
                    },
                    set: { value in tours.update(tour.id) { try $0.setStatus(value, for: stop.id) } }
                )) {
                    ForEach(BookmarkTourItemStatus.allCases) { status in
                        Text(status.title).tag(status)
                    }
                }
                .frame(maxWidth: 240)
                Toggle("Listen again", isOn: Binding(
                    get: {
                        tours.saved.tour(tour.id)?.items.first(where: { $0.id == stop.id })?.listenAgain == true
                    },
                    set: { value in
                        tours.update(tour.id) { try $0.setListenAgain(value, for: stop.id) }
                    }
                ))
                .toggleStyle(.checkbox)
                if !stop.item.reflection.isEmpty {
                    Text(stop.item.reflection).font(.caption).lineLimit(3)
                }
                Spacer()
                Button(stop.item.reflection.isEmpty ? "Add Tour Note…" : "Edit Tour Note…") {
                    noteDraft = BookmarkTourNoteDraft(
                        tourID: tour.id,
                        bookmarkID: stop.id,
                        title: stop.title,
                        original: stop.item.reflection,
                        text: stop.item.reflection
                    )
                }
            }
        }
        .padding(.vertical, 3)
    }
}

struct BookmarkTourNoteEditor: View {
    @ObservedObject var tours: BookmarkTourModel
    @State var draft: BookmarkTourNoteDraft
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(draft.title).font(.headline)
            TextEditor(text: Binding(
                get: { draft.text },
                set: { value in
                    draft.text = value
                    tours.autoplay.updateEditorNoteDraft(
                        tourID: draft.tourID,
                        stopID: draft.bookmarkID,
                        original: draft.original,
                        text: value
                    )
                }
            ))
                .frame(minHeight: 140)
            Text("\(draft.text.count) / 1,000 characters")
                .font(.caption).foregroundColor(.secondary)
            if let error {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") {
                    tours.autoplay.clearEditorNoteDraft(stopID: draft.bookmarkID)
                    dismiss()
                }
                Button("Save Note") {
                    let value = draft
                    if tours.update(value.tourID, status: "Saved tour note", {
                        try $0.setReflection(value.text, for: value.bookmarkID, expected: value.original)
                    }) {
                        tours.autoplay.clearEditorNoteDraft(stopID: value.bookmarkID)
                        dismiss()
                    } else {
                        error = tours.errorText ?? "Could not save this tour note"
                    }
                }
                .disabled(draft.text.trimmingCharacters(in: .whitespacesAndNewlines).count > 1000)
            }
        }
        .padding(20)
        .frame(minWidth: 440)
        .onDisappear {
            tours.autoplay.clearEditorNoteDraft(stopID: draft.bookmarkID)
        }
    }
}
