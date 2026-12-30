import SwiftUI

/// Official Library of Congress Classification — Main Classes (A–Z) with English terms and distinct accessible colour coding.
public enum LCCMainClass: String, CaseIterable, Identifiable, Codable, Sendable {
    case A, B, C, D, E, F, G, H, J, K, L, M, N, P, Q, R, S, T, U, V, Z

    public var id: String { rawValue }

    public var englishName: String {
        switch self {
        case .A: return "General Works"
        case .B: return "Philosophy, Psychology, Religion"
        case .C: return "Auxiliary Sciences of History"
        case .D: return "World History"
        case .E: return "History of the Americas"
        case .F: return "History of the Americas (Local)"
        case .G: return "Geography, Anthropology, Recreation"
        case .H: return "Social Sciences"
        case .J: return "Political Science"
        case .K: return "Law"
        case .L: return "Education"
        case .M: return "Music"
        case .N: return "Fine Arts"
        case .P: return "Language and Literature"
        case .Q: return "Science"
        case .R: return "Medicine"
        case .S: return "Agriculture"
        case .T: return "Technology"
        case .U: return "Military Science"
        case .V: return "Naval Science"
        case .Z: return "Bibliography, Library Science, Information Resources"
        }
    }

    public var fullLabel: String {
        "\(rawValue) — \(englishName)"
    }

    /// High-visibility category colour for Graph Canvas nodes & LCC Legend swatches.
    public var categoryColor: Color {
        switch self {
        case .A: return Color(red: 0.45, green: 0.48, blue: 0.54) // Slate
        case .B: return Color(red: 0.56, green: 0.27, blue: 0.76) // Amethyst
        case .C: return Color(red: 0.65, green: 0.46, blue: 0.24) // Bronze
        case .D: return Color(red: 0.78, green: 0.34, blue: 0.14) // Burnt Sienna
        case .E: return Color(red: 0.85, green: 0.47, blue: 0.12) // Amber Ochre
        case .F: return Color(red: 0.82, green: 0.62, blue: 0.10) // Goldenrod
        case .G: return Color(red: 0.16, green: 0.62, blue: 0.42) // Emerald Teal
        case .H: return Color(red: 0.14, green: 0.52, blue: 0.78) // Cerulean
        case .J: return Color(red: 0.22, green: 0.34, blue: 0.78) // Royal Cobalt
        case .K: return Color(red: 0.62, green: 0.16, blue: 0.28) // Crimson Burgundy
        case .L: return Color(red: 0.20, green: 0.66, blue: 0.68) // Cyan Turquoise
        case .M: return Color(red: 0.82, green: 0.22, blue: 0.56) // Magenta Rose
        case .N: return Color(red: 0.90, green: 0.32, blue: 0.36) // Coral Red
        case .P: return Color(red: 0.44, green: 0.32, blue: 0.82) // Indigo Violet
        case .Q: return Color(red: 0.08, green: 0.58, blue: 0.32) // Science Green
        case .R: return Color(red: 0.84, green: 0.16, blue: 0.20) // Medical Red
        case .S: return Color(red: 0.44, green: 0.64, blue: 0.14) // Olive Leaf
        case .T: return Color(red: 0.06, green: 0.44, blue: 0.86) // Tech Blue
        case .U: return Color(red: 0.42, green: 0.46, blue: 0.26) // Field Olive
        case .V: return Color(red: 0.12, green: 0.38, blue: 0.56) // Deep Naval
        case .Z: return Color(red: 0.64, green: 0.26, blue: 0.62) // Archival Plum
        }
    }

    public static func from(code: String?) -> LCCMainClass {
        guard let raw = code?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
              let firstChar = raw.first,
              let matched = LCCMainClass(rawValue: String(firstChar)) else {
            return .A
        }
        return matched
    }
}
