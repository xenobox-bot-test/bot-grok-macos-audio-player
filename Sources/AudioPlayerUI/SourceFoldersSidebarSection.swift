import SwiftUI
import AudioPlayerCore

public struct SourceFolderItem: Identifiable, Equatable, Sendable {
    public let url: URL
    public let isPresent: Bool

    public init(url: URL, isPresent: Bool) {
        self.url = url
        self.isPresent = isPresent
    }

    public var id: String {
        LibrarySourceFolders.normalizedKey(url)
    }

    public var name: String {
        let name = url.standardizedFileURL.lastPathComponent
        return name.isEmpty || name == "/" ? url.path : name
    }

    public var path: String {
        url.standardizedFileURL.path
    }

    public var statusText: String {
        isPresent ? "Available" : "Missing"
    }

    public var systemImage: String {
        isPresent ? "folder" : "folder.badge.questionmark"
    }
}

public struct SourceFoldersSidebarSection: View {
    @ObservedObject private var model: PlayerViewModel
    private let onRequestAddFolder: (() -> Void)?

    public init(model: PlayerViewModel, onRequestAddFolder: (() -> Void)? = nil) {
        self.model = model
        self.onRequestAddFolder = onRequestAddFolder
    }

    public var body: some View {
        Section {
            if model.sourceFolderItems.isEmpty {
                Text("No source folders")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.sourceFolderItems) { item in
                    SourceFolderRowView(item: item) {
                        model.removeLibrarySourceFolder(item.url)
                    }
                }
            }
            HStack(spacing: 12) {
                Button {
                    onRequestAddFolder?()
                } label: {
                    Label("Add Folder", systemImage: "folder.badge.plus")
                }
                .disabled(onRequestAddFolder == nil)
                Button {
                    Task { await model.refreshLibrary() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(model.librarySourceFolders.isEmpty)
                if model.missingSourceFolderCount > 0 {
                    Button {
                        model.removeMissingSourceFolders()
                    } label: {
                        Label("Remove Missing", systemImage: "trash")
                    }
                }
            }
            .buttonStyle(.borderless)
            .font(.caption)
            if !model.sourceFolderItems.isEmpty {
                Toggle(isOn: Binding(
                    get: { model.isSourceFolderWatchEnabled },
                    set: { model.setSourceFolderWatchEnabled($0) }
                )) {
                    Label("Watch for New Files", systemImage: model.sourceFolderWatchSymbolName)
                }
                .toggleStyle(.checkbox)
                .font(.caption)
                .accessibilityIdentifier("sourceFolderWatchToggle")
                Text(model.sourceFolderWatchStatusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("sourceFolderWatchStatus")
            }
        } header: {
            Text(model.sourceFoldersSectionTitle)
        }
    }
}

struct SourceFolderRowView: View {
    let item: SourceFolderItem
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: item.systemImage)
                .foregroundStyle(item.isPresent ? Color.secondary : Color.orange)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .lineLimit(1)
                Text(item.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            if !item.isPresent {
                Text(item.statusText)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Button(action: onRemove) {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .help("Remove source folder")
        }
        .help(item.path)
        .contextMenu {
            Button("Remove Source Folder", role: .destructive, action: onRemove)
        }
    }
}
