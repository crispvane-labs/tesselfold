import SwiftUI

public struct MainWorkspaceView: View {
    @Environment(\.colorScheme) private var colorScheme

    private let settings = AppSettings.shared
    private let coordinator = WindowCoordinator.shared

    @State private var quickFilterText: String = ""

    public init() {}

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
            .padding(.vertical, 18)

            Rectangle()
                .fill(palette.border)
                .frame(height: 1)

            // Vertically Scrollable Workspace Overview (sized cleanly for 14-inch MacBook Pro without excess bottom blank space)
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 20) {
                    // Quick Appearance & Settings Status Bar
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Quick Appearance & Accessibility Controls")
                            .font(TesselfoldTypography.headline)
                            .foregroundStyle(palette.primaryText)

                        HStack(spacing: 12) {
                            ForEach(AppearanceMode.allCases) { mode in
                                TesselfoldButton(
                                    mode.displayTitle,
                                    isSelected: settings.appearanceMode == mode
                                ) {
                                    settings.appearanceMode = mode
                                }
                            }

                            Spacer(minLength: 12)

                            TesselfoldButton(
                                "Launch App at Login",
                                isSelected: settings.launchAtLogin
                            ) {
                                settings.toggleLaunchAtLogin()
                            }
                        }

                        TesselfoldTextField(
                            "Preview high-contrast inverse placeholder text (search activates in Feature 2)",
                            text: $quickFilterText
                        )
                    }
                    .padding(20)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(palette.border, lineWidth: 1.5)
                    )

                    // Alternating Black & White Dotted-Line Drop Zone Preview (Feature 2 Import Target)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Document Save Folder & Multi-Format Drop Zone")
                            .font(TesselfoldTypography.headline)
                            .foregroundStyle(palette.primaryText)
                        Text("Default folder: ~/Documents/Tesselfold (customizable via Change Save Document Folder in Feature 2). Ready for .docx, .pages, exported Google Docs, .md, .txt, .rtf, .html, and .pdf files.")
                            .font(TesselfoldTypography.body)
                            .foregroundStyle(palette.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .overlay(AlternatingDottedBorder(cornerRadius: 12, lineWidth: 2))

                    // Feature Roadmap Cards (Two-Column Grid for Balanced 14" MacBook Pro Fit)
                    HStack(alignment: .top, spacing: 16) {
                        roadmapCard(
                            title: "Multi-View Window Management",
                            subtitle: "Feature 3",
                            description: "Open multiple synchronized live windows of the same document (New Window), split any window into two independently scrollable panes (Split / Remove Split), tile windows (Arrange All), and switch instantly (Switch Windows).",
                            palette: palette
                        )

                        roadmapCard(
                            title: "Global & Local LCC (A–Z) Knowledge Graph",
                            subtitle: "Features 4–6",
                            description: "Force-directed Global and Local graphs with a top-down Keychain API key waterfall, AI non-function word extraction, Library of Congress (A–Z) colour-coded nodes, relationship-strength edge lengths, and frequency/density-adaptive keyword typography.",
                            palette: palette
                        )
                    }

                    // Action Row
                    HStack(spacing: 12) {
                        TesselfoldButton("Shortcut Mapping", systemImage: "keyboard") {
                            coordinator.showSettingsWindow(focusSection: .shortcuts)
                        }
                        TesselfoldButton("Features and Usage guide", systemImage: "book") {
                            coordinator.showHelpWindow(topic: .featuresAndUsage)
                        }
                        TesselfoldButton("Privacy & Security", systemImage: "lock.shield") {
                            coordinator.showHelpWindow(topic: .privacyAndSecurity)
                        }
                    }
                }
                .padding(24)
            }
        }
        .background(palette.windowBackground)
    }

    private func roadmapCard(
        title: String,
        subtitle: String,
        description: String,
        palette: MonochromePalette
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(subtitle)
                .font(TesselfoldTypography.bodyBold)
                .foregroundStyle(palette.secondaryText)
            Text(title)
                .font(TesselfoldTypography.subheadline)
                .foregroundStyle(palette.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            Text(description)
                .font(TesselfoldTypography.body)
                .foregroundStyle(palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(palette.border, lineWidth: 1.5)
        )
    }
}
