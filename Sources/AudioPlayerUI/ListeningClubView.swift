import SwiftUI
import AudioPlayerCore

struct ListeningClubLauncherButton: View {
    @ObservedObject var player: PlayerViewModel
    @State private var presented = false

    var body: some View {
        Button {
            player.chapterPlaylists.listeningClubs.connect(player: player)
            presented = true
        } label: {
            Label("Listening Clubs", systemImage: "person.3")
        }
        .help("Choose episodes and discuss them with other listeners")
        .accessibilityIdentifier("openListeningClubs")
        .sheet(isPresented: $presented) {
            ListeningClubView(player: player, model: player.chapterPlaylists.listeningClubs,
                              close: { presented = false })
        }
    }
}

private struct ListeningClubMeetingDraft: Identifiable {
    let clubID: UUID
    var meeting: ListeningClubMeeting
    var id: UUID { meeting.id }
}

struct ListeningClubView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: ListeningClubModel
    let close: () -> Void

    @State private var creating = false
    @State private var newName = ""
    @State private var firstMember = ""
    @State private var tab = 0
    @State private var confirmingDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Listening Clubs").font(.title2.weight(.semibold))
                Spacer()
                Button("Undo") { model.undo() }.disabled(!model.canUndo)
                Button("Import…") {
                    if let url = audioToolOpenJSONPanel() { model.importClub(from: url) }
                }.disabled(model.loadFailed)
                Button("New Club") {
                    newName = ""
                    firstMember = ""
                    creating = true
                }.disabled(model.loadFailed)
                Button("Done", action: close).keyboardShortcut(.cancelAction)
            }
            AudioToolMessages(error: model.errorText, status: model.statusText, loadFailed: model.loadFailed,
                              retry: { model.reload() }, recover: { model.recoverUnreadableData() },
                              dismiss: { model.dismissError() })
            HSplitView {
                List {
                    ForEach(model.state.clubs) { club in
                        Button {
                            model.select(club.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(club.name)
                                    .fontWeight(model.state.selectedID == club.id ? .semibold : .regular)
                                Text("\(club.members.count) members, \(club.episodes.count) episodes")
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
                    if let club = model.state.selected {
                        detail(club)
                            .id(club.id)
                            .disabled(model.loadFailed)
                    } else {
                        Text("Create a listening club to vote on episodes and share a discussion")
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(minWidth: 580, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(16)
        .frame(minWidth: 880, idealWidth: 1020, minHeight: 620, idealHeight: 740)
        .sheet(isPresented: $creating) {
            VStack(alignment: .leading, spacing: 12) {
                Text("New Listening Club").font(.title2)
                TextField("Club name", text: $newName).textFieldStyle(.roundedBorder)
                TextField("Your name", text: $firstMember).textFieldStyle(.roundedBorder)
                if let error = model.errorText { Text(error).foregroundColor(.red) }
                HStack {
                    Spacer()
                    Button("Cancel") { creating = false }.keyboardShortcut(.cancelAction)
                    Button("Create") {
                        if model.create(name: newName, firstMember: firstMember) != nil { creating = false }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(AudioToolText.clean(newName).isEmpty || AudioToolText.clean(firstMember).isEmpty)
                }
            }
            .padding(18)
            .frame(width: 440)
        }
    }

    private func detail(_ club: ListeningClub) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(club.name).font(.headline)
                Spacer()
                Picker("Listening as", selection: Binding<UUID?>(
                    get: { club.activeMemberID },
                    set: { value in
                        if let value, value != club.activeMemberID {
                            model.switchMember(value, in: club.id)
                        }
                    }
                )) {
                    ForEach(club.members) { member in
                        Text(member.name).tag(Optional(member.id))
                    }
                }
                .frame(maxWidth: 280)
                Menu("Club") {
                    Button("Export Club Backup…") {
                        if let url = audioToolSavePanel(name: club.name, extension: "json") {
                            model.export(club.id, to: url, portable: true)
                        }
                    }
                    Button("Export Discussion Report…") {
                        if let url = audioToolSavePanel(name: club.name, extension: "txt") {
                            model.export(club.id, to: url, portable: false)
                        }
                    }
                    Toggle("Hide Spoilers", isOn: Binding(
                        get: { club.hideSpoilers },
                        set: { value in model.edit(club.id) { $0.hideSpoilers = value } }
                    ))
                    Divider()
                    Button("Delete Club", role: .destructive) { confirmingDelete = true }
                }.fixedSize()
            }
            Picker("View", selection: $tab) {
                Text("Episodes").tag(0)
                Text("Listen and Discuss").tag(1)
                Text("Meetings").tag(2)
                Text("Members").tag(3)
            }
            .pickerStyle(.segmented)
            switch tab {
            case 1:
                if let episode = club.episode(club.selectedEpisodeID) {
                    ListeningClubDiscussion(player: player, model: model, club: club, episode: episode)
                        .id("\(episode.id.uuidString)-\(club.activeMemberID?.uuidString ?? "")")
                } else {
                    Text("Nominate an episode to start listening").foregroundColor(.secondary)
                    Spacer()
                }
            case 2:
                ListeningClubMeetings(model: model, club: club)
            case 3:
                ListeningClubMembers(model: model, club: club)
            default:
                episodes(club)
            }
        }
        .padding(.leading, 10)
        .confirmationDialog("Delete this listening club?", isPresented: $confirmingDelete) {
            Button("Delete Club", role: .destructive) { model.delete(club.id) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All members, discussions and meetings in this club will be deleted.")
        }
    }

    private func episodes(_ club: ListeningClub) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Menu("Nominate Episode") {
                    ForEach(player.library) { track in
                        Button(track.title) { model.nominate(track.id, in: club.id) }
                            .disabled(track.duration < 0.1 || club.episodes.contains(where: { $0.audio.trackID == track.id }))
                    }
                }
                .disabled(player.library.isEmpty)
                Button("Choose Top-Voted Episode") {
                    model.edit(club.id) { try $0.chooseNextEpisode() }
                }
                .disabled(club.rankedNominations.isEmpty)
                Spacer()
            }
            if club.episodes.isEmpty {
                Text("Nominate recordings from your library. Each member can vote for their favorites.")
                    .foregroundColor(.secondary)
                Spacer()
            } else {
                List {
                    if let current = club.currentEpisode {
                        Section("Current Selection") {
                            episodeRow(current, club: club)
                        }
                    }
                    Section("Nominations") {
                        ForEach(club.rankedNominations) { episode in
                            episodeRow(episode, club: club)
                        }
                    }
                    let archived = club.episodes.filter(\.archived)
                    if !archived.isEmpty {
                        Section("Archive") {
                            ForEach(archived) { episode in
                                episodeRow(episode, club: club)
                            }
                        }
                    }
                }
            }
        }
    }

    private func episodeRow(_ episode: ListeningClubEpisode, club: ListeningClub) -> some View {
        HStack {
            Button {
                if model.edit(club.id, undo: false, { $0.selectedEpisodeID = episode.id }) {
                    tab = 1
                }
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(episode.audio.sourceTitle).fontWeight(.medium)
                    Text("\(episode.voters.count) votes, nominated by \(club.memberName(episode.nominatedBy))")
                        .font(.caption).foregroundColor(.secondary)
                    Text("\(club.completedCount(episode.id)) of \(club.members.count) members finished")
                        .font(.caption).foregroundColor(.secondary)
                    if let reason = model.unavailableReason(episode) {
                        Text(reason).font(.caption).foregroundColor(.red)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !episode.scheduled && !episode.archived {
                let voted = club.activeMemberID.map { episode.voters.contains($0) } ?? false
                Button(voted ? "Remove Vote" : "Vote") {
                    model.edit(club.id, undo: false) { try $0.toggleVote(episode.id) }
                }
            }
            Menu("Actions") {
                if !episode.scheduled && !episode.archived {
                    Button("Make Current Selection") {
                        model.edit(club.id) { try $0.chooseNextEpisode(episode.id) }
                    }
                }
                if episode.archived {
                    Button("Return to Nominations") {
                        model.edit(club.id) { try $0.restoreEpisode(episode.id) }
                    }
                } else {
                    Button("Archive") { model.edit(club.id) { try $0.archive(episode.id) } }
                }
                Menu("Replace Audio") {
                    ForEach(player.library) { track in
                        Button(track.title) { model.replaceAudio(episode.id, with: track.id, in: club.id) }
                    }
                }
                Divider()
                Button("Remove Episode and Discussion", role: .destructive) {
                    model.edit(club.id, stopping: true) { try $0.removeEpisode(episode.id) }
                }
            }.fixedSize()
        }
    }
}

private struct ListeningClubDiscussion: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: ListeningClubModel
    let club: ListeningClub
    let episode: ListeningClubEpisode

    @State private var comment = ""
    @State private var replyTo: UUID?
    @State private var editingComment: UUID?
    @State private var reveal = false

    private var progress: ListeningClubProgress {
        club.listeningProgress(member: club.activeMemberID, episode: episode.id) ??
            ListeningClubProgress(memberID: club.activeMemberID ?? UUID(), episode: episode)
    }

    private var active: Bool {
        model.activeID == club.id && model.activeEpisodeID == episode.id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(episode.audio.sourceTitle).font(.title3.weight(.semibold))
            if let reason = model.unavailableReason(episode) {
                Label(reason, systemImage: "exclamationmark.triangle").foregroundColor(.red)
            }
            HStack {
                Text(AudioToolText.format(progress.position)).monospacedDigit()
                Slider(value: Binding(
                    get: { progress.position },
                    set: { value in
                        let upper = max(episode.audio.start, episode.audio.end - 0.01)
                        model.seek(episode.id, in: club.id, to: min(max(value, episode.audio.start), upper))
                    }
                ), in: episode.audio.start...episode.audio.end)
                Text(AudioToolText.format(episode.audio.end)).monospacedDigit()
            }
            HStack {
                if active {
                    Button(model.isPlaying ? "Pause" : "Resume") { model.togglePause() }
                    Button("Stop") { model.stop() }
                } else {
                    Button("Play") { model.play(episode.id, in: club.id) }
                    Button("Start Over") { model.play(episode.id, in: club.id, at: episode.audio.start) }
                }
                Spacer()
                if progress.completed {
                    Picker("Rating", selection: Binding(
                        get: { progress.rating },
                        set: { value in model.edit(club.id) { try $0.rate(episode.id, rating: value) } }
                    )) {
                        Text("No rating").tag(0)
                        ForEach(1...5, id: \.self) { value in
                            Text("\(value)").tag(value)
                        }
                    }.frame(width: 160)
                } else {
                    Button("Mark as Finished") {
                        model.edit(club.id, stopping: active, undo: false) { value in
                            guard let member = value.activeMemberID else {
                                throw AudioToolError.invalid("Choose an active club member")
                            }
                            try value.updateProgress(member: member, episode: episode.id,
                                                     time: episode.audio.end, completed: true)
                        }
                    }
                }
            }
            DisclosureGroup("Members' Progress") {
                ForEach(club.members) { member in
                    let value = club.listeningProgress(member: member.id, episode: episode.id)
                    HStack {
                        Text(member.name)
                        Spacer()
                        Text(value?.completed == true ? "Finished" :
                                AudioToolText.format((value?.position ?? episode.audio.start) - episode.audio.start))
                            .foregroundColor(.secondary)
                    }
                    .font(.caption)
                }
            }
            Divider()
            let visible = club.visibleComments(for: episode.id, reveal: reveal)
            let total = club.comments.filter { $0.episodeID == episode.id }.count
            HStack {
                Text("Discussion").font(.headline)
                Spacer()
                if total > visible.count {
                    Button("Reveal \(total - visible.count) Hidden Comments") { reveal = true }
                } else if reveal {
                    Button("Hide Spoilers") { reveal = false }
                }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(visible.filter { $0.replyTo == nil }) { root in
                        VStack(alignment: .leading, spacing: 5) {
                            commentRow(root)
                            ForEach(visible.filter { $0.replyTo == root.id }) { reply in
                                commentRow(reply).padding(.leading, 20)
                            }
                        }
                        Divider()
                    }
                }
            }
            if replyTo != nil || editingComment != nil {
                HStack {
                    Text(editingComment != nil ? "Editing your comment" : "Replying to a comment")
                        .font(.caption).foregroundColor(.secondary)
                    Spacer()
                    Button("Cancel") { clearEditor() }
                }
            }
            HStack {
                TextField(replyTo == nil ? "Comment at \(AudioToolText.format(progress.position))" : "Write a reply",
                          text: $comment)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { send() }
                Button(editingComment == nil ? "Send" : "Save") { send() }
                    .disabled(AudioToolText.clean(comment).isEmpty)
            }
        }
    }

    private func commentRow(_ value: ListeningClubComment) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(club.memberName(value.memberID)).fontWeight(.medium)
                Button(AudioToolText.format(value.time)) {
                    let time = min(value.time, max(episode.audio.start, episode.audio.end - 0.01))
                    model.play(episode.id, in: club.id, at: time)
                }
                .buttonStyle(.link)
                Spacer()
                if value.replyTo == nil {
                    Button("Reply") {
                        editingComment = nil
                        replyTo = value.id
                        comment = ""
                    }.buttonStyle(.borderless)
                }
                if value.memberID == club.activeMemberID {
                    Button("Edit") {
                        replyTo = nil
                        editingComment = value.id
                        comment = value.text
                    }.buttonStyle(.borderless)
                    Button("Delete") {
                        if model.edit(club.id, { try $0.deleteComment(value.id) }) {
                            if editingComment == value.id || replyTo == value.id { clearEditor() }
                        }
                    }.buttonStyle(.borderless)
                }
            }
            .font(.caption)
            Text(value.text).textSelection(.enabled)
        }
    }

    private func send() {
        let success: Bool
        if let editingComment {
            success = model.edit(club.id) { try $0.editComment(editingComment, text: comment) }
        } else {
            success = model.edit(club.id) { value in
                let position = value.listeningProgress(member: value.activeMemberID, episode: episode.id)?.position
                    ?? episode.audio.start
                try value.addComment(episode.id, time: position, text: comment, replyTo: replyTo)
            }
        }
        if success { clearEditor() }
    }

    private func clearEditor() {
        comment = ""
        replyTo = nil
        editingComment = nil
    }
}

private struct ListeningClubMembers: View {
    @ObservedObject var model: ListeningClubModel
    let club: ListeningClub
    @State private var newName = ""
    @State private var editing: UUID?
    @State private var editedName = ""
    @State private var removing: ListeningClubMember?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("New member name", text: $newName).textFieldStyle(.roundedBorder)
                Button("Add Member") {
                    if model.edit(club.id, { try $0.addMember(newName) }) { newName = "" }
                }
                .disabled(AudioToolText.clean(newName).isEmpty || club.members.count >= 30)
            }
            List(club.members) { member in
                HStack {
                    if editing == member.id {
                        TextField("Member name", text: $editedName).textFieldStyle(.roundedBorder)
                        Button("Save") {
                            if model.edit(club.id, { try $0.renameMember(member.id, to: editedName) }) {
                                editing = nil
                            }
                        }
                        Button("Cancel") { editing = nil }
                    } else {
                        Text(member.name)
                        if club.activeMemberID == member.id {
                            Text("Current listener").font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Text("\(club.progress.filter { $0.memberID == member.id && $0.completed }.count) finished")
                            .foregroundColor(.secondary)
                        Button("Rename") {
                            editing = member.id
                            editedName = member.name
                        }
                        Button("Remove") { removing = member }
                            .disabled(club.members.count <= 1)
                    }
                }
            }
        }
        .confirmationDialog("Remove this member?", isPresented: Binding(
            get: { removing != nil },
            set: { if !$0 { removing = nil } }
        ), presenting: removing) { member in
            Button("Remove \(member.name)", role: .destructive) {
                model.edit(club.id, stopping: true) { try $0.removeMember(member.id) }
                removing = nil
            }
            Button("Cancel", role: .cancel) { removing = nil }
        } message: { _ in
            Text("This member's progress and comments will be removed.")
        }
    }
}

private struct ListeningClubMeetings: View {
    @ObservedObject var model: ListeningClubModel
    let club: ListeningClub
    @State private var draft: ListeningClubMeetingDraft?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Spacer()
                Button("Schedule Meeting") {
                    if let episode = club.episode(club.selectedEpisodeID) ?? club.episodes.first {
                        draft = ListeningClubMeetingDraft(
                            clubID: club.id,
                            meeting: ListeningClubMeeting(episodeID: episode.id,
                                                          date: Date().addingTimeInterval(86400), agenda: "")
                        )
                    }
                }
                .disabled(club.episodes.isEmpty)
            }
            if club.meetings.isEmpty {
                Text("Schedule a meeting to discuss an episode").foregroundColor(.secondary)
                Spacer()
            } else {
                List(club.meetings.sorted { $0.date < $1.date }) { meeting in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(club.episode(meeting.episodeID)?.audio.sourceTitle ?? "Missing episode")
                                .fontWeight(.medium)
                            Spacer()
                            Button("Edit") { draft = ListeningClubMeetingDraft(clubID: club.id, meeting: meeting) }
                            Button("Delete") {
                                model.edit(club.id) { $0.meetings.removeAll { $0.id == meeting.id } }
                            }
                        }
                        Text(meeting.date, format: .dateTime.year().month().day().hour().minute())
                            .foregroundColor(.secondary)
                        if !meeting.agenda.isEmpty { Text(meeting.agenda) }
                        HStack {
                            Toggle("Attending", isOn: Binding(
                                get: { club.activeMemberID.map { meeting.attendees.contains($0) } ?? false },
                                set: { _ in model.edit(club.id, undo: false) { try $0.toggleAttendance(meeting.id) } }
                            ))
                            Spacer()
                            Text(meeting.attendees.isEmpty ? "No attendees yet" :
                                    meeting.attendees.map { club.memberName($0) }.joined(separator: ", "))
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
        .sheet(item: $draft) { value in
            ListeningClubMeetingEditor(model: model, club: club, draft: value, close: { draft = nil })
        }
    }
}

private struct ListeningClubMeetingEditor: View {
    @ObservedObject var model: ListeningClubModel
    let club: ListeningClub
    @State var draft: ListeningClubMeetingDraft
    let close: () -> Void
    @State private var localError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Club Meeting").font(.title2)
            Picker("Episode", selection: $draft.meeting.episodeID) {
                ForEach(club.episodes) { episode in
                    Text(episode.audio.sourceTitle).tag(episode.id)
                }
            }
            DatePicker("Date", selection: $draft.meeting.date)
            Text("Agenda")
            TextEditor(text: $draft.meeting.agenda).frame(height: 120)
            if let localError { Text(localError).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save") {
                    if model.edit(draft.clubID, { try $0.saveMeeting(draft.meeting) }) {
                        close()
                    } else {
                        localError = model.errorText
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 500)
    }
}
