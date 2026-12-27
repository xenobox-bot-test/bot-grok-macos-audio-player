import Foundation

public struct ListenerSalvageResult<Project: AudioProject>: Sendable {
    public var state: AudioProjectState<Project>
    public var discarded: Int
}

private struct ListenerLossyProject<Project: AudioProject>: Decodable {
    let value: Project?

    init(from decoder: Decoder) throws {
        value = try? Project(from: decoder)
    }
}

private struct ListenerLossyState<Project: AudioProject>: Decodable {
    let projects: [ListenerLossyProject<Project>]
    let selectedID: UUID?

    private enum CodingKeys: String, CodingKey {
        case projects
        case selectedID
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        projects = try container.decode([ListenerLossyProject<Project>].self, forKey: .projects)
        selectedID = try? container.decodeIfPresent(UUID.self, forKey: .selectedID)
    }
}

public enum ListenerProjectRecovery {
    public static func salvage<Project: AudioProject>(_ data: Data, as type: Project.Type) throws -> ListenerSalvageResult<Project> {
        let decoded: ListenerLossyState<Project>
        do {
            decoded = try JSONDecoder().decode(ListenerLossyState<Project>.self, from: data)
        } catch {
            throw AudioToolError.invalid("No individual projects could be recovered from this file. Reset the saved data to keep a backup and start again")
        }
        var state = AudioProjectState<Project>()
        var seen = Set<UUID>()
        var discarded = 0
        for entry in decoded.projects {
            guard let project = entry.value else {
                discarded += 1
                continue
            }
            do {
                guard try AudioToolText.name(project.name) == project.name,
                      !seen.contains(project.id), state.projects.count < 50 else {
                    discarded += 1
                    continue
                }
                try project.validate()
                seen.insert(project.id)
                state.projects.append(project)
            } catch {
                discarded += 1
            }
        }
        guard !state.projects.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any recoverable projects")
        }
        if let selected = decoded.selectedID, seen.contains(selected) {
            state.selectedID = selected
        } else {
            state.selectedID = state.projects.first?.id
        }
        try state.validate()
        return ListenerSalvageResult(state: state, discarded: discarded)
    }
}

public enum ListenerCSV {
    public static func field(_ value: String) -> String {
        var text = value
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = trimmed.first, "=+-@".contains(first) {
            text = "'" + text
        }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
