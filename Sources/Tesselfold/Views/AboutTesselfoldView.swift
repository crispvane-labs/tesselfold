import SwiftUI

public struct AboutTesselfoldView: View {
    @Environment(\.colorScheme) private var colorScheme

    public init() {}

    public var body: some View {
        let palette = MonochromePalette(colorScheme: colorScheme)

        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Tesselfold")
                    .font(TesselfoldTypography.title)
                    .foregroundStyle(palette.primaryText)

                Text("Version 0.1.0 (Feature 1 — Accessible Monochrome Shell & Settings)")
                    .font(TesselfoldTypography.bodyBold)
                    .foregroundStyle(palette.secondaryText)

                Text("A local-first, zero-PII macOS workspace for multi-format documents, multi-view window management, and interactive force-directed knowledge graphs.")
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(palette.primaryText)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Architecture & Privacy")
                        .font(TesselfoldTypography.headline)
                        .foregroundStyle(palette.primaryText)
                    Text("Native Swift 6 (Apple silicon / Universal macOS), App Sandbox enabled, zero telemetry, zero user accounts, and WCAG 2.2 AA accessible monochrome interface.")
                        .font(TesselfoldTypography.body)
                        .foregroundStyle(palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(palette.border, lineWidth: 1.5)
                )

                Text("Documentation & Privacy Policy: https://www.crispvanelabs.com/tesselfold")
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(24)
        }
        .background(palette.windowBackground)
    }
}
