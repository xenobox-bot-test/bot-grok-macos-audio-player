import AppKit
import UniformTypeIdentifiers
import AudioPlayerCore

@MainActor
public enum AudioImportPanel {
    public static func configureFolderPanel() -> NSOpenPanel {
        configureFolderPanel(NSOpenPanel())
    }

    public static func configureFolderPanel(_ panel: NSOpenPanel) -> NSOpenPanel {
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = false
        panel.prompt = "Import"
        return panel
    }

    public static func configureFilePanel() -> NSOpenPanel {
        configureFilePanel(NSOpenPanel())
    }

    public static func configureFilePanel(_ panel: NSOpenPanel) -> NSOpenPanel {
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = false
        panel.prompt = "Import"
        panel.allowedContentTypes = supportedContentTypes
        return panel
    }

    public static var supportedContentTypes: [UTType] {
        AudioLibraryImporter.supportedExtensions.sorted().compactMap { UTType(filenameExtension: $0) }
    }
}
