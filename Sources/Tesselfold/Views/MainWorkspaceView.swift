import AppKit
import SwiftUI

public struct MainWorkspaceView: View {
    @Environment(\.colorScheme) private var colorScheme

    private let coordinator = WindowCoordinator.shared
    private let workspace = WorkspaceManager.shared

    @State private var isSidebarVisible: Bool = true
    @State private var sidebarFilterQuery: String = ""
    @State private var checkedDocumentIDs: Set<String> = []
    @State private var lastAnchorDocumentID: String?

    @State private var mainSearchQuery: String = ""
    @State private var currentPage: Int = 1
    @State private var pageInputText: String = ""
    @State private var pageValidationMessage: String?

    private let pageSize = 8

    public init() {}

    /// Filtered list of all file types displayed in the left sidebar.
    private var sidebarDocuments: [DocumentItem] {
        let trimmed = sidebarFilterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return workspace.documents }
        return BooleanSearchEngine.filter(workspace.documents, query: trimmed).map(\.document)
    }

    private var allVisibleSidebarChecked: Bool {
        !sidebarDocuments.isEmpty && sidebarDocuments.allSatisfy { checkedDocumentIDs.contains($0.id) }
    }

    /// Main right-pane list: shows checked files (if any are checked) or all files, filtered by main Boolean search.
    private var activeDocumentsForMainPane: [DocumentItem] {
        if checkedDocumentIDs.isEmpty {
            return workspace.documents
        }
        return workspace.documents.filter { checkedDocumentIDs.contains($0.id) }
    }

    private var filteredMainResults: [BooleanSearchEngine.SearchResult] {
        BooleanSearchEngine.filter(activeDocumentsForMainPane, query: mainSearchQuery)
    }

    private var totalPages: Int {
        max(1, Int(ceil(Double(filteredMainResults.count) / Double(pageSize))))
    }

    private var clampedCurrentPage: Int {
        min(max(1, currentPage), totalPages)
    }

    private var pagedResults: [BooleanSearchEngine.SearchResult] {
        let page = clampedCurrentPage
        let start = (page - 1) * pageSize
        guard start < filteredMainResults.count else { return [] }
        let end = min(start + pageSize, filteredMainResults.count)
        return Array(filteredMainResults[start..<end])
    }

    public var body: some View {
        let palette = MonochromePalette(colorScheme: colorScheme)

        VStack(spacing: 0) {
            // Top Header Bar: Top-Left Sidebar Toggle (Screenshot 2) + Title + Top-Right Gear Settings Button
            topHeaderBar(palette: palette)

            Rectangle()
                .fill(palette.border)
                .frame(height: 1)

            // Main Split: Collapsible Left Sidebar + Right Document Workspace
            HSplitView {
                if isSidebarVisible {
                    leftSidebar(palette: palette)
                        .frame(minWidth: 280, idealWidth: 340, maxWidth: 460)
                }

                rightMainPane(palette: palette)
                    .frame(minWidth: 440, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(palette.windowBackground)
        .onChange(of: mainSearchQuery) { _, _ in
            currentPage = 1
            pageValidationMessage = nil
        }
        .onChange(of: checkedDocumentIDs) { _, _ in
            currentPage = 1
            pageValidationMessage = nil
        }
        .onChange(of: workspace.documents.count) { _, _ in
            let validIDs = Set(workspace.documents.map(\.id))
            checkedDocumentIDs = checkedDocumentIDs.intersection(validIDs)
            if currentPage > totalPages { currentPage = totalPages }
        }
    }

    // MARK: - Top Header Bar

    private func topHeaderBar(palette: MonochromePalette) -> some View {
        HStack(alignment: .center, spacing: 14) {
            // Top-left corner toggle to hide/show left sidebar (matching Screenshot 2)
            Button {
                isSidebarVisible.toggle()
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(isSidebarVisible ? palette.buttonSelectedForeground : palette.buttonDefaultForeground)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(isSidebarVisible ? palette.buttonSelectedBackground : palette.buttonDefaultBackground)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(palette.border, lineWidth: isSidebarVisible ? 2 : 1)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isSidebarVisible ? "Hide Sidebar" : "Show Sidebar")

            VStack(alignment: .leading, spacing: 2) {
                Text("Tesselfold")
                    .font(TesselfoldTypography.title)
                    .foregroundStyle(palette.primaryText)
                Text(workspace.activeFolderDisplayPath)
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 12)

            TesselfoldButton("Change Folder", systemImage: "folder") {
                workspace.changeFolder()
            }

            TesselfoldButton("Pin Index", systemImage: "list.bullet.rectangle") {
                coordinator.showPinIndexWindow()
            }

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
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(palette.windowBackground)
    }

    // MARK: - Collapsible Left Sidebar (Select-All Checkbox, Filter Textbox, SHIFT/CMD Multi-Select Rows)

    private func leftSidebar(palette: MonochromePalette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // Top-left Select All / Deselect All checkbox + file count
            HStack(alignment: .center, spacing: 10) {
                monochromeCheckbox(
                    isChecked: allVisibleSidebarChecked,
                    accessibilityLabel: allVisibleSidebarChecked ? "Deselect all files" : "Select all files",
                    palette: palette
                ) {
                    toggleSelectAllVisible()
                }

                Text(allVisibleSidebarChecked ? "Deselect All" : "Select All")
                    .font(TesselfoldTypography.bodyBold)
                    .foregroundStyle(palette.primaryText)

                Spacer()

                Text("\(checkedDocumentIDs.count)/\(workspace.documents.count)")
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(palette.secondaryText)
            }

            // Top sidebar textbox to search and filter files
            TesselfoldTextField("Search & filter files…", text: $sidebarFilterQuery)

            Text("Shift-click for range · ⌘-click for non-adjacent · Double-click to open")
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            Rectangle()
                .fill(palette.border)
                .frame(height: 1)

            // File list (all file types)
            if workspace.activeFolderURL == nil {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Default folder: Documents/\(WorkspaceManager.defaultFolderName)")
                        .font(TesselfoldTypography.bodyBold)
                        .foregroundStyle(palette.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Click Change Folder to authorize reading from Documents/\(WorkspaceManager.defaultFolderName) (auto-created if missing).")
                        .font(TesselfoldTypography.body)
                        .foregroundStyle(palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    TesselfoldButton("Change Folder", systemImage: "folder", fullWidth: true) {
                        workspace.changeFolder()
                    }
                }
                .padding(.top, 8)
                Spacer(minLength: 0)
            } else if sidebarDocuments.isEmpty {
                Text(sidebarFilterQuery.isEmpty
                     ? "No files found in \(workspace.activeFolderURL?.lastPathComponent ?? WorkspaceManager.defaultFolderName)."
                     : "No files match your sidebar filter.")
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                Spacer(minLength: 0)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(sidebarDocuments.enumerated()), id: \.element.id) { index, doc in
                            sidebarFileRow(doc: doc, index: index, palette: palette)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(16)
        .background(palette.windowBackground)
    }

    private func sidebarFileRow(doc: DocumentItem, index: Int, palette: MonochromePalette) -> some View {
        let isChecked = checkedDocumentIDs.contains(doc.id)

        return HStack(alignment: .center, spacing: 10) {
            monochromeCheckbox(
                isChecked: isChecked,
                accessibilityLabel: "Select \(doc.fileName)",
                palette: palette
            ) {
                toggleSingleCheckbox(docID: doc.id, index: index)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(doc.fileName)
                    .font(TesselfoldTypography.bodyBold)
                    .foregroundStyle(isChecked ? palette.buttonDefaultForeground : palette.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(doc.format.badgeLabel) · \(doc.formattedSize)")
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(isChecked ? palette.buttonDefaultForeground : palette.secondaryText)
            }

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isChecked ? palette.buttonDefaultBackground : palette.windowBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(palette.border, lineWidth: isChecked ? 2 : 1)
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            coordinator.openDocument(doc)
        }
        .onTapGesture(count: 1) {
            handleSidebarRowClick(docID: doc.id, index: index)
        }
    }

    private func monochromeCheckbox(
        isChecked: Bool,
        accessibilityLabel: String,
        palette: MonochromePalette,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isChecked ? palette.buttonSelectedBackground : palette.windowBackground)
                    .frame(width: 24, height: 24)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(palette.border, lineWidth: 2)
                    )
                if isChecked {
                    Text("✓")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(palette.buttonSelectedForeground)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    // MARK: - Right Main Pane

    private func rightMainPane(palette: MonochromePalette) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 18) {
                // Active Folder & Selection Actions Bar
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 12) {
                        Text(checkedDocumentIDs.isEmpty
                             ? "All Documents (\(workspace.documents.count))"
                             : "Selected Documents (\(checkedDocumentIDs.count) of \(workspace.documents.count))")
                            .font(TesselfoldTypography.headline)
                            .foregroundStyle(palette.primaryText)

                        Spacer()

                        if !checkedDocumentIDs.isEmpty {
                            TesselfoldButton("Open Selected", systemImage: "doc.text") {
                                for doc in activeDocumentsForMainPane {
                                    coordinator.openDocument(doc)
                                }
                            }
                        }

                        TesselfoldButton("LCC (A–Z) Graph", systemImage: "sparkles") {
                            let mode: GraphViewMode = (checkedDocumentIDs.count >= 2) ? .interNotesLCC : .intraNoteLCC
                            coordinator.showLCCGraphWindow(
                                mode: mode,
                                focusDocumentID: activeDocumentsForMainPane.first?.id,
                                selectedDocumentIDs: checkedDocumentIDs
                            )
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
                .padding(16)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.border, lineWidth: 1.5))

                // Boolean & Operator Search Bar
                VStack(alignment: .leading, spacing: 10) {
                    Text("Boolean & Operator Search")
                        .font(TesselfoldTypography.headline)
                        .foregroundStyle(palette.primaryText)

                    HStack(spacing: 12) {
                        TesselfoldTextField(
                            "Search with AND, OR, NOT/-, (...), \"exact phrase\", *, ?, NEAR/5, type:docx, tag:topic",
                            text: $mainSearchQuery
                        )

                        if !mainSearchQuery.isEmpty {
                            TesselfoldButton("Clear") {
                                mainSearchQuery = ""
                            }
                        }
                    }

                    Text("Showing \(filteredMainResults.count) of \(activeDocumentsForMainPane.count) document(s)")
                        .font(TesselfoldTypography.body)
                        .foregroundStyle(palette.secondaryText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.border, lineWidth: 1.5))

                // Document Rows + Standardized Paginator
                VStack(alignment: .leading, spacing: 14) {
                    if pagedResults.isEmpty {
                        Text(workspace.activeFolderURL == nil
                             ? "Click Change Folder to authorize reading from ~/Documents/\(WorkspaceManager.defaultFolderName)."
                             : "No documents match the current selection or search filter.")
                            .font(TesselfoldTypography.body)
                            .foregroundStyle(palette.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.border, lineWidth: 1))
                    } else {
                        ForEach(pagedResults) { result in
                            documentRow(result: result, palette: palette)
                        }
                    }

                    paginatorBar(palette: palette)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.border, lineWidth: 1.5))
            }
            .padding(20)
        }
        .background(palette.windowBackground)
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
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.border, lineWidth: 1))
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

    // MARK: - Selection & Paginator Logic

    private func toggleSelectAllVisible() {
        let visibleIDs = Set(sidebarDocuments.map(\.id))
        if allVisibleSidebarChecked {
            checkedDocumentIDs.subtract(visibleIDs)
        } else {
            checkedDocumentIDs.formUnion(visibleIDs)
        }
    }

    private func toggleSingleCheckbox(docID: String, index: Int) {
        if checkedDocumentIDs.contains(docID) {
            checkedDocumentIDs.remove(docID)
        } else {
            checkedDocumentIDs.insert(docID)
        }
        lastAnchorDocumentID = docID
    }

    /// Supports macOS standard SHIFT-click (adjacent range selection anchored by stable docID) and CMD-click (non-adjacent toggle).
    private func handleSidebarRowClick(docID: String, index: Int) {
        let modifiers = NSEvent.modifierFlags.intersection([.shift, .command])

        if modifiers.contains(.shift),
           let anchorID = lastAnchorDocumentID,
           let anchorIdx = sidebarDocuments.firstIndex(where: { $0.id == anchorID }) {
            let low = max(0, min(anchorIdx, index))
            let high = min(sidebarDocuments.count - 1, max(anchorIdx, index))
            for i in low...high {
                checkedDocumentIDs.insert(sidebarDocuments[i].id)
            }
        } else if modifiers.contains(.command) {
            toggleSingleCheckbox(docID: docID, index: index)
        } else {
            checkedDocumentIDs = [docID]
            lastAnchorDocumentID = docID
        }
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
}
