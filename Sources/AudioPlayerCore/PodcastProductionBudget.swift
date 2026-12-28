import Foundation

public enum ProductionExpenseCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case recording
    case editing
    case music
    case guests
    case marketing
    case equipment
    case other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .recording: return "Recording"
        case .editing: return "Editing"
        case .music: return "Music and Sound"
        case .guests: return "Guests"
        case .marketing: return "Marketing"
        case .equipment: return "Equipment"
        case .other: return "Other"
        }
    }
}

public enum ProductionBudgetMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case unpaid
    case paid
    case overEstimate
    case cancelled

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Expenses"
        case .unpaid: return "Unpaid"
        case .paid: return "Paid"
        case .overEstimate: return "Over Estimate"
        case .cancelled: return "Cancelled"
        }
    }
}

public enum ProductionTransactionKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case payment
    case refund

    public var id: String { rawValue }
    public var title: String { self == .payment ? "Payment" : "Refund" }
}

public enum ProductionMoney {
    public static let maximum = 100_000_000

    public static func parse(_ text: String) throws -> Int {
        let value = AudioToolText.clean(text)
        let parts = value.components(separatedBy: ".")
        guard (1...2).contains(parts.count), !parts[0].isEmpty, parts[0].count <= 7,
              parts.allSatisfy({ part in part.utf8.allSatisfy { $0 >= 48 && $0 <= 57 } }) else {
            throw AudioToolError.invalid("Enter an amount such as 125 or 125.50")
        }
        let fraction = parts.count == 2 ? parts[1] : ""
        guard fraction.count <= 2, parts.count == 1 || !fraction.isEmpty,
              let whole = Int(parts[0]) else {
            throw AudioToolError.invalid("Enter an amount with no more than two decimal places")
        }
        let cents = fraction.isEmpty ? 0 : (Int(fraction.count == 1 ? fraction + "0" : fraction) ?? 0)
        let result = whole * 100 + cents
        guard result <= maximum else {
            throw AudioToolError.invalid("The amount cannot exceed 1,000,000.00")
        }
        return result
    }

    public static func plain(_ cents: Int) -> String {
        let magnitude = abs(cents)
        return (cents < 0 ? "-" : "") + String(magnitude / 100) + "." +
            String(format: "%02d", magnitude % 100)
    }
}

public struct ProductionTransaction: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var kind: ProductionTransactionKind
    public var amount: Int
    public var reference: String
    public var date: Date

    public init(id: UUID = UUID(), kind: ProductionTransactionKind, amount: Int,
                reference: String = "", date: Date = Date()) {
        self.id = id
        self.kind = kind
        self.amount = amount
        self.reference = reference
        self.date = date
    }
}

public struct ProductionExpense: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var vendor: String
    public var category: ProductionExpenseCategory
    public var start: TimeInterval
    public var end: TimeInterval
    public var estimated: Int
    public var actual: Int?
    public var cancelled: Bool
    public var transactions: [ProductionTransaction]
    public var notes: String

    public init(id: UUID = UUID(), title: String = "", vendor: String = "",
                category: ProductionExpenseCategory = .recording,
                start: TimeInterval = 0, end: TimeInterval = 5,
                estimated: Int = 0, notes: String = "") {
        self.id = id
        self.title = title
        self.vendor = vendor
        self.category = category
        self.start = start
        self.end = end
        self.estimated = estimated
        self.actual = nil
        self.cancelled = false
        self.transactions = []
        self.notes = notes
    }

    public var netPaid: Int {
        transactions.reduce(0) { total, transaction in
            total + (transaction.kind == .payment ? transaction.amount : -transaction.amount)
        }
    }

    public var refunded: Int {
        transactions.filter { $0.kind == .refund }.reduce(0) { $0 + $1.amount }
    }

    public var forecast: Int {
        if cancelled { return netPaid }
        if let actual { return max(0, actual - refunded) }
        return max(estimated, netPaid)
    }

    public var outstanding: Int {
        if cancelled { return 0 }
        return max(0, forecast - netPaid)
    }

    public var overEstimate: Bool { !cancelled && forecast > estimated }

    public var settled: Bool {
        !cancelled && actual != nil && outstanding == 0
    }

    public func cleaned() -> ProductionExpense {
        var value = self
        value.title = AudioToolText.clean(title)
        value.vendor = AudioToolText.clean(vendor)
        value.notes = AudioToolText.clean(notes)
        value.transactions = transactions.map {
            var transaction = $0
            transaction.reference = AudioToolText.clean(transaction.reference)
            return transaction
        }
        return value
    }

    public func validate(audio: AudioToolSegment) throws {
        try ListenerEntryValidation.range(start: start, end: end, audio: audio)
        try ListenerEntryValidation.text(title, label: "expense title", limit: 200)
        try ListenerEntryValidation.text(vendor, label: "vendor", limit: 200)
        try ListenerEntryValidation.note(notes, limit: 2000)
        guard (0...ProductionMoney.maximum).contains(estimated) else {
            throw AudioToolError.invalid("The estimated cost must be between 0 and 1,000,000.00")
        }
        if let actual {
            guard (0...ProductionMoney.maximum).contains(actual) else {
                throw AudioToolError.invalid("The actual cost must be between 0 and 1,000,000.00")
            }
        }
        guard transactions.count <= 200,
              Set(transactions.map { $0.id }).count == transactions.count else {
            throw AudioToolError.invalid("Save up to 200 transactions with unique identifiers for each expense")
        }
        var balance = 0
        for transaction in transactions {
            guard (1...ProductionMoney.maximum).contains(transaction.amount) else {
                throw AudioToolError.invalid("A payment or refund must be greater than zero and no more than 1,000,000.00")
            }
            try ListenerEntryValidation.note(transaction.reference, limit: 200)
            guard transaction.date.timeIntervalSinceReferenceDate.isFinite else {
                throw AudioToolError.invalid("A transaction has an invalid date")
            }
            if transaction.kind == .payment {
                balance += transaction.amount
            } else {
                guard transaction.amount <= balance else {
                    throw AudioToolError.invalid("A refund cannot exceed the amount paid for \(title)")
                }
                balance -= transaction.amount
            }
            guard balance <= ProductionMoney.maximum else {
                throw AudioToolError.invalid("The amount paid for \(title) is too large")
            }
        }
        if let actual {
            guard refunded <= actual else {
                throw AudioToolError.invalid("Refunds cannot exceed the actual cost of \(title)")
            }
            guard balance <= actual - refunded else {
                throw AudioToolError.invalid("Payments for \(title) exceed its actual cost")
            }
        }
    }
}

public struct ProductionAllocation: Codable, Equatable, Identifiable, Sendable {
    public var category: ProductionExpenseCategory
    public var amount: Int

    public var id: String { category.rawValue }

    public init(category: ProductionExpenseCategory, amount: Int) {
        self.category = category
        self.amount = amount
    }
}

public struct ProductionCategorySummary: Equatable, Identifiable, Sendable {
    public var category: ProductionExpenseCategory
    public var allocated: Int?
    public var estimated: Int
    public var forecast: Int
    public var paid: Int

    public var id: String { category.rawValue }

    public var overAllocated: Bool {
        guard let allocated else { return false }
        return forecast > allocated
    }
}

public struct ProductionBudgetDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var currency: String
    public var budget: Int
    public var allocations: [ProductionAllocation]
    public var expenses: [ProductionExpense]
}

public struct PodcastProductionBudgetProject: AudioProject {
    public static let kindName = "podcast production budget"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var currency = "USD"
    public var budget = 0
    public var allocations: [ProductionAllocation] = []
    public var expenses: [ProductionExpense] = []
    public var mode = ProductionBudgetMode.all
    public var categoryFilter: ProductionExpenseCategory?
    public var timeline = ListenerTimelinePlayback()

    public var position: TimeInterval { timeline.position }

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public func money(_ cents: Int) -> String {
        ProductionMoney.plain(cents) + " " + currency
    }

    public var totalEstimated: Int {
        expenses.filter { !$0.cancelled }.reduce(0) { $0 + $1.estimated }
    }

    public var totalForecast: Int { expenses.reduce(0) { $0 + $1.forecast } }
    public var totalPaid: Int { expenses.reduce(0) { $0 + $1.netPaid } }
    public var totalOutstanding: Int { expenses.reduce(0) { $0 + $1.outstanding } }
    public var remaining: Int { budget - totalForecast }
    public var allocatedTotal: Int { allocations.reduce(0) { $0 + $1.amount } }

    public var categorySummaries: [ProductionCategorySummary] {
        ProductionExpenseCategory.allCases.compactMap { category in
            let matching = expenses.filter { $0.category == category }
            let allocation = allocations.first { $0.category == category }
            guard !matching.isEmpty || allocation != nil else { return nil }
            return ProductionCategorySummary(
                category: category, allocated: allocation?.amount,
                estimated: matching.filter { !$0.cancelled }.reduce(0) { $0 + $1.estimated },
                forecast: matching.reduce(0) { $0 + $1.forecast },
                paid: matching.reduce(0) { $0 + $1.netPaid }
            )
        }
    }

    public var visibleExpenses: [ProductionExpense] {
        expenses.filter { expense in
            if let categoryFilter, expense.category != categoryFilter { return false }
            switch mode {
            case .all: return true
            case .unpaid: return expense.outstanding > 0
            case .paid: return expense.settled
            case .overEstimate: return expense.overEstimate
            case .cancelled: return expense.cancelled
            }
        }
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard currency.utf8.count == 3,
              currency.utf8.allSatisfy({ $0 >= 65 && $0 <= 90 }) else {
            throw AudioToolError.invalid("Enter a three-letter currency code such as USD or EUR")
        }
        guard (0...ProductionMoney.maximum).contains(budget) else {
            throw AudioToolError.invalid("The budget must be between 0 and 1,000,000.00")
        }
        guard Set(allocations.map { $0.category }).count == allocations.count,
              allocations.allSatisfy({ (0...ProductionMoney.maximum).contains($0.amount) }) else {
            throw AudioToolError.invalid("Each category can have one valid budget allocation")
        }
        guard allocatedTotal <= budget else {
            throw AudioToolError.invalid("Category allocations cannot exceed the total budget")
        }
        guard expenses.count <= 300, Set(expenses.map { $0.id }).count == expenses.count else {
            throw AudioToolError.invalid("Save up to 300 expenses with unique identifiers")
        }
        var transactionIDs = Set<UUID>()
        for (index, expense) in expenses.enumerated() {
            try expense.validate(audio: audio)
            if index > 0 && expenses[index - 1].start > expense.start {
                throw AudioToolError.invalid("Expenses must be in time order")
            }
            for transaction in expense.transactions {
                guard transactionIDs.insert(transaction.id).inserted else {
                    throw AudioToolError.invalid("The budget contains duplicate transaction identifiers")
                }
            }
        }
    }

    public var playbackSegments: [AudioToolSegment] {
        ListenerTimelinePlayback.merged(
            audio: audio, ranges: visibleExpenses.map { ListenerTimeRange($0.start, $0.end) }
        )
    }

    private mutating func change(_ body: (inout PodcastProductionBudgetProject) throws -> Void) throws {
        var next = self
        let previous = playbackSegments
        let atBeginning = !timeline.finished &&
            (previous.first == nil || timeline.position == previous.first?.start)
        try body(&next)
        next.expenses = next.expenses.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset :
                $0.element.start < $1.element.start
        }.map { $0.element }
        try next.validate()
        let segments = next.playbackSegments
        if segments.isEmpty {
            next.timeline = ListenerTimelinePlayback()
            next.timeline.position = next.audio.start
        } else if atBeginning && previous.first?.start != segments.first?.start {
            next.restart()
        } else if next.timeline.finished {
            if !segments.contains(where: { $0.end == next.timeline.position }) {
                next.timeline.finished = false
                next.timeline.reconcile(segments, audio: next.audio)
            }
        } else {
            next.timeline.reconcile(segments, audio: next.audio)
        }
        try next.validate()
        self = next
    }

    private func index(of id: UUID) throws -> Int {
        guard let index = expenses.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This expense no longer exists")
        }
        return index
    }

    public mutating func configureBudget(currency: String, budget: Int) throws {
        let code = AudioToolText.clean(currency).uppercased()
        guard code == self.currency || expenses.isEmpty else {
            throw AudioToolError.invalid("The currency cannot be changed after expenses have been added")
        }
        try change {
            $0.currency = code
            $0.budget = budget
        }
    }

    public mutating func allocate(_ category: ProductionExpenseCategory, amount: Int?) throws {
        try change { next in
            next.allocations.removeAll { $0.category == category }
            if let amount {
                next.allocations.append(ProductionAllocation(category: category, amount: amount))
            }
        }
    }

    public mutating func save(_ expense: ProductionExpense) throws {
        let value = expense.cleaned()
        try change { next in
            if let index = next.expenses.firstIndex(where: { $0.id == value.id }) {
                var updated = value
                let previous = next.expenses[index]
                updated.actual = previous.actual
                updated.cancelled = previous.cancelled
                updated.transactions = previous.transactions
                next.expenses[index] = updated
            } else {
                next.expenses.append(value)
            }
        }
    }

    public mutating func setActual(_ id: UUID, amount: Int?) throws {
        let index = try index(of: id)
        guard !expenses[index].cancelled else {
            throw AudioToolError.invalid("Restore the cancelled expense before changing its actual cost")
        }
        try change { $0.expenses[index].actual = amount }
    }

    @discardableResult
    public mutating func record(_ id: UUID, kind: ProductionTransactionKind, amount: Int,
                                reference: String = "", date: Date = Date()) throws -> UUID {
        let index = try index(of: id)
        guard kind != .payment || !expenses[index].cancelled else {
            throw AudioToolError.invalid("Restore the cancelled expense before recording a payment")
        }
        let transaction = ProductionTransaction(
            kind: kind, amount: amount, reference: AudioToolText.clean(reference), date: date
        )
        try change { $0.expenses[index].transactions.append(transaction) }
        return transaction.id
    }

    public mutating func removeLastTransaction(_ id: UUID) throws {
        let index = try index(of: id)
        guard !expenses[index].transactions.isEmpty else {
            throw AudioToolError.invalid("This expense has no transactions")
        }
        try change { _ = $0.expenses[index].transactions.removeLast() }
    }

    public mutating func setCancelled(_ id: UUID, _ cancelled: Bool) throws {
        let index = try index(of: id)
        try change { $0.expenses[index].cancelled = cancelled }
    }

    @discardableResult
    public mutating func split(_ id: UUID, at time: TimeInterval, firstAmount: Int) throws -> UUID {
        let index = try index(of: id)
        let expense = expenses[index]
        guard !expense.cancelled, expense.actual == nil, expense.transactions.isEmpty else {
            throw AudioToolError.invalid("Only active expenses without an actual cost or transactions can be split")
        }
        try ListenerEntryValidation.range(start: expense.start, end: time, audio: audio)
        try ListenerEntryValidation.range(start: time, end: expense.end, audio: audio)
        guard (0...expense.estimated).contains(firstAmount) else {
            throw AudioToolError.invalid("The first part cannot cost more than the original estimate")
        }
        var second = expense
        second.id = UUID()
        second.start = time
        second.estimated = expense.estimated - firstAmount
        try change { next in
            next.expenses[index].end = time
            next.expenses[index].estimated = firstAmount
            next.expenses.insert(second, at: index + 1)
        }
        return second.id
    }

    public mutating func remove(_ id: UUID) throws {
        let index = try index(of: id)
        guard expenses[index].transactions.isEmpty else {
            throw AudioToolError.invalid("This expense has payment history. Cancel it or remove its transactions first")
        }
        try change { $0.expenses.remove(at: index) }
    }

    public mutating func configure(mode: ProductionBudgetMode,
                                   category: ProductionExpenseCategory?) throws {
        try change { next in
            if next.mode != mode || next.categoryFilter != category {
                next.mode = mode
                next.categoryFilter = category
                next.restart()
            }
        }
    }

    public func playbackStart(for id: UUID) -> TimeInterval? {
        visibleExpenses.first(where: { $0.id == id })?.start
    }

    public mutating func select(_ id: UUID) throws {
        guard let start = playbackStart(for: id) else {
            throw AudioToolError.invalid("This expense is hidden by the current filter or no longer exists")
        }
        try seekPlayback(to: start)
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                let removed = next.expenses.filter { $0.end > next.audio.end }
                guard !removed.contains(where: { !$0.transactions.isEmpty }) else {
                    throw AudioToolError.invalid("Some expenses outside the replacement audio have payment history. Move those expenses into the replacement audio first")
                }
                next.expenses.removeAll { $0.end > next.audio.end }
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "There are no expenses available with these filters")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the production budget")
    }

    public mutating func seekPlayback(to position: TimeInterval) throws {
        try timeline.seek(to: position, segments: playbackSegments, audio: audio)
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        timeline.boundaryChanged(from: segment, segments: playbackSegments, audio: audio)
    }

    public func resolvedSeekPosition(for requested: TimeInterval) throws -> TimeInterval {
        try playbackCursor().position
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(ProductionBudgetDocument(
            format: "audio-player-podcast-production-budget", version: 1,
            currency: currency, budget: budget, allocations: allocations, expenses: expenses
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(ProductionBudgetDocument.self, from: data)
        guard document.format == "audio-player-podcast-production-budget", document.version == 1 else {
            throw AudioToolError.invalid("This production budget format or version is not supported")
        }
        var imported = self
        imported.currency = document.currency
        imported.budget = document.budget
        imported.allocations = document.allocations
        imported.expenses = document.expenses.map { $0.cleaned() }
        imported.timeline = ListenerTimelinePlayback()
        imported.timeline.position = audio.start
        try imported.validate()

        let adopt = replacing || (expenses.isEmpty && budget == 0 && allocations.isEmpty)
        guard adopt || document.currency == currency else {
            throw AudioToolError.invalid("The imported budget uses a different currency")
        }
        let newExpenses = imported.expenses.map { expense -> ProductionExpense in
            var value = expense
            value.id = UUID()
            value.transactions = value.transactions.map {
                var transaction = $0
                transaction.id = UUID()
                return transaction
            }
            return value
        }
        try change { next in
            next.expenses = (replacing ? [] : next.expenses) + newExpenses
            if adopt {
                next.currency = document.currency
                next.budget = document.budget
                next.allocations = document.allocations
            } else {
                for allocation in document.allocations
                where !next.allocations.contains(where: { $0.category == allocation.category }) {
                    next.allocations.append(allocation)
                }
            }
            if replacing { next.restart() }
        }
    }

    public func csvData() -> Data {
        var rows = ["title,vendor,category,start_seconds,end_seconds,currency,estimated,actual,paid,refunded,outstanding,status,notes"]
        for expense in visibleExpenses {
            let status = expense.cancelled ? "Cancelled" :
                expense.settled ? "Paid" : expense.outstanding > 0 ? "Unpaid" : "No Cost"
            rows.append([
                expense.title, expense.vendor, expense.category.title,
                String(expense.start), String(expense.end), currency,
                ProductionMoney.plain(expense.estimated),
                expense.actual.map { ProductionMoney.plain($0) } ?? "",
                ProductionMoney.plain(expense.netPaid),
                ProductionMoney.plain(expense.refunded),
                ProductionMoney.plain(expense.outstanding),
                status, expense.notes
            ].map { ListenerCSV.field($0) }.joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}
