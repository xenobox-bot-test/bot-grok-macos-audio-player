import SwiftUI
import AudioPlayerCore

public typealias PodcastProductionBudgetModel = AudioProjectModel<PodcastProductionBudgetProject>

private struct ProductionDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let expense: ProductionExpense
}

struct PodcastProductionBudgetView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastProductionBudgetModel
    let close: () -> Void

    @State private var draft: ProductionDraft?
    @State private var ledger: ProductionDraft?
    @State private var deletion: ProductionDraft?
    @State private var search = ""

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Production Budget",
            introduction: "Plan production costs for parts of an episode, allocate the budget to categories, and record payments and refunds.",
            close: close,
            make: { try PodcastProductionBudgetProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                ProductionBudgetSummary(project: project, model: model)
                HStack {
                    Picker("Show and play", selection: Binding<ProductionBudgetMode>(
                        get: { project.mode },
                        set: { mode in
                            _ = model.edit(project.id) {
                                try $0.configure(mode: mode, category: $0.categoryFilter)
                            }
                        }
                    )) {
                        ForEach(ProductionBudgetMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    Picker("Category", selection: Binding<ProductionExpenseCategory?>(
                        get: { project.categoryFilter },
                        set: { category in
                            _ = model.edit(project.id) {
                                try $0.configure(mode: $0.mode, category: category)
                            }
                        }
                    )) {
                        Text("All Categories").tag(ProductionExpenseCategory?.none)
                        ForEach(ProductionExpenseCategory.allCases) { category in
                            Text(category.title).tag(Optional(category))
                        }
                    }
                }
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
                if project.playbackSegments.isEmpty {
                    Label("No expenses are available with these filters", systemImage: "exclamationmark.circle")
                        .foregroundColor(.orange)
                }
            }
            Divider()
            list(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project,
                canExportText: !project.visibleExpenses.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $draft) { value in
            ProductionExpenseEditor(draft: value, model: model, close: { draft = nil })
        }
        .sheet(item: $ledger) { value in
            ProductionLedgerEditor(draft: value, model: model, close: { ledger = nil })
        }
        .confirmationDialog("Delete this expense?", isPresented: Binding<Bool>(
            get: { deletion != nil },
            set: { if !$0 { deletion = nil } }
        ), presenting: deletion) { value in
            Button("Delete Expense", role: .destructive) {
                _ = model.edit(value.projectID) { try $0.remove(value.expense.id) }
                deletion = nil
            }
            Button("Cancel", role: .cancel) { deletion = nil }
        }
    }

    private func list(_ project: PodcastProductionBudgetProject) -> some View {
        let query = AudioToolText.clean(search)
        let visible = project.visibleExpenses.filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) ||
            $0.vendor.localizedCaseInsensitiveContains(query) ||
            $0.notes.localizedCaseInsensitiveContains(query)
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Expenses").font(.headline)
                TextField("Search expenses or vendors", text: $search).textFieldStyle(.roundedBorder)
                Button("Add Expense") {
                    let start = project.position <= project.audio.end - 0.1 ? project.position : project.audio.start
                    draft = ProductionDraft(
                        projectID: project.id,
                        expense: ProductionExpense(
                            category: project.categoryFilter ?? .recording,
                            start: start, end: min(project.audio.end, start + 5)
                        )
                    )
                }
                .disabled(project.expenses.count >= 300)
            }
            if visible.isEmpty {
                Text("No expenses to show.").foregroundColor(.secondary)
            }
            ForEach(visible) { expense in
                row(expense, project: project)
            }
        }
    }

    private func row(_ expense: ProductionExpense, project: PodcastProductionBudgetProject) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(expense.title).font(.headline)
                if expense.cancelled {
                    Text("Cancelled").foregroundColor(.secondary)
                }
                Spacer()
                Text("\(AudioToolText.format(expense.start)) to \(AudioToolText.format(expense.end))")
                    .font(.caption).monospacedDigit()
            }
            Text("\(expense.vendor), \(expense.category.title)")
                .font(.caption).foregroundColor(.secondary)
            Text("Estimated \(project.money(expense.estimated)), actual \(expense.actual.map { project.money($0) } ?? "not set"), paid \(project.money(expense.netPaid)), outstanding \(project.money(expense.outstanding))")
                .font(.caption)
                .foregroundColor(expense.overEstimate ? .orange : .primary)
            if expense.refunded > 0 {
                Text("Refunded \(project.money(expense.refunded))").font(.caption)
            }
            if !expense.notes.isEmpty {
                Text(expense.notes).font(.caption).foregroundColor(.secondary)
            }
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(expense.id) }) {
                        _ = model.play(project.id)
                    }
                }
                Button("Edit…") { draft = ProductionDraft(projectID: project.id, expense: expense) }
                Button("Costs and Payments…") {
                    ledger = ProductionDraft(projectID: project.id, expense: expense)
                }
                Button(expense.cancelled ? "Restore" : "Cancel Expense") {
                    let cancelled = !expense.cancelled
                    _ = model.edit(project.id) { try $0.setCancelled(expense.id, cancelled) }
                }
                Spacer()
                Button("Delete", role: .destructive) {
                    deletion = ProductionDraft(projectID: project.id, expense: expense)
                }
                .disabled(!expense.transactions.isEmpty)
                .help(expense.transactions.isEmpty ? "Delete this expense" :
                      "Cancel this expense or remove its transactions before deleting it")
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }
}

private struct ProductionBudgetSummary: View {
    let project: PodcastProductionBudgetProject
    @ObservedObject var model: PodcastProductionBudgetModel
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Budget \(project.money(project.budget))").font(.headline)
                Spacer()
                Button("Budget Settings…") { editing = true }
            }
            Text("Estimated \(project.money(project.totalEstimated)), forecast \(project.money(project.totalForecast)), paid \(project.money(project.totalPaid)), outstanding \(project.money(project.totalOutstanding))")
                .font(.callout)
            Text(project.remaining < 0
                 ? "Over budget by \(project.money(-project.remaining))"
                 : "Remaining \(project.money(project.remaining))")
                .foregroundColor(project.remaining < 0 ? .red : .secondary)
            if !project.categorySummaries.isEmpty {
                DisclosureGroup("Categories") {
                    ForEach(project.categorySummaries) { summary in
                        HStack {
                            Text(summary.category.title)
                            Spacer()
                            Text("Forecast \(project.money(summary.forecast)), paid \(project.money(summary.paid))")
                            Text(summary.allocated.map { "Allocated \(project.money($0))" } ?? "No allocation")
                        }
                        .font(.caption)
                        .foregroundColor(summary.overAllocated ? .orange : .primary)
                    }
                }
            }
        }
        .sheet(isPresented: $editing) {
            ProductionBudgetSettings(project: project, model: model, close: { editing = false })
        }
    }
}

private struct ProductionBudgetSettings: View {
    let projectID: UUID
    @ObservedObject var model: PodcastProductionBudgetModel
    let close: () -> Void
    @State private var currency: String
    @State private var budget: String
    @State private var allocations: [ProductionExpenseCategory: String]
    @State private var error: String?

    init(project: PodcastProductionBudgetProject, model: PodcastProductionBudgetModel,
         close: @escaping () -> Void) {
        projectID = project.id
        self.model = model
        self.close = close
        _currency = State(initialValue: project.currency)
        _budget = State(initialValue: ProductionMoney.plain(project.budget))
        var values: [ProductionExpenseCategory: String] = [:]
        for allocation in project.allocations {
            values[allocation.category] = ProductionMoney.plain(allocation.amount)
        }
        _allocations = State(initialValue: values)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Budget Settings").font(.title2).bold()
            HStack {
                TextField("Currency", text: $currency).frame(width: 100)
                    .disabled(!(model.project(projectID)?.expenses.isEmpty ?? true))
                TextField("Total budget", text: $budget)
            }
            Text("Category allocations are optional and cannot exceed the total budget.")
                .font(.caption).foregroundColor(.secondary)
            ForEach(ProductionExpenseCategory.allCases) { category in
                HStack {
                    Text(category.title).frame(width: 140, alignment: .leading)
                    TextField("No allocation", text: Binding<String>(
                        get: { allocations[category] ?? "" },
                        set: { allocations[category] = $0 }
                    ))
                }
            }
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 480)
    }

    private func save() {
        do {
            let total = try ProductionMoney.parse(budget)
            let code = AudioToolText.clean(currency).uppercased()
            var parsed: [ProductionAllocation] = []
            for category in ProductionExpenseCategory.allCases {
                let text = AudioToolText.clean(allocations[category] ?? "")
                if !text.isEmpty {
                    parsed.append(ProductionAllocation(category: category, amount: try ProductionMoney.parse(text)))
                }
            }
            let savedAllocations = parsed
            if model.edit(projectID, { project in
                project.allocations = []
                try project.configureBudget(currency: code, budget: total)
                for allocation in savedAllocations {
                    try project.allocate(allocation.category, amount: allocation.amount)
                }
            }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the budget"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct ProductionExpenseEditor: View {
    let draft: ProductionDraft
    @ObservedObject var model: PodcastProductionBudgetModel
    let close: () -> Void
    @State private var expense: ProductionExpense
    @State private var start: String
    @State private var end: String
    @State private var estimated: String
    @State private var error: String?

    init(draft: ProductionDraft, model: PodcastProductionBudgetModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _expense = State(initialValue: draft.expense)
        _start = State(initialValue: String(draft.expense.start))
        _end = State(initialValue: String(draft.expense.end))
        _estimated = State(initialValue: ProductionMoney.plain(draft.expense.estimated))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Production Expense").font(.title2).bold()
            TextField("Title", text: $expense.title)
            TextField("Vendor", text: $expense.vendor)
            Picker("Category", selection: $expense.category) {
                ForEach(ProductionExpenseCategory.allCases) { category in
                    Text(category.title).tag(category)
                }
            }
            HStack {
                TextField("Start", text: $start)
                Text("to")
                TextField("End", text: $end)
            }
            TextField("Estimated cost", text: $estimated)
            Text("Notes").font(.caption)
            TextEditor(text: $expense.notes).frame(height: 80)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 520)
    }

    private func save() {
        do {
            var value = expense
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            value.estimated = try ProductionMoney.parse(estimated)
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the expense"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct ProductionLedgerEditor: View {
    let draft: ProductionDraft
    @ObservedObject var model: PodcastProductionBudgetModel
    let close: () -> Void
    @State private var actual: String
    @State private var kind = ProductionTransactionKind.payment
    @State private var amount = ""
    @State private var reference = ""
    @State private var splitTime: String
    @State private var splitAmount: String
    @State private var error: String?

    init(draft: ProductionDraft, model: PodcastProductionBudgetModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _actual = State(initialValue: draft.expense.actual.map { ProductionMoney.plain($0) } ?? "")
        _splitTime = State(initialValue: String((draft.expense.start + draft.expense.end) / 2))
        _splitAmount = State(initialValue: ProductionMoney.plain(draft.expense.estimated / 2))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let project = model.project(draft.projectID),
               let expense = project.expenses.first(where: { $0.id == draft.expense.id }) {
                Text(expense.title).font(.title2).bold()
                HStack {
                    TextField("Actual cost, leave empty if unknown", text: $actual)
                    Button("Save Actual Cost") {
                        perform {
                            let text = AudioToolText.clean(actual)
                            let value: Int? = text.isEmpty ? nil : try ProductionMoney.parse(text)
                            try apply { try $0.setActual(expense.id, amount: value) }
                        }
                    }
                    .disabled(expense.cancelled)
                }
                Divider()
                Text("Transactions").font(.headline)
                ScrollView {
                    VStack(alignment: .leading, spacing: 5) {
                        if expense.transactions.isEmpty {
                            Text("No transactions recorded.").foregroundColor(.secondary)
                        }
                        ForEach(expense.transactions) { transaction in
                            HStack {
                                Text(transaction.date, style: .date)
                                Text(transaction.kind.title)
                                Text(transaction.reference).foregroundColor(.secondary)
                                Spacer()
                                Text(project.money(transaction.amount)).monospacedDigit()
                            }
                            .font(.caption)
                        }
                    }
                }
                .frame(height: 140)
                Picker("Type", selection: $kind) {
                    ForEach(ProductionTransactionKind.allCases) { value in
                        Text(value.title).tag(value)
                    }
                }
                .pickerStyle(.segmented)
                HStack {
                    TextField("Amount", text: $amount)
                    TextField("Reference", text: $reference)
                    Button("Record") {
                        perform {
                            let value = try ProductionMoney.parse(amount)
                            let savedKind = kind
                            let savedReference = reference
                            try apply {
                                _ = try $0.record(expense.id, kind: savedKind, amount: value,
                                                  reference: savedReference)
                            }
                            amount = ""
                            reference = ""
                        }
                    }
                }
                Button("Remove Last Transaction", role: .destructive) {
                    perform { try apply { try $0.removeLastTransaction(expense.id) } }
                }
                .disabled(expense.transactions.isEmpty)

                if !expense.cancelled && expense.actual == nil && expense.transactions.isEmpty {
                    Divider()
                    Text("Split Expense").font(.headline)
                    HStack {
                        TextField("Split time", text: $splitTime)
                        TextField("First part estimate", text: $splitAmount)
                        Button("Split") {
                            perform {
                                let time = try AudioToolText.parse(splitTime)
                                let value = try ProductionMoney.parse(splitAmount)
                                try apply {
                                    _ = try $0.split(expense.id, at: time, firstAmount: value)
                                }
                                close()
                            }
                        }
                        .disabled(project.expenses.count >= 300)
                    }
                }
            } else {
                Text("This expense no longer exists.").foregroundColor(.red)
            }
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Done") { close() }.keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 560)
    }

    private func apply(_ body: (inout PodcastProductionBudgetProject) throws -> Void) throws {
        if !model.edit(draft.projectID, body) {
            throw AudioToolError.invalid(model.errorText ?? "Could not save the expense")
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
