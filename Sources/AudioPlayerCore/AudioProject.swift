import Foundation

public struct AudioProjectCursor: Equatable, Sendable {
    public var segment: AudioToolSegment
    public var position: TimeInterval

    public init(segment: AudioToolSegment, position: TimeInterval) {
        self.segment = segment
        self.position = position
    }
}

public enum AudioProjectAdvance: Equatable, Sendable {
    case continuePlaying
    case stop(String)
}

public protocol AudioProject: Codable, Equatable, Identifiable, Sendable where ID == UUID {
    var id: UUID { get set }
    var name: String { get set }
    static var kindName: String { get }
    func validate() throws
    mutating func preparePlayback() throws
    func playbackCursor() throws -> AudioProjectCursor
    mutating func recordPlayback(_ position: TimeInterval)
    mutating func recordPlaybackDiscontinuity(_ position: TimeInterval)
    mutating func advancePlayback() throws -> AudioProjectAdvance
    mutating func seekPlayback(to position: TimeInterval) throws
    func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction
    func blockedPlaybackState() -> Self?
    func resolvedSeekPosition(for requested: TimeInterval) throws -> TimeInterval
}

public enum AudioProjectSeekAction: Equatable, Sendable {
    case keep
    case restart
    case stop
}

public extension AudioProject {
    mutating func recordPlaybackDiscontinuity(_ position: TimeInterval) {
        recordPlayback(position)
    }

    func blockedPlaybackState() -> Self? { nil }

    func resolvedSeekPosition(for requested: TimeInterval) throws -> TimeInterval { requested }

    func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        .keep
    }
}

public struct AudioProjectState<Project: AudioProject>: StudyPersistedState {
    public var projects: [Project] = []
    public var selectedID: UUID?

    public init() {}

    public var selected: Project? {
        projects.first { $0.id == selectedID }
    }

    public func validate() throws {
        guard projects.count <= 50 else {
            throw AudioToolError.invalid("You can save up to 50 \(Project.kindName) projects")
        }
        guard Set(projects.map(\.id)).count == projects.count else {
            throw AudioToolError.invalid("Saved projects contain duplicate identifiers")
        }
        if let selectedID, !projects.contains(where: { $0.id == selectedID }) {
            throw AudioToolError.invalid("The selected project no longer exists")
        }
        for project in projects {
            guard try AudioToolText.name(project.name) == project.name else {
                throw AudioToolError.invalid("Project names cannot start or end with whitespace")
            }
            try project.validate()
        }
    }
}
