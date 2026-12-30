import Foundation

public enum HelpTopic: String, CaseIterable, Identifiable, Sendable {
    case searchHelp
    case featuresAndUsage
    case legalAndLicenses
    case privacyAndSecurity
    case reportAConcern
    case thirdPartyNotices

    public var id: String { rawValue }

    /// Alphabetically ordered items displayed below the fixed "Search Help" menu item.
    public static let alphabeticalTopics: [HelpTopic] = [
        .featuresAndUsage,
        .legalAndLicenses,
        .privacyAndSecurity,
        .reportAConcern,
        .thirdPartyNotices
    ]

    public var menuTitle: String {
        switch self {
        case .searchHelp:
            return "Search Help"
        case .featuresAndUsage:
            return "Features and Usage guide"
        case .legalAndLicenses:
            return "Legal & Licenses"
        case .privacyAndSecurity:
            return "Privacy & Security"
        case .reportAConcern:
            return "Report a Concern"
        case .thirdPartyNotices:
            return "Third Party Notices & Consent"
        }
    }

    public var summary: String {
        switch self {
        case .searchHelp:
            return "Search Tesselfold help articles, accessibility guides, privacy disclosures, and legal notices."
        case .featuresAndUsage:
            return "Overview of Tesselfold's local document workspace, multi-view window management, and interactive knowledge graph."
        case .legalAndLicenses:
            return "Software license, trademark reservation, and nominative fair-use notices."
        case .privacyAndSecurity:
            return "Zero-PII local-first architecture, macOS App Sandbox boundaries, and Keychain API key storage."
        case .reportAConcern:
            return "How to report accessibility issues, bugs, or security vulnerabilities."
        case .thirdPartyNotices:
            return "Open-source acknowledgements, third-party format compatibility notices, and explicit AI consent disclosures."
        }
    }

    public var bodySections: [(heading: String, text: String)] {
        switch self {
        case .searchHelp:
            return [
                (
                    "Using Search Help",
                    "Type any topic keyword above to filter Tesselfold's built-in documentation across features, privacy, security, and legal notices."
                )
            ]
        case .featuresAndUsage:
            return [
                (
                    "Local-First Document Workspace",
                    "Tesselfold reads all file types live from ~/Documents/Tesselfold_graph_view_in_document_data (auto-created if missing, customizable via Change Folder) using native macOS FSEvents + kqueue watching, with a collapsible multi-select left sidebar supporting Select All, Shift-click range selection, and Command-click non-adjacent selection."
                ),
                (
                    "Multi-View Window Management",
                    "Open multiple live windows of the same document (New Window), divide a window into two independently scrollable panes (Split / Remove Split), tile windows neatly (Arrange All), and jump rapidly between open views (Switch Windows)."
                ),
                (
                    "Interactive Global & Local Knowledge Graphs",
                    "Visualize document connections and Library of Congress Classification (A–Z) colour-coded keyword graphs with relationship-strength edge lengths and frequency-scaled, viewport-adaptive keyword typography."
                ),
                (
                    "Accessibility & Settings",
                    "Switch between Light mode, Dark mode, and Auto mode under Settings, toggle Launch App at Login, and manually assign keyboard shortcuts under Shortcut Mapping (all shortcuts start unassigned by default)."
                )
            ]
        case .legalAndLicenses:
            return [
                (
                    "Brand & Trademark Notice",
                    "Tesselfold and its associated monochrome mark are reserved. Product names such as Microsoft Word, Apple Pages, Google Docs, Obsidian, and Library of Congress Classification belong to their respective owners and are referenced strictly for compatibility and educational clarity with no affiliation or endorsement."
                ),
                (
                    "Australian & International Compliance",
                    "Tesselfold is designed to operate in compliance with the Australian Privacy Act 1988, Australian Consumer Law, Copyright Act 1968, and international data protection and accessibility standards (WCAG 2.2 AA)."
                )
            ]
        case .privacyAndSecurity:
            return [
                (
                    "Zero-PII Local-First Design",
                    "Tesselfold requires no user account, collects no telemetry or analytics, and keeps your documents locally on your Mac inside your chosen Documents folder."
                ),
                (
                    "macOS App Sandbox & Keychain Protection",
                    "Tesselfold runs inside the macOS App Sandbox with least-privilege permissions. Optional user-supplied AI API keys are stored exclusively in macOS Keychain and are never written to plaintext preferences or logs."
                )
            ]
        case .reportAConcern:
            return [
                (
                    "Support & Vulnerability Reporting",
                    "Visit https://www.crispvanelabs.com/tesselfold for documentation, privacy policy details, accessibility feedback, and responsible security vulnerability disclosure."
                )
            ]
        case .thirdPartyNotices:
            return [
                (
                    "Third-Party AI Opt-In Consent",
                    "Tesselfold never sends your document text to any external AI service automatically. Outbound AI keyword analysis only runs after you configure your own API key(s) in Settings → API Keys and explicitly grant opt-in consent. If Priority #1 fails, the same selected document text is forwarded top-down to Priority #2, #3, etc. over HTTPS with redirects disabled."
                ),
                (
                    "Native Apple Frameworks",
                    "Built natively with Swift 6, SwiftUI, AppKit, PDFKit, Security (Keychain), and ServiceManagement on macOS."
                )
            ]
        }
    }
}
