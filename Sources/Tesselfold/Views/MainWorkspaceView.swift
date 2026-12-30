import AppKit
import SwiftUI
import UniformTypeIdentifiers

public struct MainWorkspaceView: View {
    @Environment(\.colorScheme) private var colorScheme

    private let settings = AppSettings.shared
    private let coordinator = WindowCoordinator.shared
    private let workspace = WorkspaceManager.shared

    @State private var searchQuery: String = ""
    @State private var newNoteTitle: String = ""
    @State private var isDropTargeted: Bool = false

    @State private var currentPage: Int = 1
    @State private var pageInputText: String = ""
    @State private var pageValidationMessage: String?

    private let pageSize = 8

    public init() {}

    private var filteredResults: [BooleanSearchEngine.SearchResult] {
        BooleanSearchEngine.filter(workspace.documents, query: searchQuery)
    }

    private var totalPages: Int {
        max(1, Int(ceil(Double(filteredResults.count) / Double(pageSize))))
    }

    private var clampedCurrentPage: Int {
        min(max(1, currentPage), totalPages)
    }

    private var pagedResults: [BooleanSearchEngine.SearchResult] {
        let page = clampedCurrentPage
        let start = (page - 1) * pageSize
        guard start < filteredResults.count else { return [] }
        let end = min(start + pageSize, filteredResults.count)
        return Array(filteredResults[start..<end])
    }

    public var body: some View {
        let palette = MonochromePalette(colorScheme: colorScheme)

        VStack(spacing: 0) {
            // Top Header Bar with Top-Right Monochrome Gear Symbol Button (Settings Toggle)
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tesselfold")
                        .font(TesselfoldTypography.title)
                        .foregroundStyle(palette.primaryText)
                    Text("Local-first multi-view document workspace & interactive knowledge graph")
                        .font(TesselfoldTypography.body)
                        .foregroundStyle(palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 16)

                TesselfoldButton("Global Graph", systemImage: "point.3.connected.trianglepath.dotted") {
                    coordinator.showGlobalGraphWindow()
                }

                if !coordinator.openDocumentSessions.isEmpty {
                    TesselfoldButton("Arrange All (\(coordinator.openDocumentSessions.count))", systemImage: "square.grid.2x2") {
                        coordinator.arrangeAllDocumentWindows()
                    }
                }

                TesselfoldButton(
                    "Settings",
                    systemImage: "gearshape.fill",
                    isSelected: coordinator.isSettingsVisible
                ) {
                    coordinator.toggleSettingsWindow(focusSection: .general)
                }
                .accessibilityLabel("Toggle Settings Window")
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)

            Rectangle()
                .fill(palette.border)
                .frame(height: 1)

            // Vertically Scrollable Workspace Body
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 18) {
                    // 1. Save Document Folder & Import Controls
                    saveFolderSection(palette: palette)

                    // 2. Alternating Black & White Dotted-Line Drag-and-Drop Zone
                    dropZoneSection(palette: palette)

                    // 3. Boolean & Operator Search Bar
                    searchSection(palette: palette)

                    // 4. Document Library + Standardized Paginator (Page # + Go To)
                    documentLibrarySection(palette: palette)
                }
                .padding(24)
            }
        }
        .background(palette.windowBackground)
        .onChange(of: searchQuery) { _, _ in
            currentPage = 1
            pageValidationMessage = nil
        }
        .onChange(of: workspace.documents.count) { _, _ in
            if currentPage > totalPages {
                currentPage = totalPages
            }
        }
    }

    // MARK: - Sections

    private func saveFolderSection(palette: MonochromePalette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Save Document Folder")
                        .font(TesselfoldTypography.headline)
                        .foregroundStyle(palette.primaryText)
                    Text(workspace.activeFolderDisplayPath)
                        .font(TesselfoldTypography.body)
                        .foregroundStyle(palette.secondaryText)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 12)

                TesselfoldButton("Change Save Document Folder", systemImage: "folder") {
                    workspace.changeSaveDocumentFolder()
                }
            }

            HStack(spacing: 12) {
                TesselfoldButton("Import Documents", systemImage: "square.and.arrow.down") {
                    workspace.presentImportDocumentsPanel()
                }

                TesselfoldButton("Refresh Folder", systemImage: "arrow.clockwise") {
                    workspace.refreshDocuments()
                }

                if workspace.activeFolderURL != nil {
                    TesselfoldButton("Show in Finder", systemImage: "finder") {
                        workspace.revealSaveFolderInFinder()
                    }
                }
            }

            // Quick New Markdown Note Creator
            HStack(spacing: 12) {
                TesselfoldTextField("New Markdown note title…", text: $newNoteTitle) {
                    createNoteFromField()
                }
                TesselfoldButton("New Note", systemImage: "doc.badge.plus") {
                    createNoteFromField()
                }
            }

            if let err = workspace.errorMessage {
                Text(err)
                    .font(TesselfoldTypography.bodyBold)
                    .foregroundStyle(palette.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(workspace.statusMessage)
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(palette.border, lineWidth: 1.5)
        )
    }

    private func dropZoneSection(palette: MonochromePalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(isDropTargeted ? "Release to Import into Save Folder" : "Drag & Drop Documents Here to Import")
                .font(TesselfoldTypography.headline)
                .foregroundStyle(palette.primaryText)
            Text("Supports Microsoft Word (.docx), Apple Pages (.pages), exported Google Docs (.docx/.md/.html/.pdf), Markdown (.md), plain text (.txt), RTF, HTML, and PDF. Original files are copied non-destructively.")
                .font(TesselfoldTypography.body)
                .foregroundStyle(palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .overlay(AlternatingDottedBorder(cornerRadius: 12, lineWidth: isDropTargeted ? 3 : 2))
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleFileDrop(providers: providers)
        }
    }

    private func searchSection(palette: MonochromePalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Boolean & Operator Search")
                .font(TesselfoldTypography.headline)
                .foregroundStyle(palette.primaryText)

            HStack(spacing: 12) {
                TesselfoldTextField(
                    "Search with AND, OR, NOT/-, (...), \"exact phrase\", *, ?, NEAR/5, type:docx, tag:topic",
                    text: $searchQuery
                )

                if !searchQuery.isEmpty {
                    TesselfoldButton("Clear") {
                        searchQuery = ""
                    }
                }
            }

            Text("Showing \(filteredResults.count) of \(workspace.documents.count) document(s)")
                .font(TesselfoldTypography.body)
                .foregroundStyle(palette.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(palette.border, lineWidth: 1.5)
        )
    }

    private func documentLibrarySection(palette: MonochromePalette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Documents in Save Folder")
                .font(TesselfoldTypography.headline)
                .foregroundStyle(palette.primaryText)

            if workspace.activeFolderURL == nil {
                Text("No Save Document Folder authorized yet. Click Change Save Document Folder above to choose or create ~/Documents/Tesselfold.")
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(palette.border, lineWidth: 1)
                    )
            } else if pagedResults.isEmpty {
                Text(searchQuery.isEmpty
                     ? "This save folder has no documents yet. Drag files into the drop zone above, click Import Documents, or create a New Note."
                     : "No documents matched your Boolean search query.")
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(palette.border, lineWidth: 1)
                    )
            } else {
                ForEach(pagedResults) { result in
                    documentRow(result: result, palette: palette)
                }
            }

            // Standardized Paginator (Page # Textbox + Go To Button)
            paginatorBar(palette: palette)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(palette.border, lineWidth: 1.5)
        )
    }

    private func documentRow(result: BooleanSearchEngine.SearchResult, palette: MonochromePalette) -> some View {
        let doc = result.document
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(doc.format.badgeLabel)
                    .font(TesselfoldTypography.bodyBold)
                    .foregroundStyle(palette.buttonDefaultForeground)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(palette.buttonDefaultBackground)
                    )

                Text(doc.fileName)
                    .font(TesselfoldTypography.subheadline)
                    .foregroundStyle(palette.primaryText)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 12)

                Text("\(doc.wordCount) words · \(doc.formattedSize)")
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(palette.secondaryText)

                TesselfoldButton("Open", systemImage: "doc.text") {
                    coordinator.openDocument(doc)
                }

                TesselfoldButton("New Window", systemImage: "macwindow.badge.plus") {
                    coordinator.openNewWindowInstance(for: doc)
                }
            }

            Text(result.snippet)
                .font(TesselfoldTypography.body)
                .foregroundStyle(palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            if !doc.tags.isEmpty || !doc.wikiLinks.isEmpty {
                HStack(spacing: 12) {
                    if !doc.tags.isEmpty {
                        Text("Tags: " + doc.tags.map { "#\($0)" }.joined(separator: ", "))
                            .font(TesselfoldTypography.body)
                            .foregroundStyle(palette.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !doc.wikiLinks.isEmpty {
                        Text("Links: \(doc.wikiLinks.count)")
                            .font(TesselfoldTypography.bodyBold)
                            .foregroundStyle(palette.primaryText)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.border, lineWidth: 1)
        )
    }

    private func paginatorBar(palette: MonochromePalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                TesselfoldButton("Previous") {
                    if clampedCurrentPage > 1 {
                        currentPage = clampedCurrentPage - 1
                        pageValidationMessage = nil
                    }
                }
                .disabled(clampedCurrentPage <= 1)

                Text("Page \(clampedCurrentPage) of \(totalPages)")
                    .font(TesselfoldTypography.bodyBold)
                    .foregroundStyle(palette.primaryText)

                TesselfoldButton("Next") {
                    if clampedCurrentPage < totalPages {
                        currentPage = clampedCurrentPage + 1
                        pageValidationMessage = nil
                    }
                }
                .disabled(clampedCurrentPage >= totalPages)

                Spacer(minLength: 12)

                TesselfoldTextField("Page #", text: $pageInputText) {
                    jumpToEnteredPage()
                }
                .frame(width: 110)

                TesselfoldButton("Go To") {
                    jumpToEnteredPage()
                }
            }

            if let msg = pageValidationMessage {
                Text(msg)
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(palette.primaryText)
            }
        }
        .padding(.top, 6)
    }

    // MARK: - Actions

    private func createNoteFromField() {
        workspace.createNewMarkdownNote(named: newNoteTitle)
        newNoteTitle = ""
    }

    private func jumpToEnteredPage() {
        let trimmed = pageInputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let target = Int(trimmed), target >= 1, target <= totalPages else {
            pageValidationMessage = "Enter a valid page number between 1 and \(totalPages)."
            return
        }
        currentPage = target
        pageInputText = ""
        pageValidationMessage = nil
    }

    private func handleFileDrop(providers: [NSItemProvider]) -> Bool {
        guard !providers.isEmpty else { return false }
        let collector = DroppedURLCollector()
        let group = DispatchGroup()

        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                group.enter()
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    defer { group.leave() }
                    var resolvedURL: URL?
                    if let data = item as? Data {
                        resolvedURL = URL(dataRepresentation: data, relativeTo: nil)
                    } else if let url = item as? URL {
                        resolvedURL = url
                    }
                    if let url = resolvedURL {
                        collector.append(url)
                    }
                }
            }
        }

        group.notify(queue: .main) {
            let collected = collector.snapshot()
            Task { @MainActor in
                WorkspaceManager.shared.importDocuments(from: collected)
            }
        }
        return true
    }
}

private final class DroppedURLCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []

    func append(_ url: URL) {
        lock.lock()
        urls.append(url)
        lock.unlock()
    }

    func snapshot() -> [URL] {
        lock.lock()
        defer { lock.unlock() }
        return urls
    }
}
