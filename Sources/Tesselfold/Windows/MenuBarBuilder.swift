import AppKit
import Foundation

@MainActor
public final class MenuBarBuilder: NSObject {
    public static let shared = MenuBarBuilder()

    private var lightModeItem: NSMenuItem?
    private var darkModeItem: NSMenuItem?
    private var autoModeItem: NSMenuItem?
    private var launchAtLoginItem: NSMenuItem?
    private var openSettingsItem: NSMenuItem?
    private var changeFolderItem: NSMenuItem?
    private var refreshFolderItem: NSMenuItem?
    private var newDocumentWindowViewItem: NSMenuItem?
    private var newDocumentWindowWinItem: NSMenuItem?
    private var toggleSplitItem: NSMenuItem?
    private var arrangeAllItem: NSMenuItem?
    private var switchWindowsSubmenu: NSMenu?
    private var cycleSwitchItem: NSMenuItem?
    private var openGlobalGraphItem: NSMenuItem?
    private var openLocalGraphItem: NSMenuItem?
    private var analyzeLCCGraphItem: NSMenuItem?

    private override init() {
        super.init()
    }

    /// Builds the standardized macOS menu bar:
    /// - OS-mandatory `<App Name>` menu (`Tesselfold`) containing `About Tesselfold`
    /// - Remaining top-level menus sorted strictly alphabetically: `Edit`, `File`, `Help`, `Settings`, `View`, `Window`
    public func installMenuBar() {
        let mainMenu = NSMenu()

        mainMenu.addItem(makeAppMenuItem())
        mainMenu.addItem(makeEditMenuItem())
        mainMenu.addItem(makeFileMenuItem())
        mainMenu.addItem(makeHelpMenuItem())
        mainMenu.addItem(makeSettingsMenuItem())
        mainMenu.addItem(makeViewMenuItem())
        mainMenu.addItem(makeWindowMenuItem())

        NSApp.mainMenu = mainMenu
        syncMenuStates()
    }

    public func syncMenuStates() {
        let settings = AppSettings.shared

        lightModeItem?.state = (settings.appearanceMode == .light) ? .on : .off
        darkModeItem?.state = (settings.appearanceMode == .dark) ? .on : .off
        autoModeItem?.state = (settings.appearanceMode == .auto) ? .on : .off

        launchAtLoginItem?.state = settings.launchAtLogin ? .on : .off
        launchAtLoginItem?.title = settings.launchAtLogin ? "✓ Launch App at Login" : "Launch App at Login"

        // Apply user-assigned shortcuts (all unassigned by default)
        applyShortcut(settings.binding(for: .openSettings), to: openSettingsItem)
        applyShortcut(settings.binding(for: .changeSaveFolder), to: changeFolderItem)
        applyShortcut(settings.binding(for: .importDocuments), to: refreshFolderItem)
        applyShortcut(settings.binding(for: .newDocumentWindow), to: newDocumentWindowViewItem)
        applyShortcut(settings.binding(for: .toggleSplitView), to: toggleSplitItem)
        applyShortcut(settings.binding(for: .arrangeAllWindows), to: arrangeAllItem)
        applyShortcut(settings.binding(for: .switchWindows), to: cycleSwitchItem)
        applyShortcut(settings.binding(for: .openGlobalGraph), to: openGlobalGraphItem)
        applyShortcut(settings.binding(for: .openLocalGraph), to: openLocalGraphItem)
        applyShortcut(settings.binding(for: .analyzeLCCGraph), to: analyzeLCCGraphItem)

        // Sync Split / Remove Split label & Switch Windows dynamic list
        let coordinator = WindowCoordinator.shared
        let activeDoc = coordinator.activeDocumentSession()
        toggleSplitItem?.title = (activeDoc?.isSplit == true) ? "Remove Split" : "Split"
        toggleSplitItem?.isEnabled = (activeDoc != nil)

        rebuildSwitchWindowsSubmenu(coordinator: coordinator, activeID: activeDoc?.id)
    }

    private func rebuildSwitchWindowsSubmenu(coordinator: WindowCoordinator, activeID: UUID?) {
        guard let submenu = switchWindowsSubmenu else { return }
        submenu.removeAllItems()
        if coordinator.openDocumentSessions.isEmpty {
            let emptyItem = NSMenuItem(title: "No Open Document Windows", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            submenu.addItem(emptyItem)
            return
        }
        for session in coordinator.openDocumentSessions {
            let item = NSMenuItem(
                title: session.windowTitle,
                action: #selector(focusListedDocumentWindow(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = session.id.uuidString
            item.state = (session.id == activeID) ? .on : .off
            submenu.addItem(item)
        }
    }

    private func applyShortcut(_ binding: KeyBinding?, to item: NSMenuItem?) {
        guard let item else { return }
        if let binding {
            item.keyEquivalent = binding.key.lowercased()
            item.keyEquivalentModifierMask = binding.modifierFlags
        } else {
            item.keyEquivalent = ""
            item.keyEquivalentModifierMask = []
        }
    }

    // MARK: - Menus

    private func makeAppMenuItem() -> NSMenuItem {
        let item = NSMenuItem()
        let menu = NSMenu(title: "Tesselfold")

        let aboutItem = NSMenuItem(
            title: "About Tesselfold",
            action: #selector(openAbout),
            keyEquivalent: ""
        )
        aboutItem.target = self
        menu.addItem(aboutItem)

        menu.addItem(.separator())

        let hideItem = NSMenuItem(
            title: "Hide Tesselfold",
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        menu.addItem(hideItem)

        let hideOthersItem = NSMenuItem(
            title: "Hide Others",
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        )
        hideOthersItem.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(hideOthersItem)

        menu.addItem(NSMenuItem(
            title: "Show All",
            action: #selector(NSApplication.unhideAllApplications(_:)),
            keyEquivalent: ""
        ))

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit Tesselfold",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        menu.addItem(quitItem)

        item.submenu = menu
        return item
    }

    private func makeEditMenuItem() -> NSMenuItem {
        let item = NSMenuItem()
        let menu = NSMenu(title: "Edit")

        menu.addItem(NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"))
        let redo = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(redo)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        menu.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        menu.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        menu.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))

        item.submenu = menu
        return item
    }

    private func makeFileMenuItem() -> NSMenuItem {
        let item = NSMenuItem()
        let menu = NSMenu(title: "File")

        let folderItem = NSMenuItem(
            title: "Change Folder…",
            action: #selector(changeFolder),
            keyEquivalent: ""
        )
        folderItem.target = self
        changeFolderItem = folderItem
        menu.addItem(folderItem)

        let refreshItem = NSMenuItem(
            title: "Refresh Folder",
            action: #selector(refreshWorkspace),
            keyEquivalent: ""
        )
        refreshItem.target = self
        refreshFolderItem = refreshItem
        menu.addItem(refreshItem)

        let saveItem = NSMenuItem(
            title: "Save",
            action: #selector(saveActiveDocument),
            keyEquivalent: "s"
        )
        saveItem.target = self
        menu.addItem(saveItem)

        menu.addItem(.separator())

        let showMain = NSMenuItem(
            title: "Show Main Window",
            action: #selector(openMainWindow),
            keyEquivalent: ""
        )
        showMain.target = self
        menu.addItem(showMain)

        menu.addItem(.separator())

        let closeItem = NSMenuItem(
            title: "Close Window",
            action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w"
        )
        menu.addItem(closeItem)

        item.submenu = menu
        return item
    }

    /// Standardized Help menu:
    /// - "Search Help" fixed as top item
    /// - Alphabetically sorted below: Features and Usage guide, Legal & Licenses, Privacy & Security, Report a Concern, Third Party Notices & Consent
    /// - No "About" (placed under Tesselfold menu), no "Insert Search Operator", no "Search Operator & Command Reference"
    private func makeHelpMenuItem() -> NSMenuItem {
        let item = NSMenuItem()
        let menu = NSMenu(title: "Help")

        let searchItem = NSMenuItem(
            title: HelpTopic.searchHelp.menuTitle,
            action: #selector(openHelpTopic(_:)),
            keyEquivalent: ""
        )
        searchItem.target = self
        searchItem.representedObject = HelpTopic.searchHelp.rawValue
        menu.addItem(searchItem)

        menu.addItem(.separator())

        for topic in HelpTopic.alphabeticalTopics {
            let topicItem = NSMenuItem(
                title: topic.menuTitle,
                action: #selector(openHelpTopic(_:)),
                keyEquivalent: ""
            )
            topicItem.target = self
            topicItem.representedObject = topic.rawValue
            menu.addItem(topicItem)
        }

        NSApp.helpMenu = menu
        item.submenu = menu
        return item
    }

    /// Single-instance Settings menu on the same menu bar row as Help.
    private func makeSettingsMenuItem() -> NSMenuItem {
        let item = NSMenuItem()
        let menu = NSMenu(title: "Settings")

        let openItem = NSMenuItem(
            title: "Open Settings",
            action: #selector(openSettings),
            keyEquivalent: ""
        )
        openItem.target = self
        openSettingsItem = openItem
        menu.addItem(openItem)

        menu.addItem(.separator())

        let switchModesItem = NSMenuItem(title: "Switch Light/Dark modes", action: nil, keyEquivalent: "")
        let switchSubmenu = NSMenu(title: "Switch Light/Dark modes")

        let light = NSMenuItem(title: "Light mode", action: #selector(selectLightMode), keyEquivalent: "")
        light.target = self
        lightModeItem = light
        switchSubmenu.addItem(light)

        let dark = NSMenuItem(title: "Dark mode", action: #selector(selectDarkMode), keyEquivalent: "")
        dark.target = self
        darkModeItem = dark
        switchSubmenu.addItem(dark)

        let auto = NSMenuItem(title: "Auto mode", action: #selector(selectAutoMode), keyEquivalent: "")
        auto.target = self
        autoModeItem = auto
        switchSubmenu.addItem(auto)

        switchModesItem.submenu = switchSubmenu
        menu.addItem(switchModesItem)

        let loginItem = NSMenuItem(
            title: "Launch App at Login",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        loginItem.target = self
        launchAtLoginItem = loginItem
        menu.addItem(loginItem)

        let shortcutsItem = NSMenuItem(
            title: "Shortcut Mapping",
            action: #selector(openShortcutMapping),
            keyEquivalent: ""
        )
        shortcutsItem.target = self
        menu.addItem(shortcutsItem)

        item.submenu = menu
        return item
    }

    private func makeViewMenuItem() -> NSMenuItem {
        let item = NSMenuItem()
        let menu = NSMenu(title: "View")

        let newWindow = NSMenuItem(
            title: "New Window",
            action: #selector(newDocumentWindow),
            keyEquivalent: ""
        )
        newWindow.target = self
        newDocumentWindowViewItem = newWindow
        menu.addItem(newWindow)

        let split = NSMenuItem(
            title: "Split",
            action: #selector(toggleSplitView),
            keyEquivalent: ""
        )
        split.target = self
        toggleSplitItem = split
        menu.addItem(split)

        let orientation = NSMenuItem(
            title: "Toggle Split Orientation",
            action: #selector(toggleSplitOrientation),
            keyEquivalent: ""
        )
        orientation.target = self
        menu.addItem(orientation)

        menu.addItem(.separator())

        let globalGraph = NSMenuItem(
            title: "Open Global Graph View",
            action: #selector(openGlobalGraph),
            keyEquivalent: ""
        )
        globalGraph.target = self
        openGlobalGraphItem = globalGraph
        menu.addItem(globalGraph)

        let localGraph = NSMenuItem(
            title: "Open Local Graph View",
            action: #selector(openLocalGraph),
            keyEquivalent: ""
        )
        localGraph.target = self
        openLocalGraphItem = localGraph
        menu.addItem(localGraph)

        let analyzeLCC = NSMenuItem(
            title: "Analyze & Graph Keywords (LCC A–Z)",
            action: #selector(openLCCKeywordGraph),
            keyEquivalent: ""
        )
        analyzeLCC.target = self
        analyzeLCCGraphItem = analyzeLCC
        menu.addItem(analyzeLCC)

        let pinIndex = NSMenuItem(
            title: "Show Pin Index",
            action: #selector(openPinIndex),
            keyEquivalent: ""
        )
        pinIndex.target = self
        menu.addItem(pinIndex)

        menu.addItem(.separator())

        let fullScreen = NSMenuItem(
            title: "Enter Full Screen",
            action: #selector(NSWindow.toggleFullScreen(_:)),
            keyEquivalent: ""
        )
        menu.addItem(fullScreen)

        item.submenu = menu
        return item
    }

    private func makeWindowMenuItem() -> NSMenuItem {
        let item = NSMenuItem()
        let menu = NSMenu(title: "Window")

        let showMain = NSMenuItem(
            title: "Show Main Window",
            action: #selector(openMainWindow),
            keyEquivalent: ""
        )
        showMain.target = self
        menu.addItem(showMain)

        menu.addItem(.separator())

        let newWindow = NSMenuItem(
            title: "New Window",
            action: #selector(newDocumentWindow),
            keyEquivalent: ""
        )
        newWindow.target = self
        newDocumentWindowWinItem = newWindow
        menu.addItem(newWindow)

        let arrangeAll = NSMenuItem(
            title: "Arrange All",
            action: #selector(arrangeAllWindows),
            keyEquivalent: ""
        )
        arrangeAll.target = self
        arrangeAllItem = arrangeAll
        menu.addItem(arrangeAll)

        let switchWindowsItem = NSMenuItem(title: "Switch Windows", action: nil, keyEquivalent: "")
        let switchMenu = NSMenu(title: "Switch Windows")
        switchWindowsSubmenu = switchMenu
        switchWindowsItem.submenu = switchMenu
        menu.addItem(switchWindowsItem)

        let cycleSwitch = NSMenuItem(
            title: "Next Document Window",
            action: #selector(cycleSwitchWindow),
            keyEquivalent: ""
        )
        cycleSwitch.target = self
        cycleSwitchItem = cycleSwitch
        menu.addItem(cycleSwitch)

        menu.addItem(.separator())

        menu.addItem(NSMenuItem(
            title: "Minimize",
            action: #selector(NSWindow.performMiniaturize(_:)),
            keyEquivalent: ""
        ))
        menu.addItem(NSMenuItem(
            title: "Zoom",
            action: #selector(NSWindow.performZoom(_:)),
            keyEquivalent: ""
        ))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(
            title: "Bring All to Front",
            action: #selector(NSApplication.arrangeInFront(_:)),
            keyEquivalent: ""
        ))

        NSApp.windowsMenu = menu
        item.submenu = menu
        return item
    }

    // MARK: - Actions

    @objc private func openAbout() {
        WindowCoordinator.shared.showAboutWindow()
    }

    @objc private func openMainWindow() {
        WindowCoordinator.shared.showMainWindow()
    }

    @objc private func changeFolder() {
        WorkspaceManager.shared.changeFolder()
    }

    @objc private func refreshWorkspace() {
        WorkspaceManager.shared.refreshDocuments()
    }

    @objc private func saveActiveDocument() {
        WindowCoordinator.shared.saveActiveDocument()
    }

    @objc private func newDocumentWindow() {
        WindowCoordinator.shared.openNewWindowForActiveDocument()
    }

    @objc private func toggleSplitView() {
        WindowCoordinator.shared.toggleSplitOnActiveDocument()
    }

    @objc private func toggleSplitOrientation() {
        WindowCoordinator.shared.toggleSplitOrientationOnActiveDocument()
    }

    @objc private func arrangeAllWindows() {
        WindowCoordinator.shared.arrangeAllDocumentWindows()
    }

    @objc private func cycleSwitchWindow() {
        WindowCoordinator.shared.cycleSwitchDocumentWindow()
    }

    @objc private func focusListedDocumentWindow(_ sender: NSMenuItem) {
        guard let uuidString = sender.representedObject as? String,
              let id = UUID(uuidString: uuidString) else { return }
        WindowCoordinator.shared.focusDocumentSession(id: id)
    }

    @objc private func openGlobalGraph() {
        WindowCoordinator.shared.showGlobalGraphWindow()
    }

    @objc private func openLocalGraph() {
        WindowCoordinator.shared.showLocalGraphWindow()
    }

    @objc private func openLCCKeywordGraph() {
        WindowCoordinator.shared.showLCCGraphWindow(mode: .intraNoteLCC)
    }

    @objc private func openPinIndex() {
        WindowCoordinator.shared.showPinIndexWindow()
    }

    @objc private func openSettings() {
        WindowCoordinator.shared.showSettingsWindow(focusSection: .general)
    }

    @objc private func openShortcutMapping() {
        WindowCoordinator.shared.showSettingsWindow(focusSection: .shortcuts)
    }

    @objc private func selectLightMode() {
        AppSettings.shared.appearanceMode = .light
    }

    @objc private func selectDarkMode() {
        AppSettings.shared.appearanceMode = .dark
    }

    @objc private func selectAutoMode() {
        AppSettings.shared.appearanceMode = .auto
    }

    @objc private func toggleLaunchAtLogin() {
        AppSettings.shared.toggleLaunchAtLogin()
    }

    @objc private func openHelpTopic(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let topic = HelpTopic(rawValue: raw) else { return }
        WindowCoordinator.shared.showHelpWindow(topic: topic)
    }
}
