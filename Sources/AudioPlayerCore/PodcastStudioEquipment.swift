import Foundation

public enum StudioEquipmentKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case microphone
    case recorder
    case headphones
    case camera
    case accessory

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .microphone: return "Microphone"
        case .recorder: return "Recorder"
        case .headphones: return "Headphones"
        case .camera: return "Camera"
        case .accessory: return "Accessory"
        }
    }
}

public enum StudioReservationStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case requested
    case reserved
    case checkedOut
    case returned
    case cancelled

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .requested: return "Requested"
        case .reserved: return "Reserved"
        case .checkedOut: return "Checked Out"
        case .returned: return "Returned"
        case .cancelled: return "Cancelled"
        }
    }

    public var occupiesEquipment: Bool {
        self == .reserved || self == .checkedOut || self == .returned
    }
}

public enum StudioEquipmentFilter: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case requested
    case reserved
    case checkedOut
    case returned
    case cancelled

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Reservations"
        case .requested: return "Requested"
        case .reserved: return "Reserved"
        case .checkedOut: return "Checked Out"
        case .returned: return "Returned"
        case .cancelled: return "Cancelled"
        }
    }

    public func includes(_ status: StudioReservationStatus) -> Bool {
        switch self {
        case .all: return true
        case .requested: return status == .requested
        case .reserved: return status == .reserved
        case .checkedOut: return status == .checkedOut
        case .returned: return status == .returned
        case .cancelled: return status == .cancelled
        }
    }
}

public struct StudioEquipmentItem: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var kind: StudioEquipmentKind
    public var quantity: Int
    public var maintenance: Bool
    public var maintenanceNote: String

    public init(id: UUID = UUID(), name: String, kind: StudioEquipmentKind = .microphone, quantity: Int = 1) {
        self.id = id
        self.name = name
        self.kind = kind
        self.quantity = quantity
        self.maintenance = false
        self.maintenanceNote = ""
    }

    public func validate() throws {
        try ListenerEntryValidation.text(name, label: "equipment name", limit: 200)
        try ListenerEntryValidation.note(maintenanceNote, limit: 1000)
        guard (1...100).contains(quantity) else {
            throw AudioToolError.invalid("Equipment quantity must be between 1 and 100")
        }
        if maintenance {
            try ListenerEntryValidation.text(maintenanceNote, label: "maintenance reason", limit: 1000)
        }
    }
}

public struct StudioEquipmentReservation: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var borrower: String
    public var equipmentID: UUID?
    public var quantity: Int
    public var start: TimeInterval
    public var end: TimeInterval
    public var status: StudioReservationStatus
    public var returnNote: String

    public init(id: UUID = UUID(), title: String = "", borrower: String = "",
                equipmentID: UUID? = nil, quantity: Int = 1,
                start: TimeInterval = 0, end: TimeInterval = 5) {
        self.id = id
        self.title = title
        self.borrower = borrower
        self.equipmentID = equipmentID
        self.quantity = quantity
        self.start = start
        self.end = end
        self.status = .requested
        self.returnNote = ""
    }

    public func cleaned() -> StudioEquipmentReservation {
        var value = self
        value.title = AudioToolText.clean(title)
        value.borrower = AudioToolText.clean(borrower)
        value.returnNote = AudioToolText.clean(returnNote)
        return value
    }

    public func validate(audio: AudioToolSegment) throws {
        try ListenerEntryValidation.range(start: start, end: end, audio: audio)
        try ListenerEntryValidation.text(title, label: "reservation title", limit: 200)
        try ListenerEntryValidation.text(borrower, label: "borrower", limit: 200)
        try ListenerEntryValidation.note(returnNote, limit: 1000)
        guard (1...100).contains(quantity) else {
            throw AudioToolError.invalid("Reserved quantity must be between 1 and 100")
        }
    }
}

public struct PodcastStudioEquipmentDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var equipment: [StudioEquipmentItem]
    public var reservations: [StudioEquipmentReservation]
}

public struct PodcastStudioEquipmentProject: AudioProject {
    public static let kindName = "podcast studio equipment"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var equipment: [StudioEquipmentItem] = []
    public var reservations: [StudioEquipmentReservation] = []
    public var filter = StudioEquipmentFilter.all
    public var timeline = ListenerTimelinePlayback()

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public var visibleReservations: [StudioEquipmentReservation] {
        reservations.filter { filter.includes($0.status) }
    }

    public var playbackSegments: [AudioToolSegment] {
        ListenerTimelinePlayback.merged(
            audio: audio,
            ranges: visibleReservations.filter { $0.status != .cancelled }.map { ListenerTimeRange($0.start, $0.end) }
        )
    }

    public func item(_ id: UUID?) -> StudioEquipmentItem? {
        guard let id else { return nil }
        return equipment.first { $0.id == id }
    }

    public func peakUsage(equipmentID: UUID, start: TimeInterval, end: TimeInterval,
                          excluding: UUID? = nil) -> Int {
        let relevant = reservations.filter {
            $0.id != excluding && $0.equipmentID == equipmentID && $0.status.occupiesEquipment &&
            $0.start < end && start < $0.end
        }
        var points: [TimeInterval] = [start]
        points += relevant.map { $0.start }.filter { $0 > start && $0 < end }
        var peak = 0
        for point in points {
            let used = relevant.filter { $0.start <= point && point < $0.end }.reduce(0) { $0 + $1.quantity }
            peak = max(peak, used)
        }
        return peak
    }

    public func availableQuantity(for reservation: StudioEquipmentReservation, equipmentID: UUID) -> Int {
        guard let equipment = item(equipmentID), !equipment.maintenance else { return 0 }
        return max(0, equipment.quantity - peakUsage(
            equipmentID: equipmentID, start: reservation.start, end: reservation.end,
            excluding: reservation.id
        ))
    }

    public func alternatives(for reservation: StudioEquipmentReservation) -> [StudioEquipmentItem] {
        guard let current = item(reservation.equipmentID) else {
            return equipment.filter { availableQuantity(for: reservation, equipmentID: $0.id) >= reservation.quantity }
        }
        return equipment.filter {
            $0.id != current.id && $0.kind == current.kind &&
            availableQuantity(for: reservation, equipmentID: $0.id) >= reservation.quantity
        }
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard equipment.count <= 100, Set(equipment.map { $0.id }).count == equipment.count else {
            throw AudioToolError.invalid("Save up to 100 equipment items with unique identifiers")
        }
        guard Set(equipment.map { $0.name.lowercased() }).count == equipment.count else {
            throw AudioToolError.invalid("Equipment names must be unique")
        }
        guard reservations.count <= 300, Set(reservations.map { $0.id }).count == reservations.count else {
            throw AudioToolError.invalid("Save up to 300 reservations with unique identifiers")
        }
        for item in equipment { try item.validate() }
        for (index, reservation) in reservations.enumerated() {
            try reservation.validate(audio: audio)
            if index > 0 && reservations[index - 1].start > reservation.start {
                throw AudioToolError.invalid("Equipment reservations must be in time order")
            }
            if let equipmentID = reservation.equipmentID {
                guard let equipment = item(equipmentID) else {
                    throw AudioToolError.invalid("A reservation refers to equipment that no longer exists")
                }
                if reservation.status == .reserved || reservation.status == .checkedOut {
                    guard !equipment.maintenance else {
                        throw AudioToolError.invalid("\(equipment.name) is under maintenance")
                    }
                }
                if reservation.status.occupiesEquipment {
                    let used = peakUsage(equipmentID: equipmentID, start: reservation.start,
                                         end: reservation.end, excluding: reservation.id)
                    guard used + reservation.quantity <= equipment.quantity else {
                        throw AudioToolError.invalid("Not enough \(equipment.name) available for \(reservation.title)")
                    }
                }
            } else if reservation.status.occupiesEquipment {
                throw AudioToolError.invalid("Assign equipment before confirming a reservation")
            }
        }
    }

    private func index(of id: UUID) throws -> Int {
        guard let index = reservations.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This equipment reservation no longer exists")
        }
        return index
    }

    private func equipmentIndex(of id: UUID) throws -> Int {
        guard let index = equipment.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This equipment no longer exists")
        }
        return index
    }

    private static func sorted(_ values: [StudioEquipmentReservation]) -> [StudioEquipmentReservation] {
        values.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset :
                $0.element.start < $1.element.start
        }.map { $0.element }
    }

    public mutating func saveEquipment(_ equipment: StudioEquipmentItem) throws {
        var value = equipment
        value.name = try AudioToolText.name(equipment.name, label: "equipment name", limit: 200)
        try value.validate()
        let cleaned = value
        try change { next in
            if let index = next.equipment.firstIndex(where: { $0.id == cleaned.id }) {
                var updated = cleaned
                updated.maintenance = next.equipment[index].maintenance
                updated.maintenanceNote = next.equipment[index].maintenanceNote
                next.equipment[index] = updated
            } else {
                var added = cleaned
                added.maintenance = false
                added.maintenanceNote = ""
                next.equipment.append(added)
            }
        }
    }

    public mutating func removeEquipment(_ id: UUID) throws {
        let index = try equipmentIndex(of: id)
        guard !reservations.contains(where: { $0.equipmentID == id }) else {
            throw AudioToolError.invalid("Remove or reassign reservations for this equipment before deleting it")
        }
        try change { $0.equipment.remove(at: index) }
    }

    public mutating func setMaintenance(_ id: UUID, enabled: Bool, reason: String = "") throws {
        let index = try equipmentIndex(of: id)
        let note = enabled ? try AudioToolText.name(reason, label: "maintenance reason", limit: 1000) : ""
        try change { next in
            next.equipment[index].maintenance = enabled
            next.equipment[index].maintenanceNote = note
            if enabled {
                for reservationIndex in next.reservations.indices {
                    if next.reservations[reservationIndex].equipmentID == id &&
                        next.reservations[reservationIndex].status == .reserved {
                        next.reservations[reservationIndex].status = .requested
                    }
                }
                if next.reservations.contains(where: { $0.equipmentID == id && $0.status == .checkedOut }) {
                    throw AudioToolError.invalid("Return checked-out equipment before sending it to maintenance")
                }
            }
        }
    }

    public mutating func save(_ reservation: StudioEquipmentReservation) throws {
        let value = reservation.cleaned()
        try value.validate(audio: audio)
        try change { next in
            if let index = next.reservations.firstIndex(where: { $0.id == value.id }) {
                let previous = next.reservations[index]
                guard previous.status == .requested || previous.status == .reserved else {
                    throw AudioToolError.invalid("Only requested or reserved equipment can be edited")
                }
                var updated = value
                updated.status = .requested
                updated.returnNote = ""
                next.reservations[index] = updated
            } else {
                var added = value
                added.status = .requested
                added.returnNote = ""
                next.reservations.append(added)
            }
            next.reservations = Self.sorted(next.reservations)
        }
    }

    public mutating func confirm(_ id: UUID) throws {
        let index = try index(of: id)
        let reservation = reservations[index]
        guard reservation.status == .requested else {
            throw AudioToolError.invalid("Only requested reservations can be confirmed")
        }
        guard let equipment = item(reservation.equipmentID) else {
            throw AudioToolError.invalid("Assign equipment before confirming a reservation")
        }
        guard !equipment.maintenance else {
            throw AudioToolError.invalid("\(equipment.name) is under maintenance")
        }
        guard availableQuantity(for: reservation, equipmentID: equipment.id) >= reservation.quantity else {
            throw AudioToolError.invalid("Not enough \(equipment.name) available for \(reservation.title)")
        }
        try change { $0.reservations[index].status = .reserved }
    }

    public mutating func reassign(_ id: UUID, to equipmentID: UUID) throws {
        let index = try index(of: id)
        guard reservations[index].status == .requested || reservations[index].status == .reserved else {
            throw AudioToolError.invalid("Only requested or reserved equipment can be reassigned")
        }
        _ = try equipmentIndex(of: equipmentID)
        try change { next in
            next.reservations[index].equipmentID = equipmentID
            next.reservations[index].status = .requested
            try next.confirm(id)
        }
    }

    public mutating func checkOut(_ id: UUID) throws {
        let index = try index(of: id)
        guard reservations[index].status == .reserved else {
            throw AudioToolError.invalid("Confirm this reservation before checking out equipment")
        }
        let reservation = reservations[index]
        guard let equipment = item(reservation.equipmentID) else {
            throw AudioToolError.invalid("Assign equipment before checking it out")
        }
        let checkedOut = reservations.filter {
            $0.equipmentID == equipment.id && $0.status == .checkedOut
        }.reduce(0) { $0 + $1.quantity }
        guard checkedOut + reservation.quantity <= equipment.quantity else {
            throw AudioToolError.invalid("Wait until previously checked-out \(equipment.name) is returned")
        }
        try change { $0.reservations[index].status = .checkedOut }
    }

    public mutating func returnEquipment(_ id: UUID, note: String = "") throws {
        let index = try index(of: id)
        guard reservations[index].status == .checkedOut else {
            throw AudioToolError.invalid("Only checked-out equipment can be returned")
        }
        let cleaned = AudioToolText.clean(note)
        try ListenerEntryValidation.note(cleaned, limit: 1000)
        try change {
            $0.reservations[index].status = .returned
            $0.reservations[index].returnNote = cleaned
        }
    }

    public mutating func cancel(_ id: UUID) throws {
        let index = try index(of: id)
        guard reservations[index].status == .requested || reservations[index].status == .reserved else {
            throw AudioToolError.invalid("Only requested or reserved equipment can be cancelled")
        }
        try change { $0.reservations[index].status = .cancelled }
    }

    public mutating func reopen(_ id: UUID) throws {
        let index = try index(of: id)
        guard reservations[index].status == .cancelled else {
            throw AudioToolError.invalid("Only cancelled reservations can be reopened")
        }
        try change { $0.reservations[index].status = .requested }
    }

    public mutating func remove(_ id: UUID) throws {
        let index = try index(of: id)
        guard reservations[index].status != .checkedOut else {
            throw AudioToolError.invalid("Return checked-out equipment before deleting its reservation")
        }
        try change { $0.reservations.remove(at: index) }
    }

    public mutating func setFilter(_ value: StudioEquipmentFilter) throws {
        try change { $0.filter = value }
    }

    public mutating func select(_ id: UUID) throws {
        guard let reservation = visibleReservations.first(where: { $0.id == id }),
              reservation.status != .cancelled else {
            throw AudioToolError.invalid("This reservation is hidden, cancelled, or no longer exists")
        }
        try seekPlayback(to: reservation.start)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                guard !next.reservations.contains(where: { $0.end > next.audio.end && $0.status == .checkedOut }) else {
                    throw AudioToolError.invalid("Return checked-out equipment before removing reservations beyond the end")
                }
                next.reservations.removeAll { $0.end > next.audio.end }
            }
            next.restart()
        }
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(PodcastStudioEquipmentDocument(
            format: "audio-player-podcast-studio-equipment", version: 1,
            equipment: equipment, reservations: reservations
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(PodcastStudioEquipmentDocument.self, from: data)
        guard document.format == "audio-player-podcast-studio-equipment", document.version == 1 else {
            throw AudioToolError.invalid("This studio equipment format or version is not supported")
        }
        var imported = self
        imported.equipment = document.equipment
        imported.reservations = document.reservations
        try imported.validate()

        var mapping: [UUID: UUID] = [:]
        var newEquipment: [StudioEquipmentItem] = []
        let existing = replacing ? [] : equipment
        for original in document.equipment {
            if let match = existing.first(where: { $0.name.lowercased() == original.name.lowercased() }) {
                guard match.kind == original.kind, match.quantity == original.quantity,
                      match.maintenance == original.maintenance else {
                    throw AudioToolError.invalid("Imported equipment conflicts with existing equipment named \(original.name)")
                }
                mapping[original.id] = match.id
            } else {
                var added = original
                added.id = UUID()
                mapping[original.id] = added.id
                newEquipment.append(added)
            }
        }
        var newReservations: [StudioEquipmentReservation] = []
        for original in document.reservations {
            var added = original
            added.id = UUID()
            if let equipmentID = original.equipmentID {
                guard let mapped = mapping[equipmentID] else {
                    throw AudioToolError.invalid("Imported reservation refers to missing equipment")
                }
                added.equipmentID = mapped
            }
            newReservations.append(added)
        }
        let finalReservations = newReservations
        try change { next in
            if !replacing || !next.reservations.contains(where: { $0.status == .checkedOut }) {
                next.equipment = existing + newEquipment
                next.reservations = Self.sorted((replacing ? [] : next.reservations) + finalReservations)
                if replacing { next.restart() }
            } else {
                throw AudioToolError.invalid("Return checked-out equipment before replacing reservations")
            }
        }
    }

    public func csvData() -> Data {
        var rows = ["title,borrower,equipment,quantity,start_seconds,end_seconds,status,return_note"]
        for reservation in visibleReservations {
            rows.append([
                reservation.title, reservation.borrower, item(reservation.equipmentID)?.name ?? "",
                String(reservation.quantity), String(reservation.start), String(reservation.end),
                reservation.status.title, reservation.returnNote
            ].map { ListenerCSV.field($0) }.joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}

extension PodcastStudioEquipmentProject {
    public var position: TimeInterval { timeline.position }

    mutating func change(_ body: (inout PodcastStudioEquipmentProject) throws -> Void) throws {
        var next = self
        let previous = playbackSegments
        try body(&next)
        try next.validate()
        let segments = next.playbackSegments
        if previous != segments {
            if segments.isEmpty {
                next.timeline = ListenerTimelinePlayback()
            } else if previous.isEmpty || next.timeline.finished || next.timeline.position == previous.first?.start {
                next.timeline.restart(segments, audio: next.audio)
            } else {
                next.timeline.reconcile(segments, audio: next.audio)
            }
        }
        try next.validate()
        self = next
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio, emptyMessage: "There are no equipment reservations available with this filter")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the equipment reservations")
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
}
