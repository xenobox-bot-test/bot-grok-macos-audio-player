import SwiftUI
import AudioPlayerCore

struct ShowPriorityView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Show Priorities")
                    .font(.title2)
                Spacer()
                Button("Done", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
            .padding()

            VStack(alignment: .leading, spacing: 8) {
                Text(model.showPrioritySummaryText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("showPrioritySummary")

                HStack {
                    Picker("Tier", selection: $model.showPriorityTierFilter) {
                        ForEach(ShowPriorityTierFilter.allCases) { filter in
                            Text(filter.title).tag(filter)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("showPriorityTierFilter")

                    TextField("Search shows", text: $model.showPrioritySearchText)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 200)
                        .accessibilityIdentifier("showPrioritySearchField")
                }

                HStack {
                    Picker("Budget", selection: Binding(
                        get: { model.showPriorities.durationBudget },
                        set: { model.setShowPriorityDurationBudget($0) }
                    )) {
                        ForEach(ShowPriorityDurationBudget.allCases) { budget in
                            Text(budget.title).tag(budget)
                        }
                    }
                    .frame(width: 170)
                    .accessibilityIdentifier("showPriorityBudgetPicker")

                    Toggle("In-progress first", isOn: Binding(
                        get: { model.showPriorities.preferInProgressFirst },
                        set: { model.setShowPriorityPreferInProgressFirst($0) }
                    ))
                    .toggleStyle(.checkbox)
                    .accessibilityIdentifier("showPriorityInProgressToggle")

                    Spacer()

                    Button("Reset All", role: .destructive) {
                        model.resetAllShowPriorities()
                    }
                    .disabled(!model.canResetShowPriorities)
                    .accessibilityIdentifier("showPriorityResetButton")
                }

                HStack {
                    Button("Play Priority Queue") {
                        model.playShowPriorityQueue()
                    }
                    .disabled(!model.canApplyShowPriorityQueue)
                    .accessibilityIdentifier("showPriorityPlayButton")

                    Button("Replace Up Next") {
                        model.replaceUpNextWithShowPriorityQueue()
                    }
                    .disabled(!model.canApplyShowPriorityQueue)
                    .accessibilityIdentifier("showPriorityReplaceButton")

                    Button("Add to Up Next") {
                        model.addShowPriorityQueueToUpNext()
                    }
                    .disabled(!model.canApplyShowPriorityQueue)
                    .accessibilityIdentifier("showPriorityAddButton")

                    Spacer()
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 8)

            if let error = model.showPriorityErrorText {
                Text(error)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.bottom, 4)
                    .accessibilityIdentifier("showPriorityError")
            }

            if let status = model.showPriorityStatusText {
                Text(status)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.bottom, 4)
                    .accessibilityIdentifier("showPriorityStatus")
            }

            List(model.visibleShowPriorityRows) { row in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.showName)
                            .lineLimit(1)
                        Text(ShowPriorityLog.rowDetailText(for: row))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("Priority", selection: Binding(
                        get: { row.tier },
                        set: { model.setShowPriorityTier($0, forShow: row.showKey, showName: row.showName) }
                    )) {
                        ForEach(ShowPriorityTier.allCases) { tier in
                            Text(tier.title).tag(tier)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 120)
                    .accessibilityIdentifier("showPriorityTier-\(row.showKey)")

                    Picker("Cap", selection: Binding(
                        get: { row.maxEpisodes },
                        set: { model.setShowPriorityMaxEpisodes($0, forShow: row.showKey, showName: row.showName) }
                    )) {
                        ForEach(ShowPriorityLog.episodeCapChoices, id: \.self) { cap in
                            Text(ShowPriorityLog.capTitle(cap)).tag(cap)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 80)
                    .accessibilityIdentifier("showPriorityCap-\(row.showKey)")

                    Picker("Order", selection: Binding(
                        get: { row.order },
                        set: { model.setShowPriorityOrder($0, forShow: row.showKey, showName: row.showName) }
                    )) {
                        ForEach(ShowPriorityEpisodeOrder.allCases) { order in
                            Text(order.title).tag(order)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 115)
                    .accessibilityIdentifier("showPriorityOrder-\(row.showKey)")

                    if row.isMissingFromLibrary {
                        Button("Remove") {
                            model.removeShowPriorityRule(forShow: row.showKey)
                        }
                        .accessibilityIdentifier("showPriorityRemove-\(row.showKey)")
                    }
                }
                .padding(.vertical, 2)
            }
            .accessibilityIdentifier("showPriorityList")
        }
        .frame(minWidth: 700, minHeight: 500)
    }
}
