import Foundation

public enum SponsorshipPlacement: String, Codable, CaseIterable, Identifiable, Sendable {
    case preroll
    case midroll
    case postroll

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .preroll: return "Pre-roll"
        case .midroll: return "Mid-roll"
        case .postroll: return "Post-roll"
        }
    }
}

public enum SponsorshipStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case draft
    case approved
    case delivered
    case cancelled

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .draft: return "Draft"
        case .approved: return "Approved"
        case .delivered: return "Delivered"
        case .cancelled: return "Cancelled"
        }
    }
}

public enum SponsorshipMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case sponsoredOnly
    case withoutSponsors
    case needsReview
    case unpaid

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Reads"
        case .sponsoredOnly: return "Delivered Reads"
        case .withoutSponsors: return "Skip Sponsors"
        case .needsReview: return "Needs Review"
        case .unpaid: return "Unpaid"
        }
    }
}

public enum SponsorshipMoney {
    public static func format(_ cents: Int) -> String {
        let safe = max(0, cents)
        return String(format: "%d.%02d", safe / 100, safe % 100)
    }

    public static func parse(_ text: String) throws -> Int {
        let value = AudioToolText.clean(text)
        let parts = value.components(separatedBy: ".")
        guard (1...2).contains(parts.count), !parts[0].isEmpty, parts[0].count <= 7,
              parts.allSatisfy({ $0.utf8.allSatisfy { $0 >= 48 && $0 <= 57 } }),
              let whole = Int(parts[0]) else {
            throw AudioToolError.invalid("Enter an amount such as 125 or 125.50")
        }
        var fraction = 0
        if parts.count == 2 {
            let digits = parts[1]
            guard (1...2).contains(digits.count),
                  let parsed = Int(digits.count == 1 ? digits + "0" : digits) else {
                throw AudioToolError.invalid("Enter an amount with no more than two decimal places")
            }
            fraction = parsed
        }
        let result = whole * 100 + fraction
        guard result <= 100_000_000 else {
            throw AudioToolError.invalid("The amount cannot exceed 1,000,000")
        }
        return result
    }
}

public struct SponsorshipPayment: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var amount: Int
    public var reference: String
    public var date: Date

    public init(id: UUID = UUID(), amount: Int, reference: String, date: Date = Date()) {
        self.id = id
        self.amount = amount
        self.reference = reference
        self.date = date
    }
}

public struct SponsorshipTalkingPoint: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var text: String
    public var covered: Bool

    public init(id: UUID = UUID(), text: String, covered: Bool = false) {
        self.id = id
        self.text = text
        self.covered = covered
    }
}

public struct SponsorshipRead: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var sponsor: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var placement: SponsorshipPlacement
    public var category: String
    public var promoCode: String
    public var fee: Int
    public var talkingPoints: [SponsorshipTalkingPoint]
    public var disclosed: Bool
    public var status: SponsorshipStatus
    public var payments: [SponsorshipPayment]
    public var conversions: Int
    public var notes: String

    public init(id: UUID = UUID(), sponsor: String = "", start: TimeInterval = 0,
                end: TimeInterval = 5, placement: SponsorshipPlacement = .midroll,
                category: String = "", promoCode: String = "", fee: Int = 0,
                talkingPoints: [SponsorshipTalkingPoint] = [], notes: String = "") {
        self.id = id
        self.sponsor = sponsor
        self.start = start
        self.end = end
        self.placement = placement
        self.category = category
        self.promoCode = promoCode
        self.fee = fee
        self.talkingPoints = talkingPoints
        self.disclosed = false
        self.status = .draft
        self.payments = []
        self.conversions = 0
        self.notes = notes
    }

    public var paid: Int { payments.reduce(0) { $0 + $1.amount } }
    public var outstanding: Int { status == .cancelled ? 0 : max(0, fee - paid) }

    public var issues: [String] {
        var result: [String] = []
        if !disclosed { result.append("Sponsorship disclosure is missing") }
        let missing = talkingPoints.filter { !$0.covered }.count
        if missing > 0 {
            result.append(missing == 1 ? "1 talking point is not covered" : "\(missing) talking points are not covered")
        }
        return result
    }

    public func cleaned() -> SponsorshipRead {
        var value = self
        value.sponsor = AudioToolText.clean(sponsor)
        value.category = AudioToolText.clean(category)
        value.promoCode = AudioToolText.clean(promoCode).uppercased()
        value.notes = AudioToolText.clean(notes)
        value.talkingPoints = talkingPoints.map {
            var point = $0
            point.text = AudioToolText.clean(point.text)
            return point
        }
        value.payments = payments.map {
            var payment = $0
            payment.reference = AudioToolText.clean(payment.reference)
            return payment
        }
        return value
    }

    public func validate(audio: AudioToolSegment) throws {
        try ListenerEntryValidation.range(start: start, end: end, audio: audio)
        try ListenerEntryValidation.text(sponsor, label: "sponsor name", limit: 200)
        try ListenerEntryValidation.note(category, limit: 100)
        try ListenerEntryValidation.note(notes, limit: 2000)
        guard promoCode.count <= 40,
              promoCode.unicodeScalars.allSatisfy({
                  CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_").contains($0)
              }) else {
            throw AudioToolError.invalid("Promo codes can contain up to 40 letters, numbers, hyphens, or underscores")
        }
        guard (0...100_000_000).contains(fee) else {
            throw AudioToolError.invalid("The sponsorship fee must be between 0 and 1,000,000")
        }
        guard talkingPoints.count <= 30,
              Set(talkingPoints.map { $0.id }).count == talkingPoints.count else {
            throw AudioToolError.invalid("Save up to 30 talking points for each sponsor read")
        }
        for point in talkingPoints {
            try ListenerEntryValidation.text(point.text, label: "talking point", limit: 300)
        }
        guard payments.count <= 100, Set(payments.map { $0.id }).count == payments.count else {
            throw AudioToolError.invalid("Save up to 100 payments for each sponsor read")
        }
        var total = 0
        for payment in payments {
            guard (1...100_000_000).contains(payment.amount) else {
                throw AudioToolError.invalid("Each payment must be greater than zero")
            }
            try ListenerEntryValidation.text(payment.reference, label: "payment reference", limit: 200)
            guard payment.date.timeIntervalSince1970.isFinite else {
                throw AudioToolError.invalid("The payment date is invalid")
            }
            total += payment.amount
        }
        guard total <= fee else {
            throw AudioToolError.invalid("Payments cannot exceed the sponsorship fee")
        }
        guard (0...10_000_000).contains(conversions) else {
            throw AudioToolError.invalid("Conversions must be between 0 and 10,000,000")
        }
        if status == .approved || status == .delivered {
            guard issues.isEmpty else {
                throw AudioToolError.invalid(issues.joined(separator: ". "))
            }
        }
        if !payments.isEmpty && status != .delivered {
            throw AudioToolError.invalid("Payments can only be recorded for delivered sponsor reads")
        }
        if conversions > 0 && status != .delivered {
            throw AudioToolError.invalid("Conversions can only be recorded for delivered sponsor reads")
        }
    }
}

public struct SponsorshipSummary: Equatable, Identifiable, Sendable {
    public var id: String
    public var sponsor: String
    public var reads: Int
    public var contracted: Int
    public var paid: Int
    public var outstanding: Int
    public var conversions: Int
}

public struct SponsorshipDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var currency: String
    public var maximumShare: Int
    public var reads: [SponsorshipRead]
}

public struct PodcastSponsorshipProject: AudioProject {
    public static let kindName = "podcast sponsorship ledger"
    public static let currencies = ["USD", "EUR", "GBP", "KRW", "JPY"]
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var reads: [SponsorshipRead] = []
    public var currency = "USD"
    public var maximumShare = 20
    public var mode = SponsorshipMode.all
    public var timeline = ListenerTimelinePlayback()

    public var position: TimeInterval { timeline.position }

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public func read(_ id: UUID?) -> SponsorshipRead? {
        guard let id else { return nil }
        return reads.first { $0.id == id }
    }

    public func money(_ cents: Int) -> String {
        "\(currency) \(SponsorshipMoney.format(cents))"
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard Self.currencies.contains(currency) else {
            throw AudioToolError.invalid("Choose a supported currency")
        }
        guard (1...100).contains(maximumShare) else {
            throw AudioToolError.invalid("The maximum sponsored share must be between 1 and 100 percent")
        }
        guard reads.count <= 300, Set(reads.map { $0.id }).count == reads.count else {
            throw AudioToolError.invalid("Save up to 300 sponsor reads with unique identifiers")
        }
        for read in reads { try read.validate(audio: audio) }
        for index in reads.indices.dropFirst() {
            guard reads[index - 1].start <= reads[index].start else {
                throw AudioToolError.invalid("Sponsor reads must be in time order")
            }
        }
        let active = reads.filter { $0.status != .cancelled }
        for index in active.indices.dropFirst() {
            let previous = active[index - 1]
            let current = active[index]
            guard previous.end <= current.start + 0.000001 else {
                throw AudioToolError.invalid("The sponsor reads for \(previous.sponsor) and \(current.sponsor) overlap")
            }
        }
        var codes: [String: String] = [:]
        for read in active where !read.promoCode.isEmpty {
            let sponsor = read.sponsor.lowercased()
            if let existing = codes[read.promoCode], existing != sponsor {
                throw AudioToolError.invalid("The promo code \(read.promoCode) is already used by another sponsor")
            }
            codes[read.promoCode] = sponsor
        }
    }

    public var activeReads: [SponsorshipRead] { reads.filter { $0.status != .cancelled } }
    public var contracted: Int { activeReads.reduce(0) { $0 + $1.fee } }
    public var paid: Int { reads.reduce(0) { $0 + $1.paid } }
    public var outstanding: Int { reads.reduce(0) { $0 + $1.outstanding } }
    public var conversions: Int { reads.reduce(0) { $0 + $1.conversions } }

    public var sponsoredDuration: TimeInterval {
        activeReads.reduce(0) { $0 + $1.end - $1.start }
    }

    public var sponsoredShare: Double {
        audio.end > audio.start ? sponsoredDuration / (audio.end - audio.start) * 100 : 0
    }

    public var exceedsShare: Bool { sponsoredShare > Double(maximumShare) + 0.000001 }

    public func exclusivityConflicts(for read: SponsorshipRead) -> [SponsorshipRead] {
        guard !read.category.isEmpty, read.status != .cancelled else { return [] }
        return activeReads.filter {
            $0.id != read.id &&
            $0.category.caseInsensitiveCompare(read.category) == .orderedSame &&
            $0.sponsor.caseInsensitiveCompare(read.sponsor) != .orderedSame
        }
    }

    public var summaries: [SponsorshipSummary] {
        var result: [SponsorshipSummary] = []
        for read in activeReads {
            let key = read.sponsor.lowercased()
            if let index = result.firstIndex(where: { $0.id == key }) {
                result[index].reads += 1
                result[index].contracted += read.fee
                result[index].paid += read.paid
                result[index].outstanding += read.outstanding
                result[index].conversions += read.conversions
            } else {
                result.append(SponsorshipSummary(
                    id: key, sponsor: read.sponsor, reads: 1, contracted: read.fee,
                    paid: read.paid, outstanding: read.outstanding, conversions: read.conversions
                ))
            }
        }
        return result.sorted {
            $0.contracted == $1.contracted ? $0.id < $1.id : $0.contracted > $1.contracted
        }
    }

    public var visibleReads: [SponsorshipRead] {
        reads.filter { read in
            switch mode {
            case .all: return true
            case .sponsoredOnly: return read.status == .delivered
            case .withoutSponsors: return read.status != .cancelled
            case .needsReview: return read.status == .draft
            case .unpaid: return read.outstanding > 0
            }
        }
    }

    public var playbackSegments: [AudioToolSegment] {
        if mode == .withoutSponsors {
            return ListenerTimelinePlayback.complement(
                audio: audio,
                excluding: activeReads.map { ListenerTimeRange($0.start, $0.end) }
            )
        }
        return ListenerTimelinePlayback.merged(
            audio: audio,
            ranges: visibleReads.map { ListenerTimeRange($0.start, $0.end) }
        )
    }

    private mutating func change(_ body: (inout PodcastSponsorshipProject) throws -> Void) throws {
        var next = self
        let previous = playbackSegments
        let atBeginning = !timeline.finished &&
            (previous.first == nil || timeline.position == previous.first?.start)
        try body(&next)
        next.reads = next.reads.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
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
        guard let index = reads.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This sponsor read no longer exists")
        }
        return index
    }

    public mutating func save(_ read: SponsorshipRead) throws {
        let value = read.cleaned()
        try change { next in
            if let index = next.reads.firstIndex(where: { $0.id == value.id }) {
                let previous = next.reads[index]
                var updated = value
                updated.status = previous.status
                updated.disclosed = previous.disclosed
                updated.payments = previous.payments
                updated.conversions = previous.conversions
                let contentChanged = previous.sponsor != updated.sponsor ||
                    previous.start != updated.start || previous.end != updated.end ||
                    previous.placement != updated.placement || previous.category != updated.category ||
                    previous.promoCode != updated.promoCode || previous.fee != updated.fee ||
                    previous.talkingPoints.map { $0.text } != updated.talkingPoints.map { $0.text }
                if contentChanged {
                    guard previous.payments.isEmpty else {
                        throw AudioToolError.invalid("Remove recorded payments before changing the terms of this sponsor read")
                    }
                    updated.status = .draft
                    updated.disclosed = false
                    updated.conversions = 0
                    updated.talkingPoints = updated.talkingPoints.map { point in
                        var result = point
                        if let old = previous.talkingPoints.first(where: { $0.id == point.id }),
                           old.text == point.text {
                            result.covered = old.covered
                        } else {
                            result.covered = false
                        }
                        return result
                    }
                } else {
                    updated.talkingPoints = previous.talkingPoints
                }
                next.reads[index] = updated
            } else {
                var added = value
                added.status = .draft
                added.disclosed = false
                added.payments = []
                added.conversions = 0
                for index in added.talkingPoints.indices {
                    added.talkingPoints[index].covered = false
                }
                next.reads.append(added)
            }
        }
    }

    public mutating func setDisclosed(_ id: UUID, _ disclosed: Bool) throws {
        let index = try index(of: id)
        try ensureReviewable(reads[index])
        try change {
            $0.reads[index].disclosed = disclosed
            if !disclosed { $0.reads[index].status = .draft }
        }
    }

    public mutating func setTalkingPoint(_ id: UUID, pointID: UUID, covered: Bool) throws {
        let index = try index(of: id)
        try ensureReviewable(reads[index])
        guard let point = reads[index].talkingPoints.firstIndex(where: { $0.id == pointID }) else {
            throw AudioToolError.invalid("This talking point no longer exists")
        }
        try change {
            $0.reads[index].talkingPoints[point].covered = covered
            if !covered { $0.reads[index].status = .draft }
        }
    }

    private func ensureReviewable(_ read: SponsorshipRead) throws {
        guard read.status == .draft || read.status == .approved else {
            throw AudioToolError.invalid("Reopen this sponsor read before changing its review")
        }
    }

    public mutating func approve(_ id: UUID) throws {
        let index = try index(of: id)
        guard reads[index].status == .draft else {
            throw AudioToolError.invalid("Only draft sponsor reads can be approved")
        }
        guard reads[index].issues.isEmpty else {
            throw AudioToolError.invalid(reads[index].issues.joined(separator: ". "))
        }
        try change { $0.reads[index].status = .approved }
    }

    public mutating func deliver(_ id: UUID) throws {
        let index = try index(of: id)
        guard reads[index].status == .approved else {
            throw AudioToolError.invalid("Approve this sponsor read before marking it delivered")
        }
        try change { $0.reads[index].status = .delivered }
    }

    public mutating func reopen(_ id: UUID) throws {
        let index = try index(of: id)
        guard reads[index].payments.isEmpty else {
            throw AudioToolError.invalid("Remove recorded payments before reopening this sponsor read")
        }
        try change {
            $0.reads[index].status = .draft
            $0.reads[index].conversions = 0
        }
    }

    public mutating func cancel(_ id: UUID) throws {
        let index = try index(of: id)
        guard reads[index].status != .cancelled else {
            throw AudioToolError.invalid("This sponsor read is already cancelled")
        }
        guard reads[index].payments.isEmpty else {
            throw AudioToolError.invalid("Remove recorded payments before cancelling this sponsor read")
        }
        try change {
            $0.reads[index].status = .cancelled
            $0.reads[index].conversions = 0
        }
    }

    public mutating func recordPayment(_ id: UUID, amount: Int, reference: String, date: Date = Date()) throws {
        let index = try index(of: id)
        let read = reads[index]
        guard read.status == .delivered else {
            throw AudioToolError.invalid("Mark this sponsor read delivered before recording a payment")
        }
        guard amount > 0, amount <= read.outstanding else {
            throw AudioToolError.invalid("Enter a payment greater than zero and no more than the outstanding amount")
        }
        let reference = try AudioToolText.name(reference, label: "payment reference", limit: 200)
        guard !reads.contains(where: { other in
            other.payments.contains { $0.reference.caseInsensitiveCompare(reference) == .orderedSame }
        }) else {
            throw AudioToolError.invalid("A payment with this reference is already recorded")
        }
        try change {
            $0.reads[index].payments.append(SponsorshipPayment(amount: amount, reference: reference, date: date))
        }
    }

    public mutating func removePayment(_ id: UUID, paymentID: UUID) throws {
        let index = try index(of: id)
        guard reads[index].payments.contains(where: { $0.id == paymentID }) else {
            throw AudioToolError.invalid("This payment no longer exists")
        }
        try change { $0.reads[index].payments.removeAll { $0.id == paymentID } }
    }

    public mutating func setConversions(_ id: UUID, count: Int) throws {
        let index = try index(of: id)
        guard reads[index].status == .delivered else {
            throw AudioToolError.invalid("Mark this sponsor read delivered before recording conversions")
        }
        try change { $0.reads[index].conversions = count }
    }

    public mutating func remove(_ id: UUID) throws {
        let index = try index(of: id)
        guard reads[index].payments.isEmpty else {
            throw AudioToolError.invalid("Remove recorded payments before deleting this sponsor read")
        }
        try change { $0.reads.removeAll { $0.id == id } }
    }

    public mutating func configureLedger(currency: String, maximumShare: Int) throws {
        if currency != self.currency && !reads.isEmpty {
            throw AudioToolError.invalid("The currency cannot be changed after sponsor reads are added")
        }
        try change {
            $0.currency = currency
            $0.maximumShare = maximumShare
        }
    }

    public mutating func configure(mode: SponsorshipMode) throws {
        try change { next in
            let changed = next.mode != mode
            next.mode = mode
            if changed { next.restart() }
        }
    }

    public func playbackStart(for id: UUID) -> TimeInterval? {
        guard let read = read(id), visibleReads.contains(where: { $0.id == id }) else { return nil }
        if mode == .withoutSponsors {
            return playbackSegments.first(where: { $0.start >= read.end - 0.000001 })?.start
        }
        return playbackSegments.first(where: { $0.start <= read.start && $0.end > read.start })?.start == nil
            ? nil : read.start
    }

    public mutating func select(_ id: UUID) throws {
        guard let start = playbackStart(for: id) else {
            throw AudioToolError.invalid("There is no playable audio for this sponsor read in the current mode")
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
                let removed = next.reads.filter { $0.end > next.audio.end }
                if let paid = removed.first(where: { !$0.payments.isEmpty }) {
                    throw AudioToolError.invalid("Remove the payments for \(paid.sponsor) before removing this sponsor read")
                }
                next.reads.removeAll { $0.end > next.audio.end }
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "There is no audio available with this sponsorship filter")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening with the sponsorship filter")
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
        return try ListenerEntryValidation.encode(SponsorshipDocument(
            format: "audio-player-podcast-sponsorship", version: 1,
            currency: currency, maximumShare: maximumShare, reads: reads
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(SponsorshipDocument.self, from: data)
        guard document.format == "audio-player-podcast-sponsorship", document.version == 1 else {
            throw AudioToolError.invalid("This sponsorship format or version is not supported")
        }
        guard document.reads.count <= 300,
              Set(document.reads.map { $0.id }).count == document.reads.count else {
            throw AudioToolError.invalid("Save up to 300 sponsor reads with unique identifiers")
        }
        if !replacing && !reads.isEmpty && document.currency != currency {
            throw AudioToolError.invalid("The imported sponsorship ledger uses a different currency")
        }
        let imported = try document.reads.map { read -> SponsorshipRead in
            var value = read.cleaned()
            try value.validate(audio: audio)
            value.id = UUID()
            for index in value.talkingPoints.indices { value.talkingPoints[index].id = UUID() }
            for index in value.payments.indices { value.payments[index].id = UUID() }
            return value
        }
        try change { next in
            if replacing {
                if let paid = next.reads.first(where: { !$0.payments.isEmpty }) {
                    throw AudioToolError.invalid("Remove the payments for \(paid.sponsor) before replacing this ledger")
                }
                next.reads = imported
                next.currency = document.currency
                next.maximumShare = document.maximumShare
                next.restart()
            } else {
                let existingReferences = Set(next.reads.flatMap { $0.payments }.map { $0.reference.lowercased() })
                for read in imported {
                    for payment in read.payments where existingReferences.contains(payment.reference.lowercased()) {
                        throw AudioToolError.invalid("A payment with reference \(payment.reference) is already recorded")
                    }
                }
                if next.reads.isEmpty {
                    next.currency = document.currency
                    next.maximumShare = document.maximumShare
                }
                next.reads += imported
            }
        }
    }

    public func csvData() -> Data {
        var rows = ["sponsor,start_seconds,end_seconds,placement,category,promo_code,status,currency,fee,paid,outstanding,conversions,disclosed,talking_points,notes"]
        for read in visibleReads {
            let points = read.talkingPoints.map { ($0.covered ? "[x] " : "[ ] ") + $0.text }.joined(separator: "; ")
            rows.append([
                ListenerCSV.field(read.sponsor),
                String(read.start),
                String(read.end),
                ListenerCSV.field(read.placement.title),
                ListenerCSV.field(read.category),
                ListenerCSV.field(read.promoCode),
                ListenerCSV.field(read.status.title),
                ListenerCSV.field(currency),
                SponsorshipMoney.format(read.fee),
                SponsorshipMoney.format(read.paid),
                SponsorshipMoney.format(read.outstanding),
                String(read.conversions),
                read.disclosed ? "yes" : "no",
                ListenerCSV.field(points),
                ListenerCSV.field(read.notes)
            ].joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}
