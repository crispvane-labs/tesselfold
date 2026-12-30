import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
public final class WindowCoordinator: NSObject, NSWindowDelegate {
    public static let shared = WindowCoordinator()

    public private(set) var isSettingsVisible: Bool = false
    public var settingsFocusSection: SettingsSection = .general

    private var mainWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var aboutWindow: NSWindow?
    private var helpWindows: [HelpTopic: NSWindow] = [:]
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

        // First-open Settings window matches exact width & height of main app homepage window.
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

    public func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if let key = windowKeys[ObjectIdentifier(window)] {
            frameStore.saveFrame(for: window, key: key)
        }
        if window === settingsWindow {
            isSettingsVisible = false
        }
    }
}
