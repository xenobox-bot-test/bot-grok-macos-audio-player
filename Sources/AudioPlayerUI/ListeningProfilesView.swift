import SwiftUI
import AudioPlayerCore

struct ListeningProfilesSidebarSection: View {
    @ObservedObject var model: PlayerViewModel

    var body: some View {
        Section("Modes") {
            Label(model.listeningProfilesSidebarTitle, systemImage: "slider.horizontal.3")
                .tag(LibrarySidebarSelection.listeningProfiles)
                .accessibilityIdentifier("sidebarListeningProfilesRow")
        }
    }
}

struct ListeningProfilesView: View {
    @ObservedObject var model: PlayerViewModel
    @Binding var editorTarget: ListeningProfileEditorTarget?
    @State private var profilePendingDeletion: UUID?

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            statusBanner
            activeProfileBanner
            if model.visibleListeningProfiles.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text(model.listeningProfilesEmptyText)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    if model.listeningProfiles.isEmpty {
                        Button("Add Starter Profiles") {
                            model.installBuiltInListeningProfiles()
                        }
                        .accessibilityIdentifier("installStarterProfilesButton")
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(model.visibleListeningProfiles) { profile in
                        profileRow(profile)
                    }
                }
            }
        }
        .navigationTitle("Listening Profiles")
        .sheet(item: $editorTarget) { target in
            ListeningProfileEditorSheet(model: model, target: target) {
                editorTarget = nil
            }
        }
        .confirmationDialog(
            "Delete this listening profile?",
            isPresented: Binding(
                get: { profilePendingDeletion != nil },
                set: { if !$0 { profilePendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Profile", role: .destructive) {
                if let id = profilePendingDeletion {
                    model.deleteListeningProfile(id: id)
                }
                profilePendingDeletion = nil
            }
            Button("Cancel", role: .cancel) {
                profilePendingDeletion = nil
            }
        }
    }

    private var headerBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                TextField("Search profiles", text: $model.listeningProfileSearchText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("listeningProfilesSearchField")
                Button {
                    model.installBuiltInListeningProfiles()
                } label: {
                    Label("Starters", systemImage: "sparkles")
                }
                .help("Add built-in Commute, Deep Focus, Bedtime, and Quick Catch-Up profiles")
                Button {
                    model.openListeningProfileEditor()
                } label: {
                    Label("New Profile", systemImage: "plus")
                }
                .accessibilityIdentifier("newListeningProfileButton")
            }
            HStack {
                Text("Current: \(model.currentListeningProfileSettings.summaryText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if model.canRevertListeningProfile {
                    Button("Revert Previous") {
                        model.revertToSettingsBeforeProfile()
                    }
                    .font(.caption)
                    .accessibilityIdentifier("revertListeningProfileButton")
                }
            }
        }
        .padding(10)
    }

    @ViewBuilder
    private var statusBanner: some View {
        if let error = model.listeningProfileErrorText {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Text(error)
                    .font(.caption)
                Spacer()
                Button("Dismiss") { model.clearListeningProfileStatus() }
                    .buttonStyle(.borderless)
                    .font(.caption)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.red.opacity(0.1))
        } else if let status = model.listeningProfileStatusText {
            HStack {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text(status)
                    .font(.caption)
                Spacer()
                Button("Dismiss") { model.clearListeningProfileStatus() }
                    .buttonStyle(.borderless)
                    .font(.caption)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.green.opacity(0.08))
        }
    }

    @ViewBuilder
    private var activeProfileBanner: some View {
        if let active = model.activeListeningProfile {
            HStack(spacing: 8) {
                Image(systemName: active.icon.systemImage)
                    .foregroundStyle(.blue)
                Text("Active profile: \(active.name)")
                    .font(.caption.weight(.medium))
                Spacer()
                if model.canRevertListeningProfile {
                    Button("Revert") {
                        model.revertToSettingsBeforeProfile()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.blue.opacity(0.08))
        }
    }

    private func profileRow(_ profile: ListeningProfile) -> some View {
        let isActive = model.activeListeningProfileID == profile.id
        return HStack(alignment: .center, spacing: 10) {
            Image(systemName: profile.icon.systemImage)
                .foregroundStyle(isActive ? .blue : .secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(profile.name)
                        .font(.headline)
                    if profile.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                    if isActive {
                        Text("Active")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.blue.opacity(0.15))
                            .foregroundStyle(.blue)
                            .clipShape(Capsule())
                    }
                }
                Text(profile.settings.summaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            HStack(spacing: 6) {
                Button("Apply") {
                    model.applyListeningProfile(id: profile.id)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button {
                    model.toggleListeningProfilePinned(id: profile.id)
                } label: {
                    Image(systemName: profile.isPinned ? "pin.slash" : "pin")
                }
                .buttonStyle(.borderless)
                .help(profile.isPinned ? "Unpin Profile" : "Pin Profile")

                Button {
                    model.duplicateListeningProfile(id: profile.id)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .help("Duplicate Profile")

                Button {
                    model.openListeningProfileEditor(existingProfileID: profile.id)
                } label: {
                    Image(systemName: "pencil")
                }
                .buttonStyle(.borderless)
                .help("Edit Profile")

                Button(role: .destructive) {
                    profilePendingDeletion = profile.id
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Delete Profile")
            }
        }
        .padding(.vertical, 4)
    }
}

struct ListeningProfileEditorSheet: View {
    @ObservedObject var model: PlayerViewModel
    let target: ListeningProfileEditorTarget
    let onDismiss: () -> Void

    @State private var name: String
    @State private var icon: ListeningProfileIcon
    @State private var isPinned: Bool
    @State private var playbackRate: Double
    @State private var volume: Double
    @State private var stereoBalance: Double
    @State private var backwardSkipSeconds: Int
    @State private var forwardSkipSeconds: Int
    @State private var silenceSkippingEnabled: Bool
    @State private var crossfadeEnabled: Bool
    @State private var crossfadeLength: TrackCrossfadeLength
    @State private var enableSleepTimer: Bool
    @State private var sleepMinutesText: String

    init(model: PlayerViewModel, target: ListeningProfileEditorTarget, onDismiss: @escaping () -> Void) {
        self.model = model
        self.target = target
        self.onDismiss = onDismiss
        let existing = target.existingProfileID.flatMap { model.listeningProfile(id: $0) }
        let initial = existing?.settings ?? model.currentListeningProfileSettings
        _name = State(initialValue: existing?.name ?? "")
        _icon = State(initialValue: existing?.icon ?? .headphones)
        _isPinned = State(initialValue: existing?.isPinned ?? false)
        _playbackRate = State(initialValue: Double(initial.playbackRate))
        _volume = State(initialValue: Double(initial.volume))
        _stereoBalance = State(initialValue: Double(initial.stereoBalance))
        _backwardSkipSeconds = State(initialValue: initial.backwardSkipSeconds)
        _forwardSkipSeconds = State(initialValue: initial.forwardSkipSeconds)
        _silenceSkippingEnabled = State(initialValue: initial.silenceSkippingEnabled)
        _crossfadeEnabled = State(initialValue: initial.crossfadeEnabled)
        _crossfadeLength = State(initialValue: initial.crossfadeLength)
        _enableSleepTimer = State(initialValue: initial.sleepTimerMinutes != nil)
        _sleepMinutesText = State(initialValue: String(initial.sleepTimerMinutes ?? 30))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(target.existingProfileID == nil ? "New Listening Profile" : "Edit Listening Profile")
                    .font(.headline)
                Spacer()
                Button("Load Current") {
                    let current = model.currentListeningProfileSettings
                    playbackRate = Double(current.playbackRate)
                    volume = Double(current.volume)
                    stereoBalance = Double(current.stereoBalance)
                    backwardSkipSeconds = current.backwardSkipSeconds
                    forwardSkipSeconds = current.forwardSkipSeconds
                    silenceSkippingEnabled = current.silenceSkippingEnabled
                    crossfadeEnabled = current.crossfadeEnabled
                    crossfadeLength = current.crossfadeLength
                    enableSleepTimer = current.sleepTimerMinutes != nil
                    if let mins = current.sleepTimerMinutes {
                        sleepMinutesText = String(mins)
                    }
                }
                .font(.caption)
            }

            TextField("Profile name", text: $name)
                .textFieldStyle(.roundedBorder)

            HStack {
                Picker("Icon", selection: $icon) {
                    ForEach(ListeningProfileIcon.allCases) { item in
                        Label(item.title, systemImage: item.systemImage).tag(item)
                    }
                }
                Toggle("Pin to top", isOn: $isPinned)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Playback Speed: \(TimeFormatting.rateLabel(PlaybackRate(Float(playbackRate))))")
                    .font(.caption)
                Slider(value: $playbackRate, in: 0.5...2.0, step: 0.05)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Volume: \(Int((volume * 100).rounded()))%")
                    .font(.caption)
                Slider(value: $volume, in: 0.0...1.0, step: 0.05)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Stereo Balance: \(StereoBalance.label(Float(stereoBalance)))")
                    .font(.caption)
                Slider(value: $stereoBalance, in: -1.0...1.0, step: 0.1)
            }

            HStack {
                Picker("Skip Back", selection: $backwardSkipSeconds) {
                    ForEach(SkipInterval.presets, id: \.self) { sec in
                        Text("\(sec)s").tag(sec)
                    }
                }
                Picker("Skip Forward", selection: $forwardSkipSeconds) {
                    ForEach(SkipInterval.presets, id: \.self) { sec in
                        Text("\(sec)s").tag(sec)
                    }
                }
            }

            Toggle("Enable Silence Skipping", isOn: $silenceSkippingEnabled)

            HStack {
                Toggle("Enable Crossfade", isOn: $crossfadeEnabled)
                if crossfadeEnabled {
                    Picker("Length", selection: $crossfadeLength) {
                        ForEach(TrackCrossfadeLength.allCases, id: \.self) { len in
                            Text(len.title).tag(len)
                        }
                    }
                }
            }

            HStack {
                Toggle("Start Sleep Timer", isOn: $enableSleepTimer)
                if enableSleepTimer {
                    TextField("Minutes", text: $sleepMinutesText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 70)
                    Text("minutes")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let error = model.listeningProfileErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel") { onDismiss() }
                Button(target.existingProfileID == nil ? "Create Profile" : "Save Profile") {
                    let sleepMins: Int?
                    if enableSleepTimer {
                        sleepMins = Int(sleepMinutesText.trimmingCharacters(in: .whitespaces)) ?? -1
                    } else {
                        sleepMins = nil
                    }
                    let settings = ListeningProfileSettings(
                        playbackRate: Float(playbackRate),
                        volume: Float(volume),
                        stereoBalance: Float(stereoBalance),
                        backwardSkipSeconds: backwardSkipSeconds,
                        forwardSkipSeconds: forwardSkipSeconds,
                        silenceSkippingEnabled: silenceSkippingEnabled,
                        crossfadeEnabled: crossfadeEnabled,
                        crossfadeLength: crossfadeLength,
                        sleepTimerMinutes: sleepMins
                    )
                    let succeeded: Bool
                    if let existingID = target.existingProfileID {
                        succeeded = model.updateListeningProfile(
                            id: existingID,
                            name: name,
                            icon: icon,
                            settings: settings,
                            isPinned: isPinned
                        )
                    } else {
                        succeeded = model.createListeningProfile(
                            name: name,
                            icon: icon,
                            settings: settings,
                            isPinned: isPinned
                        ) != nil
                    }
                    if succeeded {
                        onDismiss()
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 460)
    }
}
