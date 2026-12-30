import AppKit
import Foundation
import Observation
import ServiceManagement

public enum AppearanceMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case light
    case dark
    case auto

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .light: return "Light mode"
        case .dark: return "Dark mode"
        case .auto: return "Auto mode"
        }
    }

    public var nsAppearance: NSAppearance? {
        switch self {
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        case .auto: return nil
        }
    }
}

public enum ShortcutAction: String, CaseIterable, Identifiable, Codable, Sendable {
    case openSettings
    case importDocuments
    case changeSaveFolder
    case newDocumentWindow
    case toggleSplitView
    case arrangeAllWindows
    case switchWindows
    case openGlobalGraph
    case openLocalGraph
    case analyzeLCCGraph

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .openSettings: return "Open Settings"
        case .importDocuments: return "Refresh Folder"
        case .changeSaveFolder: return "Change Folder"
        case .newDocumentWindow: return "New Window (Multi-View)"
        case .toggleSplitView: return "Split / Remove Split"
        case .arrangeAllWindows: return "Arrange All Windows"
        case .switchWindows: return "Switch Windows"
        case .openGlobalGraph: return "Open Global Graph View"
        case .openLocalGraph: return "Open Local Graph View"
        case .analyzeLCCGraph: return "Analyze & Graph Keywords (LCC A–Z)"
        }
    }
}

public struct KeyBinding: Codable, Equatable, Sendable {
    public var key: String
    public var modifierRawValue: UInt

    public init(key: String, modifierRawValue: UInt) {
        self.key = key
        self.modifierRawValue = modifierRawValue
    }

    public var modifierFlags: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifierRawValue)
            .intersection([.command, .option, .control, .shift])
    }

    public var displayString: String {
        var parts = ""
        let flags = modifierFlags
        if flags.contains(.control) { parts += "⌃" }
        if flags.contains(.option) { parts += "⌥" }
        if flags.contains(.shift) { parts += "⇧" }
        if flags.contains(.command) { parts += "⌘" }
        parts += key.uppercased()
        return parts
    }
}

@MainActor
@Observable
public final class AppSettings {
    public static let shared = AppSettings()

    private enum Keys {
        static let appearanceMode = "tesselfold.settings.appearanceMode"
        static let launchAtLogin = "tesselfold.settings.launchAtLogin"
        static let shortcutMappings = "tesselfold.settings.shortcutMappings"
    }

    private let defaults: UserDefaults

    public var appearanceMode: AppearanceMode {
        didSet {
            defaults.set(appearanceMode.rawValue, forKey: Keys.appearanceMode)
            applyAppearance()
            onSettingsChanged?()
        }
    }

    public var launchAtLogin: Bool {
        didSet {
            defaults.set(launchAtLogin, forKey: Keys.launchAtLogin)
            syncLoginItemRegistration(enabled: launchAtLogin)
            onSettingsChanged?()
        }
    }

    public var launchAtLoginStatusMessage: String?

    /// All shortcut keys are intentionally unassigned (`nil`) by default until the user assigns them.
    public var shortcutMappings: [ShortcutAction: KeyBinding] {
        didSet {
            persistShortcuts()
            onSettingsChanged?()
        }
    }

    public var onSettingsChanged: (() -> Void)?

    private init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let raw = defaults.string(forKey: Keys.appearanceMode),
           let mode = AppearanceMode(rawValue: raw) {
            self.appearanceMode = mode
        } else {
            self.appearanceMode = .auto
        }

        // M11 fix: Reconcile live macOS SMAppService status accurately at startup
        let liveStatus = SMAppService.mainApp.status
        self.launchAtLogin = (liveStatus == .enabled)
        switch liveStatus {
        case .enabled:
            self.launchAtLoginStatusMessage = "Enabled in macOS Login Items."
        case .requiresApproval:
            self.launchAtLoginStatusMessage = "Pending user approval in macOS System Settings → General → Login Items."
        default:
            self.launchAtLoginStatusMessage = nil
        }

        if let data = defaults.data(forKey: Keys.shortcutMappings),
           let decoded = try? JSONDecoder().decode([String: KeyBinding].self, from: data) {
            var restored: [ShortcutAction: KeyBinding] = [:]
            for (rawKey, binding) in decoded {
                if let action = ShortcutAction(rawValue: rawKey) {
                    restored[action] = binding
                }
            }
            self.shortcutMappings = restored
        } else {
            self.shortcutMappings = [:]
        }
    }

    public func applyAppearance() {
        NSApp?.appearance = appearanceMode.nsAppearance
    }

    public func toggleLaunchAtLogin() {
        launchAtLogin.toggle()
    }

    public func binding(for action: ShortcutAction) -> KeyBinding? {
        shortcutMappings[action]
    }

    public func setBinding(_ binding: KeyBinding?, for action: ShortcutAction) {
        if let binding {
            // Prevent duplicate bindings across actions
            for (existingAction, existingBinding) in shortcutMappings where existingAction != action {
                if existingBinding == binding {
                    shortcutMappings.removeValue(forKey: existingAction)
                }
            }
            shortcutMappings[action] = binding
        } else {
            shortcutMappings.removeValue(forKey: action)
        }
    }

    public func clearAllShortcuts() {
        shortcutMappings = [:]
    }

    private func persistShortcuts() {
        var encodable: [String: KeyBinding] = [:]
        for (action, binding) in shortcutMappings {
            encodable[action.rawValue] = binding
        }
        if let data = try? JSONEncoder().encode(encodable) {
            defaults.set(data, forKey: Keys.shortcutMappings)
        }
    }

    private func syncLoginItemRegistration(enabled: Bool) {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
            let actual = SMAppService.mainApp.status
            switch actual {
            case .enabled:
                launchAtLoginStatusMessage = "Enabled in macOS Login Items."
            case .requiresApproval:
                launchAtLoginStatusMessage = "Pending approval in macOS System Settings → General → Login Items."
            default:
                launchAtLoginStatusMessage = "Disabled in macOS Login Items."
            }
        } catch {
            launchAtLoginStatusMessage = "Could not update macOS Login Items: \(error.localizedDescription)"
        }
    }
}
