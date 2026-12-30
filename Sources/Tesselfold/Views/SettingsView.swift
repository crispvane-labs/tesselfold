import AppKit
import SwiftUI

public enum SettingsSection: String, CaseIterable, Identifiable, Sendable {
    case general = "General"
    case shortcuts = "Shortcut Mapping"

    public var id: String { rawValue }
}

public struct SettingsView: View {
    @Environment(\.colorScheme) private var colorScheme

    private let settings = AppSettings.shared
    private let coordinator = WindowCoordinator.shared

    @State private var recordingAction: ShortcutAction?
    @State private var keyMonitor: Any?

    public init() {}

    public var body: some View {
        let palette = MonochromePalette(colorScheme: colorScheme)

        VStack(spacing: 0) {
            // Settings Header & Section Tabs
            HStack(alignment: .center, spacing: 12) {
                Text("Settings")
                    .font(TesselfoldTypography.title)
                    .foregroundStyle(palette.primaryText)

                Spacer()

                ForEach(SettingsSection.allCases) { section in
                    TesselfoldButton(
                        section.rawValue,
                        isSelected: coordinator.settingsFocusSection == section
                    ) {
                        stopRecording()
                        coordinator.settingsFocusSection = section
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)

            Rectangle()
                .fill(palette.border)
                .frame(height: 1)

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 24) {
                    if coordinator.settingsFocusSection == .general {
                        generalSettingsSection(palette: palette)
                    } else {
                        shortcutMappingSection(palette: palette)
                    }
                }
                .padding(24)
            }
        }
        .background(palette.windowBackground)
        .onDisappear {
            stopRecording()
        }
    }

    private func generalSettingsSection(palette: MonochromePalette) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            // Appearance Mode (Light / Dark / Auto)
            VStack(alignment: .leading, spacing: 12) {
                Text("Switch Light/Dark modes")
                    .font(TesselfoldTypography.headline)
                    .foregroundStyle(palette.primaryText)

                Text("Choose pure high-contrast monochrome Light mode, Dark mode, or Auto mode (follows your macOS live appearance). Synchronized with the Settings menu bar.")
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 12) {
                    ForEach(AppearanceMode.allCases) { mode in
                        TesselfoldButton(
                            mode.displayTitle,
                            isSelected: settings.appearanceMode == mode
                        ) {
                            settings.appearanceMode = mode
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(palette.border, lineWidth: 1.5)
            )

            // Launch App at Login (Synchronized with Settings Menu Bar)
            VStack(alignment: .leading, spacing: 12) {
                Text("Launch App at Login")
                    .font(TesselfoldTypography.headline)
                    .foregroundStyle(palette.primaryText)

                Text("Automatically launch Tesselfold when you sign in to macOS. Toggling here or in the Settings menu bar keeps both controls synchronized and persisted across reboots.")
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 12) {
                    TesselfoldButton(
                        settings.launchAtLogin ? "Launch App at Login: On" : "Launch App at Login: Off",
                        isSelected: settings.launchAtLogin
                    ) {
                        settings.toggleLaunchAtLogin()
                    }
                }

                if let status = settings.launchAtLoginStatusMessage {
                    Text(status)
                        .font(TesselfoldTypography.body)
                        .foregroundStyle(palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(palette.border, lineWidth: 1.5)
            )

            // Shortcut Mapping Entry Point
            VStack(alignment: .leading, spacing: 12) {
                Text("Shortcut Mapping")
                    .font(TesselfoldTypography.headline)
                    .foregroundStyle(palette.primaryText)

                Text("All keyboard shortcuts are unassigned by default so they never conflict with your macOS workflow. Click below to assign custom shortcuts manually.")
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                TesselfoldButton("Open Shortcut Mapping", systemImage: "keyboard") {
                    coordinator.settingsFocusSection = .shortcuts
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(palette.border, lineWidth: 1.5)
            )
        }
    }

    private func shortcutMappingSection(palette: MonochromePalette) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Shortcut Mapping")
                        .font(TesselfoldTypography.headline)
                        .foregroundStyle(palette.primaryText)
                    Text("All shortcuts start unassigned by default. Click Assign on any action and press a modifier key (⌘, ⌥, ⌃, or ⇧) plus a character key. Press Escape to cancel.")
                        .font(TesselfoldTypography.body)
                        .foregroundStyle(palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 16)

                TesselfoldButton("Clear All Shortcuts") {
                    stopRecording()
                    settings.clearAllShortcuts()
                }
            }

            ForEach(ShortcutAction.allCases) { action in
                HStack(alignment: .center, spacing: 12) {
                    Text(action.displayTitle)
                        .font(TesselfoldTypography.bodyBold)
                        .foregroundStyle(palette.primaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 12)

                    let currentLabel: String = {
                        if recordingAction == action {
                            return "Press shortcut keys…"
                        }
                        return settings.binding(for: action)?.displayString ?? "Unassigned"
                    }()

                    Text(currentLabel)
                        .font(TesselfoldTypography.body)
                        .foregroundStyle(palette.primaryText)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(palette.border, lineWidth: 1.5)
                        )

                    TesselfoldButton(
                        recordingAction == action ? "Cancel" : "Assign",
                        isSelected: recordingAction == action
                    ) {
                        if recordingAction == action {
                            stopRecording()
                        } else {
                            startRecording(for: action)
                        }
                    }

                    if settings.binding(for: action) != nil {
                        TesselfoldButton("Clear") {
                            settings.setBinding(nil, for: action)
                        }
                    }
                }
                .padding(14)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(palette.border, lineWidth: 1)
                )
            }
        }
    }

    private func startRecording(for action: ShortcutAction) {
        stopRecording()
        recordingAction = action
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Escape cancels recording
            if event.keyCode == 53 {
                stopRecording()
                return nil
            }
            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard !modifiers.isEmpty,
                  let chars = event.charactersIgnoringModifiers,
                  let firstChar = chars.first,
                  !firstChar.isWhitespace else {
                return nil
            }
            let binding = KeyBinding(key: String(firstChar).uppercased(), modifierRawValue: modifiers.rawValue)
            settings.setBinding(binding, for: action)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        recordingAction = nil
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }
}
