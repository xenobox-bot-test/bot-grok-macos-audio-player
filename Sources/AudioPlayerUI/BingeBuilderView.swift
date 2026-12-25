import SwiftUI
import AudioPlayerCore

struct BingeBuilderView: View {
    @ObservedObject var model: PlayerViewModel
    let onDismiss: () -> Void
    @State private var customLimitText = ""

    var body: some View {
        let plan = model.bingePlan
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Show Binge Builder")
                        .font(.title2.weight(.semibold))
                    Text(model.bingeSummaryText)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("bingeSummaryText")
                }
                Spacer()
                Button("Copy Binge") { model.copyBingePlan() }
                    .disabled(!model.canQueueBinge)
                    .accessibilityIdentifier("bingeCopyButton")
                Button("Add to Up Next") { _ = model.addBingeToUpNext() }
                    .disabled(!model.canQueueBinge)
                    .accessibilityIdentifier("bingeAddToUpNextButton")
                Button("Replace Up Next") { _ = model.replaceUpNextWithBinge() }
                    .disabled(!model.canQueueBinge)
                    .accessibilityIdentifier("bingeReplaceUpNextButton")
                Button("Play Binge") { _ = model.playBinge() }
                    .disabled(!model.canQueueBinge)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("bingePlayButton")
                Button("Reset Order") { _ = model.resetBingeManualOrder() }
                    .disabled(!model.bingeUsesManualOrder)
                    .accessibilityIdentifier("bingeResetOrderButton")
                Button("Done") { onDismiss() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("bingeDoneButton")
            }

            if let error = model.bingeBuilderErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("bingeErrorText")
            } else if let status = model.bingeBuilderStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("bingeStatusText")
            }

            HStack(spacing: 12) {
                Picker("Show", selection: Binding(
                    get: { plan.selectedShowKey ?? "" },
                    set: { model.selectBingeShow($0.isEmpty ? nil : $0) }
                )) {
                    ForEach(plan.shows) { show in
                        Text(show.menuTitle).tag(show.showKey)
                    }
                }
                .frame(maxWidth: 300)
                .accessibilityIdentifier("bingeShowPicker")

                Picker("Include", selection: Binding(
                    get: { model.bingeBuilderPreferences.scope },
                    set: { model.setBingeScope($0) }
                )) {
                    ForEach(BingeScope.allCases) { scope in
                        Text(scope.title).tag(scope)
                    }
                }
                .frame(maxWidth: 200)
                .accessibilityIdentifier("bingeScopePicker")

                Picker("Order", selection: Binding(
                    get: { model.bingeBuilderPreferences.order },
                    set: { model.setBingeOrder($0) }
                )) {
                    ForEach(BingeOrder.allCases) { order in
                        Text(order.title).tag(order)
                    }
                }
                .frame(maxWidth: 200)
                .accessibilityIdentifier("bingeOrderPicker")
            }

            HStack(spacing: 12) {
                Picker("Start From", selection: Binding(
                    get: { plan.startFromTrackID?.uuidString ?? "" },
                    set: { model.setBingeStartFrom(trackID: UUID(uuidString: $0)) }
                )) {
                    Text("Beginning").tag("")
                    ForEach(plan.startChoices) { choice in
                        Text("[\(choice.numberLabel)] \(choice.title)").tag(choice.trackID.uuidString)
                    }
                }
                .frame(maxWidth: 360)
                .accessibilityIdentifier("bingeStartFromPicker")

                Picker("Limit", selection: Binding(
                    get: { model.bingeBuilderPreferences.episodeLimit },
                    set: { _ = model.setBingeEpisodeLimit($0) }
                )) {
                    ForEach(limitOptions, id: \.self) { limit in
                        Text(BingeQueueBuilder.limitTitle(limit)).tag(limit)
                    }
                }
                .frame(maxWidth: 180)
                .accessibilityIdentifier("bingeLimitPicker")

                TextField("Custom limit", text: $customLimitText)
                    .frame(width: 100)
                    .onSubmit { applyCustomLimit() }
                    .accessibilityIdentifier("bingeCustomLimitField")
                Button("Set Limit") { applyCustomLimit() }
                    .accessibilityIdentifier("bingeSetLimitButton")
            }

            if let progress = model.bingeProgressText {
                VStack(alignment: .leading, spacing: 4) {
                    Text(progress)
                        .font(.callout)
                        .accessibilityIdentifier("bingeProgressText")
                    ProgressView(value: model.bingeProgressFraction)
                        .accessibilityIdentifier("bingeProgressBar")
                }
            }

            HStack(spacing: 12) {
                Text("Order in use: \(model.bingeOrderText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("bingeOrderInUseText")
                if let excluded = model.bingeExcludedText {
                    Text(excluded)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("bingeExcludedText")
                    Button("Restore Excluded") { _ = model.restoreExcludedBingeEpisodes() }
                        .accessibilityIdentifier("bingeRestoreExcludedButton")
                }
            }

            if let numbering = model.bingeNumberingText {
                Text(numbering)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("bingeNumberingText")
            }
            if let gaps = model.bingeGapText {
                Label(gaps, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("bingeGapText")
            }

            List {
                ForEach(Array(plan.episodes.enumerated()), id: \.element.id) { index, episode in
                    HStack(spacing: 10) {
                        Text("\(index + 1)")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 24, alignment: .trailing)
                        Text(episode.numberLabel)
                            .font(.caption.weight(.semibold))
                            .frame(width: 56, alignment: .leading)
                        Image(systemName: episode.status.badgeSystemImage)
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(episode.title)
                            Text("\(episode.status.title), \(model.bingeRemainingText(for: episode))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Up") { _ = model.moveBingeEpisodeUp(trackID: episode.trackID) }
                            .buttonStyle(.borderless)
                            .disabled(!model.canMoveBingeEpisodeUp(trackID: episode.trackID))
                            .accessibilityIdentifier("bingeMoveUpButton-\(episode.trackID.uuidString)")
                        Button("Down") { _ = model.moveBingeEpisodeDown(trackID: episode.trackID) }
                            .buttonStyle(.borderless)
                            .disabled(!model.canMoveBingeEpisodeDown(trackID: episode.trackID))
                            .accessibilityIdentifier("bingeMoveDownButton-\(episode.trackID.uuidString)")
                        Button("Exclude") { _ = model.excludeBingeEpisode(trackID: episode.trackID) }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("bingeExcludeButton-\(episode.trackID.uuidString)")
                        Button("Start Here") { model.setBingeStartFrom(trackID: episode.trackID) }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("bingeStartHereButton-\(episode.trackID.uuidString)")
                        Button("Play") { _ = model.playBingeEpisode(trackID: episode.trackID) }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("bingePlayEpisodeButton-\(episode.trackID.uuidString)")
                    }
                    .accessibilityIdentifier("bingeEpisodeRow-\(episode.trackID.uuidString)")
                }
            }
            .overlay {
                if plan.episodes.isEmpty {
                    Text(plan.shows.isEmpty ? "Import podcast episodes to build a binge" : "No episodes match this binge filter")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("bingeEmptyText")
                }
            }

            if !plan.excludedEpisodes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Excluded Episodes")
                        .font(.headline)
                    ForEach(plan.excludedEpisodes) { episode in
                        HStack(spacing: 10) {
                            Text(episode.numberLabel)
                                .font(.caption.weight(.semibold))
                                .frame(width: 56, alignment: .leading)
                            Text(episode.title)
                            Text(episode.status.title)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Include") { _ = model.includeBingeEpisode(trackID: episode.trackID) }
                                .buttonStyle(.borderless)
                                .accessibilityIdentifier("bingeIncludeButton-\(episode.trackID.uuidString)")
                        }
                        .accessibilityIdentifier("bingeExcludedRow-\(episode.trackID.uuidString)")
                    }
                }
                .accessibilityIdentifier("bingeExcludedSection")
            }
        }
        .padding(20)
        .frame(minWidth: 760, minHeight: 520)
    }

    private var limitOptions: [Int] {
        let current = model.bingeBuilderPreferences.episodeLimit
        var options = BingeQueueBuilder.limitChoices
        if !options.contains(current) {
            options.append(current)
            options.sort()
        }
        return options
    }

    private func applyCustomLimit() {
        if model.applyBingeEpisodeLimitText(customLimitText) {
            customLimitText = ""
        }
    }
}
