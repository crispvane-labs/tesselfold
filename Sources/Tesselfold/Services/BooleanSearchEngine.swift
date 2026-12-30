import Foundation

/// Core Boolean & Search Operator Engine aligned with MIT Libraries Database Search Tips:
/// - Boolean operators: AND, OR, NOT / AND NOT / -exclusion
/// - Grouping / Nesting: (...)
/// - Exact phrase: "..."
/// - Truncation & Wildcards: * (zero or more chars), ? or # (single char)
/// - Proximity: NEAR/n, W/n
/// - Field / Scope qualifiers: type:, title:, tag: (including quoted values like title:"two words")
public enum BooleanSearchEngine {
    public struct SearchResult: Identifiable, Sendable {
        public let document: DocumentItem
        public let snippet: String
        public var id: String { document.id }
    }

    public static func filter(_ documents: [DocumentItem], query: String) -> [SearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return documents.map { SearchResult(document: $0, snippet: defaultSnippet(for: $0)) }
        }

        let tokens = tokenize(trimmed)
        var parser = QueryParser(tokens: tokens)
        guard let expression = parser.parseExpression() else {
            return documents.map { SearchResult(document: $0, snippet: defaultSnippet(for: $0)) }
        }

        let highlightTerms = extractPositiveTerms(from: expression)
        return documents.compactMap { doc in
            let context = DocumentSearchContext(document: doc)
            guard evaluate(expression, against: context) else { return nil }
            let snippet = buildSnippet(for: doc, matching: highlightTerms)
            return SearchResult(document: doc, snippet: snippet)
        }
    }

    // MARK: - Tokenizer

    private enum Token: Equatable {
        case leftParen
        case rightParen
        case andOp
        case orOp
        case notOp
        case proximity(distance: Int, ordered: Bool)
        case phrase(String)
        case field(name: String, value: String)
        case word(String)
    }

    private static func tokenize(_ input: String) -> [Token] {
        var tokens: [Token] = []
        let chars = Array(input)
        var i = 0

        while i < chars.count {
            let c = chars[i]
            if c.isWhitespace {
                i += 1
                continue
            }
            if c == "(" {
                tokens.append(.leftParen)
                i += 1
                continue
            }
            if c == ")" {
                tokens.append(.rightParen)
                i += 1
                continue
            }
            if c == "\"" {
                i += 1
                var phrase = ""
                while i < chars.count, chars[i] != "\"" {
                    phrase.append(chars[i])
                    i += 1
                }
                if i < chars.count, chars[i] == "\"" { i += 1 }
                let cleaned = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty {
                    tokens.append(.phrase(cleaned.lowercased()))
                }
                continue
            }

            // Read raw word token, supporting quoted field values like title:"two words" (M12 fix)
            var raw = ""
            while i < chars.count, !chars[i].isWhitespace, chars[i] != "(", chars[i] != ")" {
                if chars[i] == "\"" {
                    i += 1
                    while i < chars.count, chars[i] != "\"" {
                        raw.append(chars[i])
                        i += 1
                    }
                    if i < chars.count, chars[i] == "\"" { i += 1 }
                } else {
                    raw.append(chars[i])
                    i += 1
                }
            }

            let upper = raw.uppercased()
            if upper == "AND" {
                tokens.append(.andOp)
            } else if upper == "OR" {
                tokens.append(.orOp)
            } else if upper == "NOT" {
                tokens.append(.notOp)
            } else if raw.hasPrefix("-"), raw.count > 1 {
                tokens.append(.notOp)
                let rest = String(raw.dropFirst())
                tokens.append(classifyWordOrField(rest))
            } else if upper.hasPrefix("NEAR/"), let dist = Int(upper.dropFirst(5)), dist >= 0 {
                tokens.append(.proximity(distance: dist, ordered: false))
            } else if upper.hasPrefix("W/"), let dist = Int(upper.dropFirst(2)), dist >= 0 {
                tokens.append(.proximity(distance: dist, ordered: true))
            } else {
                tokens.append(classifyWordOrField(raw))
            }
        }
        return tokens
    }

    private static func classifyWordOrField(_ raw: String) -> Token {
        if let colonIndex = raw.firstIndex(of: ":") {
            let fieldName = String(raw[..<colonIndex]).lowercased()
            let value = String(raw[raw.index(after: colonIndex)...])
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                .lowercased()
            if ["type", "title", "tag"].contains(fieldName), !value.isEmpty {
                return .field(name: fieldName, value: value)
            }
        }
        return .word(raw.lowercased())
    }

    // MARK: - AST & Recursive Descent Parser (M12 fix: Proximity binds tighter than AND)

    private indirect enum Expr {
        case or(Expr, Expr)
        case and(Expr, Expr)
        case not(Expr)
        case proximity(String, String, distance: Int, ordered: Bool)
        case phrase(String)
        case field(name: String, value: String)
        case term(String)
    }

    private struct QueryParser {
        let tokens: [Token]
        var index = 0

        mutating func parseExpression() -> Expr? {
            parseOr()
        }

        private mutating func parseOr() -> Expr? {
            guard var left = parseAnd() else { return nil }
            while peek() == .orOp {
                advance()
                guard let right = parseAnd() else { break }
                left = .or(left, right)
            }
            return left
        }

        private mutating func parseAnd() -> Expr? {
            guard var left = parseUnary() else { return nil }
            while let next = peek() {
                if next == .andOp {
                    advance()
                    guard let right = parseUnary() else { break }
                    left = .and(left, right)
                } else if next != .orOp, next != .rightParen {
                    guard let right = parseUnary() else { break }
                    left = .and(left, right)
                } else {
                    break
                }
            }
            return left
        }

        private mutating func parseUnary() -> Expr? {
            if peek() == .notOp {
                advance()
                guard let operand = parseUnary() else { return nil }
                return .not(operand)
            }
            return parseProximity()
        }

        /// M12 fix: Binding proximity tighter than implicit AND so `a b NEAR/1 c` parses as `a AND (b NEAR/1 c)`.
        private mutating func parseProximity() -> Expr? {
            guard var left = parsePrimary() else { return nil }
            while case .proximity(let dist, let ordered) = peek(),
                  case .term(let leftTerm) = left {
                advance()
                if let rightExpr = parsePrimary(), case .term(let rightTerm) = rightExpr {
                    left = .proximity(leftTerm, rightTerm, distance: dist, ordered: ordered)
                } else {
                    break
                }
            }
            return left
        }

        private mutating func parsePrimary() -> Expr? {
            guard let token = peek() else { return nil }
            switch token {
            case .leftParen:
                advance()
                let inner = parseExpression()
                if peek() == .rightParen { advance() }
                return inner
            case .phrase(let text):
                advance()
                return .phrase(text)
            case .field(let name, let value):
                advance()
                return .field(name: name, value: value)
            case .word(let word):
                advance()
                return .term(word)
            default:
                advance()
                return parsePrimary()
            }
        }

        private func peek() -> Token? {
            index < tokens.count ? tokens[index] : nil
        }

        private mutating func advance() {
            if index < tokens.count { index += 1 }
        }
    }

    // MARK: - Evaluator

    private struct DocumentSearchContext {
        let document: DocumentItem
        let searchableLower: String
        let titleLower: String
        let words: [String]

        init(document: DocumentItem) {
            self.document = document
            self.titleLower = document.fileName.lowercased()
            self.searchableLower = "\(document.fileName) \(document.extractedText)".lowercased()
            self.words = self.searchableLower
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
        }
    }

    private static func evaluate(_ expr: Expr, against ctx: DocumentSearchContext) -> Bool {
        switch expr {
        case .or(let lhs, let rhs):
            return evaluate(lhs, against: ctx) || evaluate(rhs, against: ctx)
        case .and(let lhs, let rhs):
            return evaluate(lhs, against: ctx) && evaluate(rhs, against: ctx)
        case .not(let inner):
            return !evaluate(inner, against: ctx)
        case .phrase(let phrase):
            return ctx.searchableLower.contains(phrase)
        case .field(let name, let value):
            switch name {
            case "type":
                return ctx.document.format.badgeLabel.lowercased() == value
                    || ctx.document.format.rawValue.lowercased().contains(value)
                    || ctx.document.fileName.lowercased().hasSuffix(".\(value)")
            case "title":
                return wildcardMatch(pattern: value, inText: ctx.titleLower)
            case "tag":
                return ctx.document.tags.contains { wildcardMatch(pattern: value, inSingleWord: $0) }
            default:
                return false
            }
        case .term(let pattern):
            if pattern.contains("*") || pattern.contains("?") || pattern.contains("#") {
                return ctx.words.contains { wildcardMatch(pattern: pattern, inSingleWord: $0) }
            }
            return ctx.searchableLower.contains(pattern)
        case .proximity(let left, let right, let distance, let ordered):
            let leftPositions = ctx.words.enumerated().compactMap { wildcardMatch(pattern: left, inSingleWord: $0.element) ? $0.offset : nil }
            let rightPositions = ctx.words.enumerated().compactMap { wildcardMatch(pattern: right, inSingleWord: $0.element) ? $0.offset : nil }
            for lPos in leftPositions {
                for rPos in rightPositions {
                    if lPos == rPos { continue } // M12 fix: W/0 / NEAR/0 must not match the same word token
                    let intervening = abs(rPos - lPos) - 1
                    if ordered {
                        if rPos > lPos, intervening <= distance { return true }
                    } else {
                        if intervening <= distance { return true }
                    }
                }
            }
            return false
        }
    }

    private static func wildcardMatch(pattern: String, inText text: String) -> Bool {
        if pattern.contains("*") || pattern.contains("?") || pattern.contains("#") {
            let words = text.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
            return words.contains { wildcardMatch(pattern: pattern, inSingleWord: $0) }
        }
        return text.contains(pattern)
    }

    private static func wildcardMatch(pattern: String, inSingleWord word: String) -> Bool {
        guard pattern.contains("*") || pattern.contains("?") || pattern.contains("#") else {
            return word == pattern || word.contains(pattern)
        }
        var regexPattern = "^"
        for ch in pattern {
            switch ch {
            case "*": regexPattern += ".*"
            case "?", "#": regexPattern += "."
            default: regexPattern += NSRegularExpression.escapedPattern(for: String(ch))
            }
        }
        regexPattern += "$"
        return word.range(of: regexPattern, options: .regularExpression) != nil
    }

    private static func extractPositiveTerms(from expr: Expr) -> [String] {
        switch expr {
        case .or(let a, let b), .and(let a, let b):
            return extractPositiveTerms(from: a) + extractPositiveTerms(from: b)
        case .not:
            return []
        case .phrase(let p):
            return [p]
        case .term(let t):
            return [t.replacingOccurrences(of: "*", with: "").replacingOccurrences(of: "?", with: "")]
        case .proximity(let a, let b, _, _):
            return [a, b]
        case .field(_, let v):
            return [v]
        }
    }

    private static func defaultSnippet(for doc: DocumentItem) -> String {
        let singleLine = doc.extractedText
            .split { $0.isWhitespace || $0.isNewline }
            .joined(separator: " ")
        if singleLine.isEmpty {
            return "No extractable preview text available yet."
        }
        return String(singleLine.prefix(180)) + (singleLine.count > 180 ? "…" : "")
    }

    /// H9(a) fix: Uses caseInsensitive range directly on `singleLine` (never indexing `singleLine` with indices from `singleLine.lowercased()`, avoiding crashes on Unicode characters like Turkish `İ`).
    private static func buildSnippet(for doc: DocumentItem, matching terms: [String]) -> String {
        let singleLine = doc.extractedText
            .split { $0.isWhitespace || $0.isNewline }
            .joined(separator: " ")
        guard !singleLine.isEmpty else { return defaultSnippet(for: doc) }

        for term in terms where !term.isEmpty {
            if let range = singleLine.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) {
                let matchStart = singleLine.distance(from: singleLine.startIndex, to: range.lowerBound)
                let snippetStartOffset = max(0, matchStart - 50)
                let startIdx = singleLine.index(singleLine.startIndex, offsetBy: snippetStartOffset)
                let remaining = singleLine.distance(from: startIdx, to: singleLine.endIndex)
                let endIdx = singleLine.index(startIdx, offsetBy: min(190, remaining))
                let prefix = snippetStartOffset > 0 ? "…" : ""
                let suffix = endIdx < singleLine.endIndex ? "…" : ""
                return "\(prefix)\(singleLine[startIdx..<endIdx])\(suffix)"
            }
        }
        return defaultSnippet(for: doc)
    }
}
