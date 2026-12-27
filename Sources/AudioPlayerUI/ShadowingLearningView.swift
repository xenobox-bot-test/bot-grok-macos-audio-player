import SwiftUI
import AudioPlayerCore

struct ShadowingLearningView: View {
    @ObservedObject var shadowing: SpeakerShadowingModel
    @State private var days = 7
    @State private var scope: ShadowingPracticeScope = .all
    @State private var groupByEpisode = false
    @State private var limit = 10
    @State private var omitted = Set<ShadowingReviewKey>()

    private var blocked: Bool {
        shadowing.storage.loadFailed || shadowing.sourceFailed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("Period", selection: $days) {
                    Text("Last 7 days").tag(7)
                    Text("Last 14 days").tag(14)
                    Text("Last 30 days").tag(30)
                }
                .frame(maxWidth: 240)
                Spacer()
                Button("Export Learning Report…") {
                    if let url = SpeakerToolExportPanel.choose(name: "Speaker Shadowing Learning Report") {
                        _ = shadowing.exportLearningReport(days: days, to: url)
                    }
                }
                .disabled(blocked)
            }
            reportContent
        }
    }

    @ViewBuilder
    private var reportContent: some View {
        switch loadReport() {
        case .success(let report):
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if shadowing.dailyReview.session.map({ $0.isFinished && $0.focusedTitle != nil }) == true
                        || !(shadowing.dailyReview.focusedArchive ?? []).isEmpty {
                        ShadowingFocusedHistoryView(shadowing: shadowing)
                        Divider()
                    }
                    overview(report)
                    Divider()
                    ShadowingCoachingImpactView(shadowing: shadowing, report: report)
                    Divider()
                    breakdown(report)
                    Divider()
                    focusedPractice(report)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
            }
        case .failure(let error):
            Text(error.localizedDescription)
                .foregroundColor(.red)
                .frame(maxWidth: .infinity, minHeight: 100)
        }
    }

    private func loadReport() -> Result<ShadowingLearningReport, Error> {
        Result { try shadowing.learningReport(days: days) }
    }

    private func overview(_ report: ShadowingLearningReport) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 24) {
                metric("Practice attempts", "\(report.totals.attempts)")
                metric("Different cards", "\(report.uniqueCards)")
                metric("Active days", "\(report.activeDays) of \(report.days.count)")
                metric("Recall", report.totals.recallDescription)
                metric("Focused attempts", "\(report.totals.focused)")
                Spacer()
            }
            if report.totals.attempts == 0 {
                Text("No practice was recorded in this period. Rate cards in daily review or Speaker Shadowing Practice to see your progress.")
                    .foregroundColor(.secondary)
            }
            Text(comparison(report))
                .font(.caption)
                .foregroundColor(.secondary)
            chart(report)
        }
    }

    private func comparison(_ report: ShadowingLearningReport) -> String {
        let previous = "Previous \(days) days: \(report.previous.attempts) attempts, recall \(report.previous.recallDescription)"
        guard let change = report.recallChange else { return previous }
        if change == 0 { return previous + ". Recall is unchanged." }
        let amount = abs(change)
        let unit = amount == 1 ? "percentage point" : "percentage points"
        return previous + ". Recall is \(change > 0 ? "up" : "down") \(amount) \(unit)."
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value).font(.title3.bold())
            Text(title).font(.caption).foregroundColor(.secondary)
        }
    }

    private func chart(_ report: ShadowingLearningReport) -> some View {
        let maximum = max(1, report.days.map { $0.totals.attempts }.max() ?? 0)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: days == 30 ? 2 : 6) {
                ForEach(report.days) { day in
                    VStack(spacing: 3) {
                        if days < 30 {
                            Text("\(day.totals.attempts)").font(.caption2).foregroundColor(.secondary)
                        }
                        VStack(spacing: 0) {
                            Rectangle()
                                .fill(Color.orange)
                                .frame(height: 80 * CGFloat(day.totals.difficultyCount) / CGFloat(maximum))
                            Rectangle()
                                .fill(Color.accentColor)
                                .frame(height: 80 * CGFloat(day.totals.remembered) / CGFloat(maximum))
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 80, alignment: .bottom)
                        .background(Color.secondary.opacity(0.06))
                        if days < 30 {
                            Text(dayLabel(day.date))
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .help("\(dayLabel(day.date)): \(day.totals.attempts) attempts, \(day.totals.difficultyCount) rated Again or Hard")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(dayLabel(day.date)): \(day.totals.attempts) attempts, \(day.totals.difficultyCount) rated Again or Hard")
                }
            }
            HStack(spacing: 12) {
                Label("Good or Easy", systemImage: "square.fill").foregroundColor(.accentColor)
                Label("Again or Hard", systemImage: "square.fill").foregroundColor(.orange)
                Spacer()
                if let first = report.days.first, let last = report.days.last {
                    Text("\(dayLabel(first.date)) – \(dayLabel(last.date))").foregroundColor(.secondary)
                }
            }
            .font(.caption)
        }
    }

    private func dayLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = shadowing.reviewCalendar
        formatter.timeZone = shadowing.reviewCalendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return formatter.string(from: date)
    }

    private func breakdown(_ report: ShadowingLearningReport) -> some View {
        let groups = groupByEpisode ? report.episodes : report.speakers
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Where practice is difficult").font(.headline)
                Spacer()
                Picker("Group by", selection: $groupByEpisode) {
                    Text("Speakers").tag(false)
                    Text("Episodes").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
            }
            if groups.isEmpty {
                Text("Speakers and episodes will appear here after you practice.")
                    .foregroundColor(.secondary)
            }
            ForEach(groups) { group in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(group.title).font(.subheadline.bold())
                        Text("\(group.totals.attempts) attempts, \(group.totals.forgotten) forgotten, \(group.totals.difficult) hard, \(group.weakCards) cards needing practice")
                            .font(.caption).foregroundColor(.secondary)
                        ProgressView(value: group.totals.difficultyRate)
                            .tint(.orange)
                            .frame(maxWidth: 300)
                    }
                    Spacer()
                    Button(scope == group.scope ? "Selected" : "Focus on These Cards") {
                        scope = group.scope
                        omitted = []
                    }
                    .disabled(group.weakCards == 0 || scope == group.scope)
                }
                .padding(10)
                .background(scope == group.scope ? Color.accentColor.opacity(0.10) : Color.secondary.opacity(0.06))
                .cornerRadius(8)
            }
        }
    }

    private func focusedPractice(_ report: ShadowingLearningReport) -> some View {
        let settings = shadowing.dailyReview.settings
        let matching = report.weakCards.filter { $0.matches(scope) }
        let result = Result {
            try report.plan(scope: scope, limit: limit, settings: settings, omitted: omitted)
        }
        let unfinished = shadowing.dailyReview.session.map { !$0.isFinished } ?? false
        let scopeExists = scope == .all
            || report.speakers.contains(where: { $0.scope == scope })
            || report.episodes.contains(where: { $0.scope == scope })
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Focused practice").font(.headline)
                Spacer()
                Picker("Practice", selection: Binding(
                    get: { scope },
                    set: { value in
                        scope = value
                        omitted = []
                    }
                )) {
                    Text("All cards needing practice").tag(ShadowingPracticeScope.all)
                    if !scopeExists {
                        Text("Previously selected group").tag(scope)
                    }
                    ForEach(report.speakers.filter { $0.weakCards > 0 || $0.scope == scope }) { group in
                        Text("Speaker: \(group.title)").tag(group.scope)
                    }
                    ForEach(report.episodes.filter { $0.weakCards > 0 || $0.scope == scope }) { group in
                        Text("Episode: \(group.title)").tag(group.scope)
                    }
                }
                .frame(maxWidth: 360)
            }
            Text("Practice difficult cards now, even before their next review. Focused practice saves your ratings and does not use your daily review allowance. Suspended cards and excluded decks are left out.")
                .font(.caption).foregroundColor(.secondary)
            HStack {
                Stepper("Up to \(limit) cards", value: $limit, in: 1...50)
                    .frame(maxWidth: 220)
                if !omitted.isEmpty {
                    Button("Include All") { omitted = [] }
                }
                Spacer()
                Button("Start Focused Practice") {
                    _ = shadowing.startFocusedPractice(scope: scope, days: days, limit: limit, omitted: omitted)
                }
                .buttonStyle(.borderedProminent)
                .disabled(blocked || unfinished || ((try? result.get().items.isEmpty) ?? true))
            }
            if unfinished {
                Text("Resume or end your saved session before starting focused practice.")
                    .font(.caption).foregroundColor(.orange)
            }
            switch result {
            case .success(let plan):
                Text("Next focused session: \(plan.items.count) cards, about \(plan.items.isEmpty ? 0 : max(1, Int(ceil(plan.estimatedTime / 60)))) min")
                    .font(.subheadline)
                if matching.isEmpty {
                    Text(report.weakCards.isEmpty
                         ? "No cards need focused practice right now."
                         : "No cards need focused practice in this group.")
                        .foregroundColor(.secondary)
                }
                ForEach(matching) { item in
                    weakRow(item, included: plan.items.contains(where: { $0.key == item.id }))
                }
            case .failure(let error):
                Text(error.localizedDescription).foregroundColor(.red)
            }
        }
    }

    private func weakRow(_ weak: ShadowingWeakCard, included: Bool) -> some View {
        let turn = weak.entry.card.turn
        return HStack(alignment: .top, spacing: 10) {
            Toggle("Include card", isOn: Binding(
                get: { !omitted.contains(weak.id) },
                set: { include in
                    if include {
                        omitted.remove(weak.id)
                    } else {
                        omitted.insert(weak.id)
                    }
                }
            ))
            .labelsHidden()
            .disabled(weak.entry.problem != nil)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(weak.speaker) — \(weak.episode) \(SpeakerMapTime.format(turn.start))")
                    .font(.caption).foregroundColor(.secondary)
                Text(shadowing.dailyReview.settings.hideTranscript
                     ? "Transcript hidden until practice"
                     : (turn.text.isEmpty ? "(No transcript)" : turn.text))
                Text("Last rating: \(weak.entry.card.lastRating?.title ?? "Not practiced"). Again or Hard in this period: \(weak.difficulties).")
                    .font(.caption).foregroundColor(.secondary)
                if let problem = weak.entry.problem {
                    Text(problem).font(.caption).foregroundColor(.orange)
                }
            }
            Spacer()
            if included {
                Text("In next session").font(.caption).foregroundColor(.accentColor)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(8)
    }
}
