import Foundation
import Observation

public struct DocumentPin: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let code: String
    public let documentID: String
    public let documentFileName: String
    public var characterOffset: Int
    public var wordsBefore: String
    public var wordsAfter: String
    public var comment: String
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        code: String,
        documentID: String,
        documentFileName: String,
        characterOffset: Int,
        wordsBefore: String,
        wordsAfter: String,
        comment: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.code = code
        self.documentID = documentID
        self.documentFileName = documentFileName
        self.characterOffset = characterOffset
        self.wordsBefore = wordsBefore
        self.wordsAfter = wordsAfter
        self.comment = comment
        self.createdAt = createdAt
    }

    public static func token(for code: String) -> String {
        "⟪PIN:\(code)⟫"
    }
}

private struct PinStoreDiskPayload: Codable {
    var nextRunningNumber: Int
    var pins: [DocumentPin]
}

@MainActor
@Observable
public final class PinStore {
    public static let shared = PinStore()

    private let defaultsKey = "tesselfold.pins.store.v1"
    private let diskFileName = ".tesselfold-pins.json"
    private let defaults = UserDefaults.standard

    public private(set) var pins: [DocumentPin] = []
    private var nextRunningNumber: Int = 1

    public static let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        return formatter
    }()

    private init() {
        load()
    }

    /// Generates running ascending alphanumeric codes: A1, A2, ..., A99, B1, B2, ...
    public func allocateNextCode() -> String {
        let zeroBased = max(0, nextRunningNumber - 1)
        let letterIndex = (zeroBased / 99) % 26
        let numberPart = (zeroBased % 99) + 1
        let letter = String(UnicodeScalar(65 + letterIndex)!)
        nextRunningNumber += 1
        persist()
        return "\(letter)\(numberPart)"
    }

    public func addPin(
        code: String,
        documentID: String,
        documentFileName: String,
        rawText: String,
        tokenUTF16Offset: Int
    ) -> DocumentPin {
        let (before, after) = Self.extractContextWords(in: rawText, aroundTokenOffset: tokenUTF16Offset, code: code)
        let pin = DocumentPin(
            code: code,
            documentID: documentID,
            documentFileName: documentFileName,
            characterOffset: tokenUTF16Offset,
            wordsBefore: before,
            wordsAfter: after,
            comment: "",
            createdAt: Date()
        )
        pins.append(pin)
        persist()
        return pin
    }

    public func updateComment(_ newComment: String, for pinID: UUID) {
        guard let idx = pins.firstIndex(where: { $0.id == pinID }) else { return }
        pins[idx].comment = newComment
        persist()
    }

    public func deletePin(id: UUID) {
        pins.removeAll { $0.id == id }
        persist()
    }

    /// Refreshes surrounding 3-word context and character offset for all pins in a document as text is edited.
    public func refreshContext(for documentID: String, rawText: String) {
        let nsText = rawText as NSString
        var changed = false

        for idx in pins.indices where pins[idx].documentID == documentID {
            let token = DocumentPin.token(for: pins[idx].code)
            let range = nsText.range(of: token)
            if range.location != NSNotFound {
                let (before, after) = Self.extractContextWords(
                    in: rawText,
                    aroundTokenOffset: range.location,
                    code: pins[idx].code
                )
                if pins[idx].characterOffset != range.location
                    || pins[idx].wordsBefore != before
                    || pins[idx].wordsAfter != after {
                    pins[idx].characterOffset = range.location
                    pins[idx].wordsBefore = before
                    pins[idx].wordsAfter = after
                    changed = true
                }
            }
        }

        if changed {
            persist()
        }
    }

    /// Extracts up to 3 words immediately before and up to 3 words immediately after the pin marker.
    public static func extractContextWords(
        in rawText: String,
        aroundTokenOffset offset: Int,
        code: String
    ) -> (before: String, after: String) {
        let nsText = rawText as NSString
        let safeOffset = min(max(0, offset), nsText.length)
        let token = DocumentPin.token(for: code)

        let beforeSlice = nsText.substring(to: safeOffset)
        let afterStart: Int
        let foundAtOffset = nsText.range(of: token, options: [], range: NSRange(location: safeOffset, length: max(0, nsText.length - safeOffset)))
        if foundAtOffset.location == safeOffset {
            afterStart = min(nsText.length, safeOffset + foundAtOffset.length)
        } else {
            afterStart = safeOffset
        }
        let afterSlice = nsText.substring(from: afterStart)

        let cleanedBefore = stripPinTokens(beforeSlice)
        let cleanedAfter = stripPinTokens(afterSlice)

        let beforeWords = cleanedBefore
            .split { $0.isWhitespace || $0.isNewline }
            .suffix(3)
            .map(String.init)
            .joined(separator: " ")

        let afterWords = cleanedAfter
            .split { $0.isWhitespace || $0.isNewline }
            .prefix(3)
            .map(String.init)
            .joined(separator: " ")

        return (beforeWords, afterWords)
    }

    public static func stripPinTokens(_ text: String) -> String {
        text.replacingOccurrences(of: #"⟪PIN:[A-Z0-9]+⟫"#, with: " ", options: .regularExpression)
    }

    public func reloadFromWorkspaceFolder() {
        load()
    }

    private func load() {
        if let folder = WorkspaceManager.shared.activeFolderURL {
            let fileURL = folder.appendingPathComponent(diskFileName)
            if let data = try? Data(contentsOf: fileURL),
               let payload = try? JSONDecoder().decode(PinStoreDiskPayload.self, from: data) {
                self.pins = payload.pins
                self.nextRunningNumber = max(1, payload.nextRunningNumber)
                return
            }
        }

        if let data = defaults.data(forKey: defaultsKey),
           let payload = try? JSONDecoder().decode(PinStoreDiskPayload.self, from: data) {
            self.pins = payload.pins
            self.nextRunningNumber = max(1, payload.nextRunningNumber)
        }
    }

    private func persist() {
        let payload = PinStoreDiskPayload(nextRunningNumber: nextRunningNumber, pins: pins)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(payload) else { return }

        defaults.set(data, forKey: defaultsKey)
        if let folder = WorkspaceManager.shared.activeFolderURL {
            let fileURL = folder.appendingPathComponent(diskFileName)
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
