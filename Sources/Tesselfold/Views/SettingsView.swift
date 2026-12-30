import AppKit
import SwiftUI

public enum SettingsSection: String, CaseIterable, Identifiable, Sendable {
    case general = "General"
    case apiKeys = "API Keys"
    case shortcuts = "Shortcut Mapping"

    public var id: String { rawValue }
}

public struct SettingsView: View {
    @Environment(\.colorScheme) private var colorScheme

    private let settings = AppSettings.shared
    private let coordinator = WindowCoordinator.shared
    private let waterfall = APIKeyWaterfallManager.shared

    @State private var recordingAction: ShortcutAction?
    @State private var keyMonitor: Any?
    @State private var isTestingWaterfall = false
    @State private var waterfallTestResult: String?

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
                    switch coordinator.settingsFocusSection {
                    case .general:
                        generalSettingsSection(palette: palette)
                    case .apiKeys:
                        apiKeysWaterfallSection(palette: palette)
                    case .shortcuts:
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

    // MARK: - General Settings

    private func generalSettingsSection(palette: MonochromePalette) -> some View {
        VStack(alignment: .leading, spacing: 22) {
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
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.border, lineWidth: 1.5))

            VStack(alignment: .leading, spacing: 12) {
                Text("Launch App at Login")
                    .font(TesselfoldTypography.headline)
                    .foregroundStyle(palette.primaryText)

                Text("Automatically launch Tesselfold when you sign in to macOS. Toggling here or in the Settings menu bar keeps both controls synchronized and persisted across reboots.")
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                TesselfoldButton(
                    settings.launchAtLogin ? "Launch App at Login: On" : "Launch App at Login: Off",
                    isSelected: settings.launchAtLogin
                ) {
                    settings.toggleLaunchAtLogin()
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
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.border, lineWidth: 1.5))

            HStack(spacing: 12) {
                TesselfoldButton("Configure API Keys Waterfall", systemImage: "key.fill") {
                    coordinator.settingsFocusSection = .apiKeys
                }
                TesselfoldButton("Open Shortcut Mapping", systemImage: "keyboard") {
                    coordinator.settingsFocusSection = .shortcuts
                }
            }
        }
    }

    // MARK: - Feature 5: Top-Down API Key Priority Waterfall (Keychain + Explicit Consent)

    private func apiKeysWaterfallSection(palette: MonochromePalette) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            // Explicit Opt-In AI Consent Gate (Apple 5.1.2(i) & AU Privacy Act APP 1.7–1.9)
            VStack(alignment: .leading, spacing: 10) {
                Text("Third-Party AI Data Consent (Required Before AI Analysis)")
                    .font(TesselfoldTypography.headline)
                    .foregroundStyle(palette.primaryText)

                Text("Tesselfold keeps all documents local by default. When you click Analyze & Graph Keywords (LCC A–Z), excerpts from ONLY your explicitly selected document(s) are sent over HTTPS (with redirects disabled) to your configured AI provider(s) below in top-down waterfall order. If Priority #1 fails, the same text is forwarded to Priority #2, #3, etc. Clicking Test Waterfall Connection sends only a minimal 'Ping' check (no document text). Currently configured providers: \(waterfall.configuredProviderNamesSummary). API keys live exclusively in macOS Keychain. You may revoke consent at any time.")
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                TesselfoldButton(
                    waterfall.hasGrantedThirdPartyAIConsent
                        ? "AI Data Sharing Consent: Granted"
                        : "Grant Explicit Consent for AI Analysis",
                    isSelected: waterfall.hasGrantedThirdPartyAIConsent
                ) {
                    waterfall.hasGrantedThirdPartyAIConsent.toggle()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.border, lineWidth: 1.5))

            // Top-Down Priority Waterfall Rows
            VStack(alignment: .leading, spacing: 14) {
                Text("API Key Priority Waterfall (Top-Down Fallback)")
                    .font(TesselfoldTypography.headline)
                    .foregroundStyle(palette.primaryText)

                Text("Enter a natural-language label on the left and your API key on the right. Click the + button on the right of any API key textbox to add another API key row below. Tesselfold tries Priority #1 first and automatically falls back down to #2, #3, etc. if a key hits quota limits or errors.")
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                ForEach(Array(waterfall.slots.enumerated()), id: \.element.id) { index, slot in
                    apiKeyRow(index: index, slot: slot, palette: palette)
                }

                HStack(spacing: 12) {
                    TesselfoldButton(
                        isTestingWaterfall ? "Testing Waterfall…" : "Test Waterfall Connection",
                        systemImage: "bolt.horizontal.circle",
                        isSelected: isTestingWaterfall
                    ) {
                        runWaterfallTest()
                    }
                    .disabled(isTestingWaterfall)

                    Text("\(waterfall.configuredKeyCount) key(s) saved in macOS Keychain")
                        .font(TesselfoldTypography.body)
                        .foregroundStyle(palette.secondaryText)
                }

                if let kcError = waterfall.lastKeychainError {
                    Text(kcError)
                        .font(TesselfoldTypography.bodyBold)
                        .foregroundStyle(palette.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text(waterfallTestResult ?? waterfall.lastWaterfallStatus)
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(palette.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.border, lineWidth: 1.5))
        }
    }

    private func apiKeyRow(index: Int, slot: APIKeySlot, palette: MonochromePalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Text("#\(index + 1)")
                    .font(TesselfoldTypography.bodyBold)
                    .foregroundStyle(palette.primaryText)
                    .frame(width: 34, alignment: .leading)

                // Left textbox: Natural-language API key label
                TesselfoldTextField(
                    "API key label (e.g., Gemini Free Primary)",
                    text: Binding(
                        get: { waterfall.slots[safe: index]?.label ?? "" },
                        set: { newValue in
                            if waterfall.slots.indices.contains(index) {
                                waterfall.slots[index].label = newValue
                            }
                        }
                    )
                )
                .frame(minWidth: 200, maxWidth: 260)

                // Right of label: API Key textbox (Keychain-backed)
                TesselfoldSecureField(
                    "Paste API key (stored in macOS Keychain)",
                    text: Binding(
                        get: { waterfall.secret(for: slot.id) },
                        set: { waterfall.setSecret($0, for: slot.id) }
                    )
                )

                // Plus symbol button (+) directly on the right of the API key textbox
                TesselfoldButton("+", systemImage: nil) {
                    waterfall.addSlotBelow(after: slot.id)
                }
                .accessibilityLabel("Add another API key textbox below")
            }

            // Secondary row: Provider, optional Model override, Up/Down priority, Remove
            HStack(alignment: .center, spacing: 10) {
                Picker("Provider", selection: Binding(
                    get: { waterfall.slots[safe: index]?.provider ?? .gemini },
                    set: { newProvider in
                        if waterfall.slots.indices.contains(index) {
                            waterfall.slots[index].provider = newProvider
                        }
                    }
                )) {
                    ForEach(APIProviderKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .font(TesselfoldTypography.body)
                .frame(maxWidth: 260)

                TesselfoldTextField(
                    "Model (default: \(slot.provider.defaultModel))",
                    text: Binding(
                        get: { waterfall.slots[safe: index]?.customModelName ?? "" },
                        set: { newValue in
                            if waterfall.slots.indices.contains(index) {
                                waterfall.slots[index].customModelName = newValue
                            }
                        }
                    )
                )

                TesselfoldButton("↑") {
                    waterfall.moveSlotUp(id: slot.id)
                }
                .disabled(index == 0)
                .accessibilityLabel("Move priority up")

                TesselfoldButton("↓") {
                    waterfall.moveSlotDown(id: slot.id)
                }
                .disabled(index >= waterfall.slots.count - 1)
                .accessibilityLabel("Move priority down")

                TesselfoldButton("Remove") {
                    waterfall.removeSlot(id: slot.id)
                }
            }

            if slot.provider == .custom {
                TesselfoldTextField(
                    "Custom HTTPS OpenAI-compatible endpoint (https://…/chat/completions)",
                    text: Binding(
                        get: { waterfall.slots[safe: index]?.customEndpointURL ?? "" },
                        set: { newValue in
                            if waterfall.slots.indices.contains(index) {
                                waterfall.slots[index].customEndpointURL = newValue
                            }
                        }
                    )
                )
            }
        }
        .padding(14)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.border, lineWidth: 1))
    }

    private func runWaterfallTest() {
        isTestingWaterfall = true
        waterfallTestResult = "Running top-down API key waterfall connectivity check…"
        Task { @MainActor in
            defer { isTestingWaterfall = false }
            do {
                let response = try await waterfall.executePromptWithWaterfall(
                    systemPrompt: "Respond with exactly the word OK.",
                    userPrompt: "Ping"
                )
                waterfallTestResult = "Connected via \(response.usedLabel) (\(response.provider.displayName)). Attempts:\n" + response.attemptsLog.joined(separator: "\n")
            } catch {
                waterfallTestResult = error.localizedDescription
            }
        }
    }

    // MARK: - Shortcut Mapping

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

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
