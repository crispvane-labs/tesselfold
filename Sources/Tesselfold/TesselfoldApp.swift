import AppKit
import Foundation

@main
@MainActor
final class TesselfoldAppDelegate: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = TesselfoldAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let settings = AppSettings.shared
        settings.onSettingsChanged = {
            MenuBarBuilder.shared.syncMenuStates()
        }
        settings.applyAppearance()
        MenuBarBuilder.shared.installMenuBar()
        WindowCoordinator.shared.showMainWindow()
    }

    /// Ensures the macOS "Invisible Window" Dock reopen test passes cleanly after closing the main window via red X.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            WindowCoordinator.shared.showMainWindow()
        }
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        WorkspaceManager.shared.refreshDocuments()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        WindowCoordinator.shared.confirmQuitWithUnsavedChanges() ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        WindowCoordinator.shared.saveAllWindowFrames()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
