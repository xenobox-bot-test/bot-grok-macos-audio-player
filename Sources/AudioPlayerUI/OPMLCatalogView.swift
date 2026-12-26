import SwiftUI
import AudioPlayerCore

public struct OPMLCatalogView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void

    @State private var titleInput = ""
    @State private var feedURLInput = ""
    @State private var siteURLInput = ""
    @State private var folderInput = ""
    @State private var notesInput = ""
    @State private var opmlImportText = ""
    @State private var isImportExpanded = false

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerBar
            bannerArea
            filterBar
            addEntryForm
            Divider()
            entryList
        }
        .padding(16)
        .frame(minWidth: 780, minHeight: 540)
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("OPML & Podcast Subscription Catalog")
                    .font(.title2.bold())
                Text("\(model.opmlCatalogPreferences.entries.count) feed(s) · \(model.opmlCatalogFolders.count) folder(s) · \(model.opmlCatalogAuditIssues.count) audit note(s)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Auto-Link Local Shows") {
                _ = model.autoLinkOPMLSubscriptionsToLibrary()
            }
            Button(isImportExpanded ? "Hide OPML Import" : "Import OPML") {
                isImportExpanded.toggle()
            }
            Button("Copy OPML 2.0") {
                _ = model.copyOPMLCatalogXML()
            }
            .disabled(model.opmlCatalogPreferences.entries.isEmpty)
            Button("Done", action: onClose)
                .keyboardShortcut(.cancelAction)
        }
    }

    @ViewBuilder
    private var bannerArea: some View {
        if let errorText = model.opmlCatalogErrorText {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Text(errorText)
                    .font(.callout)
                Spacer()
            }
            .padding(8)
            .background(Color.red.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        if let statusText = model.opmlCatalogStatusText {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text(statusText)
                    .font(.callout)
                Spacer()
            }
            .padding(8)
            .background(Color.green.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        if isImportExpanded {
            VStack(alignment: .leading, spacing: 6) {
                Text("Paste OPML 2.0 XML")
                    .font(.caption.bold())
                TextEditor(text: $opmlImportText)
                    .font(.system(.caption, design: .monospaced))
                    .frame(height: 84)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
                HStack {
                    Button("Preview") {
                        _ = model.previewOPMLImport(opmlImportText)
                    }
                    .disabled(opmlImportText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Spacer()
                    Button("Import Feeds") {
                        if model.importOPMLCatalog(opmlImportText) != nil {
                            opmlImportText = ""
                            isImportExpanded = false
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(opmlImportText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(8)
            .background(Color.secondary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private var filterBar: some View {
        HStack(spacing: 10) {
            TextField("Search feeds, folders, notes", text: $model.opmlCatalogSearchText)
                .textFieldStyle(.roundedBorder)
            Picker(
                "Folder",
                selection: Binding(
                    get: { model.opmlCatalogPreferences.selectedFolder ?? "" },
                    set: { model.setOPMLSelectedFolder($0.isEmpty ? nil : $0) }
                )
            ) {
                Text("All Folders").tag("")
                ForEach(model.opmlCatalogFolders, id: \.self) { folder in
                    Text(folder).tag(folder)
                }
            }
            .frame(width: 160)
            Picker(
                "Sort",
                selection: Binding(
                    get: { model.opmlCatalogPreferences.sortOrder },
                    set: { model.setOPMLSortOrder($0) }
                )
            ) {
                ForEach(OPMLCatalogSortOrder.allCases) { order in
                    Text(order.displayName).tag(order)
                }
            }
            .frame(width: 170)
            Toggle(
                "Exclude muted in export",
                isOn: Binding(
                    get: { model.opmlCatalogPreferences.excludeMutedFromExport },
                    set: { model.setOPMLExcludeMutedFromExport($0) }
                )
            )
            .toggleStyle(.checkbox)
        }
    }

    private var addEntryForm: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("Podcast title", text: $titleInput)
                    .textFieldStyle(.roundedBorder)
                TextField("RSS / Atom feed URL (https://...)", text: $feedURLInput)
                    .textFieldStyle(.roundedBorder)
                TextField("Folder", text: $folderInput)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 130)
            }
            HStack(spacing: 8) {
                TextField("Website URL (optional)", text: $siteURLInput)
                    .textFieldStyle(.roundedBorder)
                TextField("Notes (optional)", text: $notesInput)
                    .textFieldStyle(.roundedBorder)
                Button("Add Feed") {
                    if model.addOPMLSubscription(
                        title: titleInput,
                        feedURL: feedURLInput,
                        siteURL: siteURLInput,
                        folderName: folderInput,
                        notes: notesInput
                    ) != nil {
                        titleInput = ""
                        feedURLInput = ""
                        siteURLInput = ""
                        folderInput = ""
                        notesInput = ""
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private var entryList: some View {
        let entries = model.visibleOPMLEntries
        if entries.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("No subscriptions match. Add a feed above or import an OPML 2.0 file.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(entries) { entry in
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(entry.title)
                                .font(.callout.bold())
                            if !entry.folderName.isEmpty {
                                Text(entry.folderName)
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.14))
                                    .clipShape(Capsule())
                            }
                            if entry.linkedShowKey != nil {
                                Label("Linked", systemImage: "link")
                                    .font(.caption2)
                                    .foregroundStyle(.green)
                            }
                            if entry.isMuted {
                                Text("Muted")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }
                        }
                        Text(entry.feedURL)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if !entry.notes.isEmpty {
                            Text(entry.notes)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if entry.linkedShowKey != nil {
                        Button("Queue Unplayed") {
                            _ = model.queueUnplayedEpisodesForOPMLEntry(id: entry.id)
                        }
                    }
                    Button(entry.isMuted ? "Unmute" : "Mute") {
                        _ = model.toggleOPMLSubscriptionMuted(id: entry.id)
                    }
                    Button(role: .destructive) {
                        _ = model.deleteOPMLSubscription(id: entry.id)
                    } label: {
                        Image(systemName: "trash")
                    }
                }
                .padding(.vertical, 3)
            }
            .listStyle(.inset)
        }
    }
}
