import SwiftUI
import AudioPlayerCore

public struct GuestDirectoryView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void

    @State private var selectedProfileID: UUID?
    @State private var newPersonName: String = ""
    @State private var newPersonBio: String = ""
    @State private var selectedTrackIDForLink: UUID?
    @State private var selectedRoleForLink: GuestRole = .guest
    @State private var topicNoteForLink: String = ""
    @State private var mergeTargetID: UUID?

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerBar
            controlsBar

            if let errorText = model.guestDirectoryErrorText {
                Text(errorText)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.1))
                    .cornerRadius(6)
            }

            if let statusText = model.guestDirectoryStatusText {
                Text(statusText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            if !model.guestDirectorySuggestions.isEmpty {
                suggestionsStrip
            }

            HStack(alignment: .top, spacing: 14) {
                peopleListColumn
                    .frame(width: 280)
                detailColumn
            }
        }
        .padding(18)
        .frame(minWidth: 840, minHeight: 620)
        .onAppear {
            if selectedProfileID == nil {
                selectedProfileID = model.visibleGuestSummaries.first?.id
            }
            if selectedTrackIDForLink == nil {
                selectedTrackIDForLink = model.library.first(where: { !model.isTrackHidden($0.id) })?.id
            }
        }
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Guest & Host Directory")
                    .font(.title2.bold())
                Text("Track recurring podcast guests, hosts and appearances across every show.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Copy Markdown") {
                model.copyGuestDirectoryMarkdown()
            }
            Button("Done") { onClose() }
                .keyboardShortcut(.cancelAction)
        }
    }

    private var controlsBar: some View {
        HStack(spacing: 10) {
            TextField("Search people, bio or show...", text: $model.guestDirectorySearchText)
                .textFieldStyle(.roundedBorder)
            Toggle("Favorites", isOn: Binding(
                get: { model.guestDirectoryPreferences.favoritesOnly },
                set: { model.setGuestDirectoryFavoritesOnly($0) }
            ))
            Picker("Role", selection: Binding(
                get: { model.guestDirectoryPreferences.roleFilter },
                set: { model.setGuestDirectoryRoleFilter($0) }
            )) {
                Text("All Roles").tag(GuestRole?.none)
                ForEach(GuestRole.allCases) { role in
                    Text(role.displayName).tag(GuestRole?.some(role))
                }
            }
            .frame(width: 130)
            Picker("Sort", selection: Binding(
                get: { model.guestDirectoryPreferences.sortOrder },
                set: { model.setGuestDirectorySortOrder($0) }
            )) {
                ForEach(GuestDirectorySortOrder.allCases) { order in
                    Text(order.displayName).tag(order)
                }
            }
            .frame(width: 160)
        }
    }

    private var suggestionsStrip: some View {
        GroupBox("Detected from Episode Titles & Notes") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(model.guestDirectorySuggestions.prefix(8)) { suggestion in
                        HStack(spacing: 6) {
                            Text("\(suggestion.personName) (\(suggestion.trackIDs.count))")
                                .font(.caption)
                            Button("Add") {
                                if let created = model.acceptGuestSuggestion(suggestion) {
                                    selectedProfileID = created.id
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.08))
                        .cornerRadius(6)
                    }
                }
            }
        }
    }

    private var peopleListColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            GroupBox("Add Person") {
                VStack(alignment: .leading, spacing: 6) {
                    TextField("Full Name", text: $newPersonName)
                        .textFieldStyle(.roundedBorder)
                    TextField("Short Bio (Optional)", text: $newPersonBio)
                        .textFieldStyle(.roundedBorder)
                    Button("Add to Directory") {
                        if let created = model.createGuestProfile(name: newPersonName, bio: newPersonBio) {
                            selectedProfileID = created.id
                            newPersonName = ""
                            newPersonBio = ""
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }

            GroupBox("People (\(model.visibleGuestSummaries.count))") {
                if model.visibleGuestSummaries.isEmpty {
                    Text("No matching people yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 12)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(model.visibleGuestSummaries) { summary in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 4) {
                                            Text(summary.profile.name)
                                                .font(.subheadline.weight(.medium))
                                            if summary.profile.isFavorite {
                                                Image(systemName: "star.fill")
                                                    .font(.caption2)
                                                    .foregroundStyle(.yellow)
                                            }
                                        }
                                        Text("\(summary.totalAppearances) ep • \(summary.distinctShowNames.count) show(s)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .padding(6)
                                .background(selectedProfileID == summary.id ? Color.accentColor.opacity(0.14) : Color.clear)
                                .cornerRadius(6)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    selectedProfileID = summary.id
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 310)
                }
            }
        }
    }

    private var detailColumn: some View {
        GroupBox("Profile & Appearances") {
            if let summary = model.visibleGuestSummaries.first(where: { $0.id == selectedProfileID }) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(summary.profile.name)
                                .font(.headline)
                            if let bio = summary.profile.bio {
                                Text(bio)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button(summary.profile.isFavorite ? "Unfavorite" : "Favorite") {
                            model.toggleGuestProfileFavorite(id: summary.id)
                        }
                        Button("Play Unplayed") {
                            model.playNextUnplayedForGuest(profileID: summary.id)
                        }
                        Button("Queue Unplayed") {
                            model.queueAppearancesForGuest(profileID: summary.id, unplayedOnly: true)
                        }
                        Button("Delete", role: .destructive) {
                            model.deleteGuestProfile(id: summary.id)
                            selectedProfileID = model.visibleGuestSummaries.first?.id
                        }
                    }

                    Text("Shows: \(summary.distinctShowNames.isEmpty ? "None" : summary.distinctShowNames.joined(separator: ", "))")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        Picker("Episode", selection: $selectedTrackIDForLink) {
                            ForEach(model.library.filter { !model.isTrackHidden($0.id) }) { track in
                                Text(model.displayTitle(for: track)).tag(UUID?.some(track.id))
                            }
                        }
                        .labelsHidden()
                        Picker("Role", selection: $selectedRoleForLink) {
                            ForEach(GuestRole.allCases) { role in
                                Text(role.displayName).tag(role)
                            }
                        }
                        .frame(width: 100)
                        TextField("Topic note", text: $topicNoteForLink)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 130)
                        Button("Link") {
                            if let trackID = selectedTrackIDForLink {
                                if model.addGuestAppearance(
                                    profileID: summary.id,
                                    trackID: trackID,
                                    role: selectedRoleForLink,
                                    topicNote: topicNoteForLink
                                ) {
                                    topicNoteForLink = ""
                                }
                            }
                        }
                    }

                    let otherProfiles = model.guestDirectoryPreferences.profiles.filter { $0.id != summary.id }
                    if !otherProfiles.isEmpty {
                        HStack(spacing: 8) {
                            Text("Merge into:")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Picker("Target", selection: $mergeTargetID) {
                                Text("Select person...").tag(UUID?.none)
                                ForEach(otherProfiles) { person in
                                    Text(person.name).tag(UUID?.some(person.id))
                                }
                            }
                            .labelsHidden()
                            .frame(width: 180)
                            Button("Merge") {
                                if let targetID = mergeTargetID {
                                    if model.mergeGuestProfiles(sourceID: summary.id, into: targetID) {
                                        selectedProfileID = targetID
                                        mergeTargetID = nil
                                    }
                                }
                            }
                            .disabled(mergeTargetID == nil)
                        }
                    }

                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(summary.profile.appearances) { appearance in
                                let trackTitle = model.library.first(where: { $0.id == appearance.trackID })
                                    .map { model.displayTitle(for: $0) } ?? "Removed Episode"
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(trackTitle)
                                            .font(.subheadline)
                                        HStack(spacing: 6) {
                                            Text(appearance.role.displayName)
                                                .font(.caption2)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Color.secondary.opacity(0.15))
                                                .cornerRadius(4)
                                            if let note = appearance.topicNote {
                                                Text(note)
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                    Spacer()
                                    Button("Remove") {
                                        model.removeGuestAppearance(profileID: summary.id, trackID: appearance.trackID)
                                    }
                                    .buttonStyle(.borderless)
                                    .font(.caption)
                                }
                                .padding(6)
                                .background(Color.secondary.opacity(0.06))
                                .cornerRadius(6)
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            } else {
                Text("Select or add a person to manage their podcast appearances.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
        }
    }
}
