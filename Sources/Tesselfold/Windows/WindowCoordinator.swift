import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
public final class WindowCoordinator: NSObject, NSWindowDelegate {
    public static let shared = WindowCoordinator()

    public private(set) var isSettingsVisible: Bool = false
    public var settingsFocusSection: SettingsSection = .general
    public private(set) var openDocumentSessions: [DocumentWindowSession] = []

    private var mainWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var aboutWindow: NSWindow?
    private var globalGraphWindow: NSWindow?
    private var localGraphWindow: NSWindow?
    private var lccGraphWindow: NSWindow?
    private var pinIndexWindow: NSWindow?
    private var helpWindows: [HelpTopic: NSWindow] = [:]
    private var documentWindows: [UUID: NSWindow] = [:]
    private var windowToSessionID: [ObjectIdentifier: UUID] = [:]
    private var windowKeys: [ObjectIdentifier: String] = [:]

    private let frameStore = WindowFrameStore.shared

    private override init() {
        super.init()
    }

    public func showMainWindow() {
        if let existing = mainWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let frame = frameStore.restoredFrame(
            for: "main",
            defaultSize: WindowFrameStore.defaultMainWindowSize
        )
        let window = makeWindow(
            title: "Tesselfold",
            frame: frame,
            minSize: NSSize(width: 720, height: 520),
            persistenceKey: "main",
            rootView: MainWorkspaceView()
        )
        mainWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func toggleSettingsWindow(focusSection: SettingsSection? = nil) {
        if let focusSection {
            settingsFocusSection = focusSection
        }

        if let existing = settingsWindow, existing.isVisible {
            existing.orderOut(nil)
            isSettingsVisible = false
            return
        }

        showSettingsWindow(focusSection: focusSection)
    }

    public func showSettingsWindow(focusSection: SettingsSection? = nil) {
        if let focusSection {
            settingsFocusSection = focusSection
        }

        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            isSettingsVisible = true
            return
        }

        let mainSize = mainWindow?.frame.size ?? WindowFrameStore.defaultMainWindowSize
        let frame = frameStore.restoredFrame(
            for: "settings",
            defaultSize: mainSize,
            fallbackScreen: mainWindow?.screen
        )

        let window = makeWindow(
            title: "Settings — Tesselfold",
            frame: frame,
            minSize: NSSize(width: 680, height: 520),
            persistenceKey: "settings",
            rootView: SettingsView()
        )
        settingsWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        isSettingsVisible = true
    }

    /// Clicking any Help menu item opens ONLY that Help window — never a duplicate main window.
    public func showHelpWindow(topic: HelpTopic) {
        if let existing = helpWindows[topic] {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let key = "help.\(topic.rawValue)"
        let frame = frameStore.restoredFrame(
            for: key,
            defaultSize: WindowFrameStore.defaultHelpWindowSize,
            fallbackScreen: mainWindow?.screen
        )
        let window = makeWindow(
            title: "\(topic.menuTitle) — Tesselfold Help",
            frame: frame,
            minSize: NSSize(width: 600, height: 460),
            persistenceKey: key,
            rootView: HelpWindowView(initialTopic: topic)
        )
        helpWindows[topic] = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func showAboutWindow() {
        if let existing = aboutWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let frame = frameStore.restoredFrame(
            for: "about",
            defaultSize: WindowFrameStore.defaultAboutWindowSize,
            fallbackScreen: mainWindow?.screen
        )
        let window = makeWindow(
            title: "About Tesselfold",
            frame: frame,
            minSize: NSSize(width: 480, height: 360),
            persistenceKey: "about",
            rootView: AboutTesselfoldView()
        )
        aboutWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Feature 4: Global & Local Knowledge Graph Windows

    public func showGlobalGraphWindow() {
        if let existing = globalGraphWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let frame = frameStore.restoredFrame(
            for: "graph.global",
            defaultSize: NSSize(width: 1120, height: 720),
            fallbackScreen: NSApp.keyWindow?.screen ?? mainWindow?.screen
        )
        let window = makeWindow(
            title: "Global Knowledge Graph — Tesselfold",
            frame: frame,
            minSize: NSSize(width: 760, height: 520),
            persistenceKey: "graph.global",
            rootView: GraphCanvasView(initialMode: .global, initialFocusDocumentID: nil)
        )
        globalGraphWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func showLocalGraphWindow(focusDocumentID: String? = nil) {
        let resolvedFocus = focusDocumentID
            ?? activeDocumentSession()?.documentItem.id
            ?? WorkspaceManager.shared.documents.first?.id

        if let existing = localGraphWindow {
            existing.contentViewController = NSHostingController(
                rootView: GraphCanvasView(initialMode: .local, initialFocusDocumentID: resolvedFocus)
            )
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let frame = frameStore.restoredFrame(
            for: "graph.local",
            defaultSize: NSSize(width: 1020, height: 680),
            fallbackScreen: NSApp.keyWindow?.screen ?? mainWindow?.screen
        )
        let window = makeWindow(
            title: "Local Knowledge Graph — Tesselfold",
            frame: frame,
            minSize: NSSize(width: 720, height: 500),
            persistenceKey: "graph.local",
            rootView: GraphCanvasView(initialMode: .local, initialFocusDocumentID: resolvedFocus)
        )
        localGraphWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// M13 fix: Dedicated LCC Graph window separate from Global Graph window.
    public func showLCCGraphWindow(
        mode: GraphViewMode = .intraNoteLCC,
        focusDocumentID: String? = nil,
        selectedDocumentIDs: Set<String> = []
    ) {
        let resolvedFocus = focusDocumentID
            ?? activeDocumentSession()?.documentItem.id
            ?? WorkspaceManager.shared.documents.first?.id

        if let existing = lccGraphWindow {
            existing.title = "\(mode.rawValue) — Tesselfold"
            existing.contentViewController = NSHostingController(
                rootView: GraphCanvasView(
                    initialMode: mode,
                    initialFocusDocumentID: resolvedFocus,
                    initialSelectedDocumentIDs: selectedDocumentIDs
                )
            )
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let frame = frameStore.restoredFrame(
            for: "graph.lcc",
            defaultSize: NSSize(width: 1120, height: 720),
            fallbackScreen: NSApp.keyWindow?.screen ?? mainWindow?.screen
        )
        let window = makeWindow(
            title: "\(mode.rawValue) — Tesselfold",
            frame: frame,
            minSize: NSSize(width: 760, height: 520),
            persistenceKey: "graph.lcc",
            rootView: GraphCanvasView(
                initialMode: mode,
                initialFocusDocumentID: resolvedFocus,
                initialSelectedDocumentIDs: selectedDocumentIDs
            )
        )
        lccGraphWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Feature 8: Separate Pin Index Window [1] & Jump-to-Spot Navigation

    public func showPinIndexWindow() {
        if let existing = pinIndexWindow {
            if existing.isMiniaturized { existing.deminiaturize(nil) }
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let frame = frameStore.restoredFrame(
            for: "pins.index",
            defaultSize: NSSize(width: 980, height: 560),
            fallbackScreen: NSApp.keyWindow?.screen ?? mainWindow?.screen
        )
        let window = makeWindow(
            title: "Pin Index — Tesselfold",
            frame: frame,
            minSize: NSSize(width: 740, height: 400),
            persistenceKey: "pins.index",
            rootView: PinIndexWindowView()
        )
        pinIndexWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Jumps directly to a pin's exact spot in its document, opening the document first if it is closed.
    public func jumpToPin(_ pin: DocumentPin) {
        if let existingSession = openDocumentSessions.first(where: { $0.documentItem.id == pin.documentID }) {
            focusDocumentSession(id: existingSession.id)
            existingSession.pendingJumpRequest = PinJumpRequest(
                pinCode: pin.code,
                fallbackOffset: pin.characterOffset
            )
            return
        }

        // MEDIUM-6 fix: Set pendingJumpRequest immediately without artificial delay; PinTextView consumes it on mount.
        if let doc = WorkspaceManager.shared.documents.first(where: { $0.id == pin.documentID }) {
            openNewWindowInstance(for: doc)
            if let newlyOpened = openDocumentSessions.first(where: { $0.documentItem.id == pin.documentID }) {
                newlyOpened.pendingJumpRequest = PinJumpRequest(
                    pinCode: pin.code,
                    fallbackOffset: pin.characterOffset
                )
            }
        }
    }

    // MARK: - Feature 3: Multi-View Document Windows & Window Management

    public func openDocument(_ item: DocumentItem) {
        if let existing = openDocumentSessions.first(where: { $0.documentItem.id == item.id }) {
            focusDocumentSession(id: existing.id)
            return
        }
        openNewWindowInstance(for: item)
    }

    /// Creates a brand-new independent live window instance of Document A (View 1, View 2, View 3...).
    public func openNewWindowInstance(for item: DocumentItem) {
        guard let fileURL = WorkspaceManager.shared.fileURL(for: item) else { return }
        let buffer = DocumentBufferStore.shared.buffer(for: item, fileURL: fileURL)

        let existingNumbers = Set(
            openDocumentSessions
                .filter { $0.documentItem.id == item.id }
                .map(\.viewNumber)
        )
        var nextViewNumber = 1
        while existingNumbers.contains(nextViewNumber) {
            nextViewNumber += 1
        }

        let session = DocumentWindowSession(
            documentItem: item,
            buffer: buffer,
            viewNumber: nextViewNumber
        )

        let key = "doc.\(item.id).view\(nextViewNumber)"
        var frame = frameStore.restoredFrame(
            for: key,
            defaultSize: NSSize(width: 960, height: 680),
            fallbackScreen: NSApp.keyWindow?.screen ?? mainWindow?.screen
        )

        // Cascade slightly if first-open additional view so it doesn't hide View 1 completely
        if !frameStore.hasSavedFrame(for: key), nextViewNumber > 1 {
            let offset = CGFloat((nextViewNumber - 1) * 32)
            frame.origin.x += offset
            frame.origin.y -= offset
        }

        let window = makeWindow(
            title: session.windowTitle,
            frame: frame,
            minSize: NSSize(width: 560, height: 420),
            persistenceKey: key,
            rootView: DocumentWindowView(session: session)
        )
        openDocumentSessions.append(session)
        documentWindows[session.id] = window
        windowToSessionID[ObjectIdentifier(window)] = session.id

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        MenuBarBuilder.shared.syncMenuStates()
    }

    public func activeDocumentSession() -> DocumentWindowSession? {
        if let keyWin = NSApp.keyWindow,
           let sessionID = windowToSessionID[ObjectIdentifier(keyWin)],
           let session = openDocumentSessions.first(where: { $0.id == sessionID }) {
            return session
        }
        return openDocumentSessions.last
    }

    public func openNewWindowForActiveDocument() {
        if let active = activeDocumentSession() {
            openNewWindowInstance(for: active.documentItem)
        } else if let firstDoc = WorkspaceManager.shared.documents.first {
            openNewWindowInstance(for: firstDoc)
        }
    }

    public func toggleSplitOnActiveDocument() {
        guard let active = activeDocumentSession() else { return }
        active.isSplit.toggle()
        MenuBarBuilder.shared.syncMenuStates()
    }

    public func toggleSplitOrientationOnActiveDocument() {
        guard let active = activeDocumentSession(), active.isSplit else { return }
        active.splitOrientation = (active.splitOrientation == .horizontal) ? .vertical : .horizontal
    }

    /// Tiles all open document windows neatly across the active display (Microsoft Word Arrange All).
    public func arrangeAllDocumentWindows() {
        let windows = openDocumentSessions.compactMap { documentWindows[$0.id] }
        guard !windows.isEmpty else { return }

        let targetScreen = NSApp.keyWindow?.screen ?? mainWindow?.screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let visible = targetScreen?.visibleFrame else { return }

        let count = windows.count
        let columns: Int
        let rows: Int
        if count == 1 {
            columns = 1; rows = 1
        } else if count == 2 {
            columns = 2; rows = 1
        } else if count <= 4 {
            columns = 2; rows = 2
        } else {
            columns = Int(ceil(sqrt(Double(count))))
            rows = Int(ceil(Double(count) / Double(columns)))
        }

        let padding: CGFloat = 8
        let cellWidth = floor((visible.width - padding * CGFloat(columns + 1)) / CGFloat(columns))
        let cellHeight = floor((visible.height - padding * CGFloat(rows + 1)) / CGFloat(rows))

        for (index, window) in windows.enumerated() {
            let col = index % columns
            let row = index / columns
            let x = visible.minX + padding + CGFloat(col) * (cellWidth + padding)
            // macOS screen origin is bottom-left; tile top-down
            let y = visible.maxY - padding - CGFloat(row + 1) * cellHeight - CGFloat(row) * padding
            let tileWidth = max(360, cellWidth)
            let tileHeight = max(280, cellHeight)
            let tileFrame = NSRect(x: x, y: y, width: tileWidth, height: tileHeight)
            window.minSize = NSSize(width: min(window.minSize.width, tileWidth), height: min(window.minSize.height, tileHeight))
            window.setFrame(tileFrame, display: true, animate: true)
            window.orderFront(nil)
            if let key = windowKeys[ObjectIdentifier(window)] {
                frameStore.saveFrame(for: window, key: key)
            }
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    public func focusDocumentSession(id: UUID) {
        guard let window = documentWindows[id] else { return }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        MenuBarBuilder.shared.syncMenuStates()
    }

    public func cycleSwitchDocumentWindow() {
        guard openDocumentSessions.count > 1 else {
            if let only = openDocumentSessions.first { focusDocumentSession(id: only.id) }
            return
        }
        if let active = activeDocumentSession(),
           let idx = openDocumentSessions.firstIndex(where: { $0.id == active.id }) {
            let nextIdx = (idx + 1) % openDocumentSessions.count
            focusDocumentSession(id: openDocumentSessions[nextIdx].id)
        } else if let first = openDocumentSessions.first {
            focusDocumentSession(id: first.id)
        }
    }

    public func saveAllWindowFrames() {
        for window in NSApp.windows {
            if let key = windowKeys[ObjectIdentifier(window)] {
                frameStore.saveFrame(for: window, key: key)
            }
        }
    }

    private func makeWindow<Content: View>(
        title: String,
        frame: NSRect,
        minSize: NSSize,
        persistenceKey: String,
        rootView: Content
    ) -> NSWindow {
        let hostingController = NSHostingController(rootView: rootView)
        let window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.minSize = minSize
        window.contentViewController = hostingController
        window.setFrame(frame, display: true)
        window.isReleasedWhenClosed = false
        window.delegate = self
        windowKeys[ObjectIdentifier(window)] = persistenceKey
        return window
    }

    // MARK: - NSWindowDelegate

    public func windowDidBecomeKey(_ notification: Notification) {
        MenuBarBuilder.shared.syncMenuStates()
    }

    public func windowDidMove(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              let key = windowKeys[ObjectIdentifier(window)] else { return }
        frameStore.saveFrame(for: window, key: key)
    }

    public func windowDidResize(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              let key = windowKeys[ObjectIdentifier(window)] else { return }
        frameStore.saveFrame(for: window, key: key)
    }

    /// H4 fix: Prompts Save / Don't Save / Cancel before closing the last window of an unsaved document.
    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        let objID = ObjectIdentifier(sender)
        guard let sessionID = windowToSessionID[objID],
              let session = openDocumentSessions.first(where: { $0.id == sessionID }) else {
            return true
        }

        let remainingViewsForSameDoc = openDocumentSessions.filter {
            $0.documentItem.id == session.documentItem.id && $0.id != session.id
        }
        if remainingViewsForSameDoc.isEmpty && session.buffer.isDirty {
            let alert = NSAlert()
            alert.messageText = "Save changes to \(session.documentItem.fileName)?"
            alert.informativeText = "Your unsaved edits will be lost if you close without saving."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Don't Save")
            alert.addButton(withTitle: "Cancel")
            let response = alert.runModal()
            if response == .alertFirstButtonReturn {
                return session.buffer.save()
            } else if response == .alertThirdButtonReturn {
                return false
            }
        }
        return true
    }

    public func confirmQuitWithUnsavedChanges() -> Bool {
        let dirtyBuffers = openDocumentSessions
            .map(\.buffer)
            .filter(\.isDirty)
        guard !dirtyBuffers.isEmpty else { return true }

        let alert = NSAlert()
        alert.messageText = "You have unsaved document changes."
        alert.informativeText = "Save all modified documents before quitting Tesselfold?"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Save All & Quit")
        alert.addButton(withTitle: "Quit Without Saving")
        alert.addButton(withTitle: "Cancel")
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            var seen = Set<ObjectIdentifier>()
            for buffer in dirtyBuffers where seen.insert(ObjectIdentifier(buffer)).inserted {
                if !buffer.save() { return false }
            }
            return true
        } else if response == .alertThirdButtonReturn {
            return false
        }
        return true
    }

    public func saveActiveDocument() {
        activeDocumentSession()?.buffer.save()
    }

    public func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        let objID = ObjectIdentifier(window)
        if let key = windowKeys[objID] {
            frameStore.saveFrame(for: window, key: key)
        }
        if window === settingsWindow {
            isSettingsVisible = false
        }
        if let sessionID = windowToSessionID.removeValue(forKey: objID) {
            documentWindows.removeValue(forKey: sessionID)
            openDocumentSessions.removeAll { $0.id == sessionID }
            windowKeys.removeValue(forKey: objID)
            MenuBarBuilder.shared.syncMenuStates()
        }
    }
}
