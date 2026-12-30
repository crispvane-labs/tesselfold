import AppKit
import Observation
import SwiftUI

public enum SplitOrientation: String, CaseIterable, Sendable {
    case horizontal = "Top / Bottom"
    case vertical = "Left / Right"
}

@MainActor
@Observable
public final class DocumentWindowSession: Identifiable {
    public let id: UUID
    public let documentItem: DocumentItem
    public let buffer: DocumentBuffer
    public let viewNumber: Int
    public var isSplit: Bool = false
    public var splitOrientation: SplitOrientation = .horizontal
    public var activePaneIndex: Int = 0
    public var insertPinTriggerID: UUID?
    public var pendingJumpRequest: PinJumpRequest?

    public var windowTitle: String {
        viewNumber == 1 ? documentItem.fileName : "\(documentItem.fileName) — View \(viewNumber)"
    }

    public init(documentItem: DocumentItem, buffer: DocumentBuffer, viewNumber: Int) {
        self.id = UUID()
        self.documentItem = documentItem
        self.buffer = buffer
        self.viewNumber = viewNumber
    }
}

public struct DocumentWindowView: View {
    @Environment(\.colorScheme) private var colorScheme

    public let session: DocumentWindowSession
    private let coordinator = WindowCoordinator.shared

    @State private var showSwitchWindowsPopover = false

    public init(session: DocumentWindowSession) {
        self.session = session
    }

    public var body: some View {
        let palette = MonochromePalette(colorScheme: colorScheme)

        VStack(spacing: 0) {
            // Microsoft Word-Style Window Management Toolbar
            toolbarSection(palette: palette)

            Rectangle()
                .fill(palette.border)
                .frame(height: 1)

            // Main Single or Split-Pane Editor Body
            if session.isSplit {
                if session.splitOrientation == .horizontal {
                    VSplitView {
                        editorPane(paneTitle: "Pane 1 (Top)", paneIndex: 0, palette: palette)
                        editorPane(paneTitle: "Pane 2 (Bottom)", paneIndex: 1, palette: palette)
                    }
                } else {
                    HSplitView {
                        editorPane(paneTitle: "Pane 1 (Left)", paneIndex: 0, palette: palette)
                        editorPane(paneTitle: "Pane 2 (Right)", paneIndex: 1, palette: palette)
                    }
                }
            } else {
                editorPane(paneTitle: nil, paneIndex: 0, palette: palette)
            }

            Rectangle()
                .fill(palette.border)
                .frame(height: 1)

            // Status Footer
            HStack(spacing: 12) {
                Text("\(session.documentItem.format.badgeLabel) · \(session.windowTitle)")
                    .font(TesselfoldTypography.bodyBold)
                    .foregroundStyle(palette.primaryText)

                Spacer()

                Text(session.buffer.isDirty ? "Unsaved changes" : session.buffer.statusMessage)
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(palette.windowBackground)
        }
        .background(palette.windowBackground)
    }

    private func toolbarSection(palette: MonochromePalette) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                TesselfoldButton(
                    session.buffer.isDirty ? "Save *" : "Save",
                    systemImage: "square.and.arrow.down",
                    isSelected: session.buffer.isDirty
                ) {
                    session.buffer.save()
                }

                TesselfoldButton("Pin", systemImage: "pin.fill") {
                    session.insertPinTriggerID = UUID()
                }

                TesselfoldButton("Pin Index", systemImage: "list.bullet.rectangle") {
                    coordinator.showPinIndexWindow()
                }

                TesselfoldButton("New Window", systemImage: "macwindow.badge.plus") {
                    coordinator.openNewWindowInstance(for: session.documentItem)
                }

                TesselfoldButton(
                    session.isSplit ? "Remove Split" : "Split",
                    systemImage: "rectangle.split.1x2",
                    isSelected: session.isSplit
                ) {
                    session.isSplit.toggle()
                    MenuBarBuilder.shared.syncMenuStates()
                }

                if session.isSplit {
                    TesselfoldButton(
                        session.splitOrientation == .horizontal ? "Split: Top/Bottom" : "Split: Left/Right",
                        systemImage: session.splitOrientation == .horizontal ? "rectangle.split.1x2" : "rectangle.split.2x1"
                    ) {
                        session.splitOrientation = (session.splitOrientation == .horizontal) ? .vertical : .horizontal
                    }
                }

                TesselfoldButton("Local Graph", systemImage: "point.3.connected.trianglepath.dotted") {
                    coordinator.showLocalGraphWindow(focusDocumentID: session.documentItem.id)
                }

                TesselfoldButton("LCC (A–Z) Graph", systemImage: "sparkles") {
                    coordinator.showLCCGraphWindow(mode: .intraNoteLCC, focusDocumentID: session.documentItem.id)
                }

                TesselfoldButton("Arrange All", systemImage: "square.grid.2x2") {
                    coordinator.arrangeAllDocumentWindows()
                }

                TesselfoldButton(
                    "Switch Windows (\(coordinator.openDocumentSessions.count))",
                    systemImage: "rectangle.stack",
                    isSelected: showSwitchWindowsPopover
                ) {
                    showSwitchWindowsPopover.toggle()
                }
                .popover(isPresented: $showSwitchWindowsPopover) {
                    switchWindowsPopoverContent(palette: palette)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .background(palette.windowBackground)
    }

    private func editorPane(paneTitle: String?, paneIndex: Int, palette: MonochromePalette) -> some View {
        let isTargetPane = (!session.isSplit && paneIndex == 0) || (session.isSplit && session.activePaneIndex == paneIndex)
        return VStack(alignment: .leading, spacing: 0) {
            if let paneTitle {
                HStack {
                    Text(paneTitle)
                        .font(TesselfoldTypography.bodyBold)
                        .foregroundStyle(palette.primaryText)
                    Spacer()
                    Text("Live synced view")
                        .font(TesselfoldTypography.body)
                        .foregroundStyle(palette.secondaryText)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(palette.windowBackground)

                Rectangle()
                    .fill(palette.border)
                    .frame(height: 1)
            }

            if session.buffer.isReadOnlyOriginalWithSidecar {
                VSplitView {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Extracted Document Content (Original \(session.documentItem.format.badgeLabel) Preserved Read-Only)")
                            .font(TesselfoldTypography.bodyBold)
                            .foregroundStyle(palette.primaryText)
                            .padding(.horizontal, 16)
                            .padding(.top, 10)

                        ScrollView(.vertical) {
                            Text(session.buffer.text)
                                .font(TesselfoldTypography.body)
                                .foregroundStyle(palette.primaryText)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                        }
                    }
                    .frame(minHeight: 160)
                    .background(palette.windowBackground)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Live Companion Notes & [[Links]] (Saved to \(session.buffer.sidecarNotesURL?.lastPathComponent ?? "notes.md"))")
                            .font(TesselfoldTypography.bodyBold)
                            .foregroundStyle(palette.primaryText)
                            .padding(.horizontal, 16)
                            .padding(.top, 10)

                        PinTextView(
                            serializedText: Binding(
                                get: { session.buffer.companionNotesText },
                                set: { newVal in
                                    session.buffer.companionNotesText = newVal
                                    PinStore.shared.refreshContext(for: session.documentItem.id, rawText: newVal)
                                }
                            ),
                            isEditable: true,
                            isDarkMode: colorScheme == .dark,
                            paneIndex: paneIndex,
                            isTargetPaneForPin: isTargetPane,
                            insertPinTriggerID: session.insertPinTriggerID,
                            pendingJumpRequest: paneIndex == 0 ? session.pendingJumpRequest : nil,
                            onFocusPane: { idx in
                                session.activePaneIndex = idx
                            },
                            onPinInserted: { code, rawText, offset in
                                session.insertPinTriggerID = nil
                                _ = PinStore.shared.addPin(
                                    code: code,
                                    documentID: session.documentItem.id,
                                    documentFileName: session.documentItem.fileName,
                                    rawText: rawText,
                                    tokenUTF16Offset: offset
                                )
                                coordinator.showPinIndexWindow()
                            },
                            onJumpHandled: {
                                session.pendingJumpRequest = nil
                            }
                        )
                        .background(palette.windowBackground)
                    }
                    .frame(minHeight: 140)
                    .background(palette.windowBackground)
                }
            } else {
                PinTextView(
                    serializedText: Binding(
                        get: { session.buffer.text },
                        set: { newVal in
                            session.buffer.text = newVal
                            PinStore.shared.refreshContext(for: session.documentItem.id, rawText: newVal)
                        }
                    ),
                    isEditable: true,
                    isDarkMode: colorScheme == .dark,
                    paneIndex: paneIndex,
                    isTargetPaneForPin: isTargetPane,
                    insertPinTriggerID: session.insertPinTriggerID,
                    pendingJumpRequest: paneIndex == 0 ? session.pendingJumpRequest : nil,
                    onFocusPane: { idx in
                        session.activePaneIndex = idx
                    },
                    onPinInserted: { code, rawText, offset in
                        session.insertPinTriggerID = nil
                        _ = PinStore.shared.addPin(
                            code: code,
                            documentID: session.documentItem.id,
                            documentFileName: session.documentItem.fileName,
                            rawText: rawText,
                            tokenUTF16Offset: offset
                        )
                        coordinator.showPinIndexWindow()
                    },
                    onJumpHandled: {
                        session.pendingJumpRequest = nil
                    }
                )
                .background(palette.windowBackground)
            }
        }
        .frame(minWidth: 260, minHeight: 180)
        .background(palette.windowBackground)
    }

    private func switchWindowsPopoverContent(palette: MonochromePalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Switch Windows")
                .font(TesselfoldTypography.headline)
                .foregroundStyle(palette.primaryText)

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(coordinator.openDocumentSessions) { openSession in
                        TesselfoldButton(
                            openSession.windowTitle,
                            isSelected: openSession.id == session.id,
                            fullWidth: true
                        ) {
                            showSwitchWindowsPopover = false
                            coordinator.focusDocumentSession(id: openSession.id)
                        }
                    }
                }
            }
            .frame(maxHeight: 280)
        }
        .padding(16)
        .frame(width: 340)
        .background(palette.windowBackground)
    }
}
