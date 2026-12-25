import SwiftUI
import AudioPlayerCore

struct DuplicateTracksView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Duplicate Tracks")
                    .font(.title2)
                Spacer()
                Text(model.duplicateTracksSummaryText)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("duplicateTracksSummary")
                Button("Done", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
            HStack {
                TextField("Search duplicates", text: $model.duplicateTrackSearchText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("duplicateTrackSearchField")
                Toggle("Show Ignored", isOn: $model.showsIgnoredDuplicateGroups)
                    .toggleStyle(.checkbox)
                    .disabled(model.ignoredDuplicateGroupCount == 0 && !model.showsIgnoredDuplicateGroups)
                Button("Hide All Extra Copies") { model.hideAllExtraDuplicateCopies() }
                    .disabled(model.duplicateTrackGroupCount == 0)
                Button("Stop Ignoring All") { model.stopIgnoringAllDuplicateGroups() }
                    .disabled(model.ignoredDuplicateGroupIDs.isEmpty)
            }
            .padding(.horizontal)
            if let error = model.duplicateTrackErrorText {
                Text(error)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 6)
                    .accessibilityIdentifier("duplicateTrackErrorText")
            } else if let status = model.duplicateTrackStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 6)
                    .accessibilityIdentifier("duplicateTrackStatusText")
            }
            List {
                if model.visibleDuplicateTrackGroups.isEmpty {
                    Text(model.duplicateTracksEmptyText)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.visibleDuplicateTrackGroups) { group in
                        Section {
                            ForEach(group.tracks) { track in
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(model.displayTitle(for: track))
                                                .lineLimit(1)
                                            if group.keeper?.id == track.id {
                                                Text("Kept")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Text(model.duplicateTrackDetailText(track))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Button("Play") { model.playDuplicateCopy(track.id) }
                                    Button("Keep This") { model.keepDuplicateCopy(track.id, inGroup: group.id) }
                                    if group.keeper?.id != track.id, !model.isTrackHidden(track.id) {
                                        Button("Hide") { model.hideDuplicateCopy(track.id, inGroup: group.id) }
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                            HStack {
                                Button("Hide Extra Copies") { model.hideExtraDuplicateCopies(inGroup: group.id) }
                                    .disabled(model.unhiddenExtras(in: group).isEmpty)
                                Button("Unhide Copies") { model.unhideDuplicateCopies(inGroup: group.id) }
                                    .disabled(model.hiddenCopies(in: group).isEmpty)
                                Spacer()
                                if model.isDuplicateGroupIgnored(group.id) {
                                    Button("Stop Ignoring") { model.stopIgnoringDuplicateGroup(group.id) }
                                } else {
                                    Button("Ignore Group") { model.ignoreDuplicateGroup(group.id) }
                                }
                            }
                        } header: {
                            HStack {
                                Text(model.duplicateGroupTitle(group))
                                Text(group.match.title)
                                    .foregroundStyle(.secondary)
                                if model.isDuplicateGroupIgnored(group.id) {
                                    Text("Ignored")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .frame(minWidth: 640, minHeight: 440)
    }
}
