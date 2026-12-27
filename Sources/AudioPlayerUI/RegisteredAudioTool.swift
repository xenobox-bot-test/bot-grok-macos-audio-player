import Foundation

@MainActor
protocol RegisteredAudioTool: AnyObject {
    var isActive: Bool { get }
    func relinquish()
    func releaseIfPlayerChanged()
}

extension CueAlbumModel: RegisteredAudioTool {}
extension PLSPlaylistModel: RegisteredAudioTool {}
extension RecordingComparisonModel: RegisteredAudioTool {}

struct WeakRegisteredAudioTool {
    weak var tool: (any RegisteredAudioTool)?
}

extension PlayerViewModel {
    func registerAudioTool(_ tool: any RegisteredAudioTool) {
        registeredAudioTools.removeAll { $0.tool == nil || $0.tool === tool }
        registeredAudioTools.append(WeakRegisteredAudioTool(tool: tool))
    }

    func relinquishRegisteredAudioTools(except current: AnyObject? = nil) {
        registeredAudioTools.removeAll { $0.tool == nil }
        for entry in registeredAudioTools {
            guard let tool = entry.tool, tool.isActive else { continue }
            if let current, tool === current { continue }
            tool.relinquish()
        }
    }

    func releaseChangedRegisteredAudioTools() {
        for entry in registeredAudioTools {
            entry.tool?.releaseIfPlayerChanged()
        }
    }
}
