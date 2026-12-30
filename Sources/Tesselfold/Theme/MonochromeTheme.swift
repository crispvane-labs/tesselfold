import SwiftUI

public struct MonochromePalette: Sendable {
    public let isDark: Bool

    public init(colorScheme: ColorScheme) {
        self.isDark = (colorScheme == .dark)
    }

    public var windowBackground: Color {
        isDark ? .black : .white
    }

    public var primaryText: Color {
        isDark ? .white : .black
    }

    /// Per app-monochrome-text-and-background rule: all grey/secondary text is pure white in Dark Mode and pure black in Light Mode.
    public var secondaryText: Color {
        isDark ? .white : .black
    }

    /// Inverse high-contrast placeholder text in all textboxes.
    public var placeholderText: Color {
        isDark ? .white : .black
    }

    public var border: Color {
        isDark ? .white : .black
    }

    public var buttonDefaultBackground: Color {
        isDark ? .white : .black
    }

    public var buttonDefaultForeground: Color {
        isDark ? .black : .white
    }

    public var buttonSelectedBackground: Color {
        isDark ? .black : .white
    }

    public var buttonSelectedForeground: Color {
        isDark ? .white : .black
    }

    public var buttonSelectedOutline: Color {
        isDark ? .white : .black
    }
}

public enum TesselfoldTypography {
    /// Elderly-readable minimum font size floor (>= 16 pt baseline).
    public static let body: Font = .system(size: 16, weight: .regular)
    public static let bodyBold: Font = .system(size: 16, weight: .semibold)
    public static let subheadline: Font = .system(size: 18, weight: .semibold)
    public static let headline: Font = .system(size: 20, weight: .bold)
    public static let title: Font = .system(size: 26, weight: .bold)
}
