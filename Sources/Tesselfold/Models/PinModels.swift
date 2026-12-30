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

    private let diskFileName = ".tesselfold-pins.json"

    public private(set) var pins: [DocumentPin] = []
    public private(set) var statusWarning: String?
    private var activeFolderURL: URL?
    private var nextRunningNumber: Int = 1

    public static let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        return formatter
    }()

    /// C1 fix: Never access WorkspaceManager.shared during init (avoids recursive singleton dispatch_once trap).
    private init() {}

    /// Generates unique ascending alphanumeric codes without colliding after Z99:
    /// A1..A99, B1..B99, ..., Z99, AA1..AA99, AB1...
    public func allocateNextCode() -> String {
        let zeroBased = max(0, nextRunningNumber - 1)
        let groupIndex = zeroBased / 99
        let numberPart = (zeroBased % 99) + 1
        let prefix = Self.alphabeticPrefix(for: groupIndex)
        nextRunningNumber += 1
        persist()
        return "\(prefix)\(numberPart)"
    }

    private static func alphabeticPrefix(for index: Int) -> String {
        var n = index
        var letters = ""
        repeat {
            let remainder = n % 26
            letters = String(UnicodeScalar(65 + remainder)!) + letters
            n = (n / 26) - 1
        } while n >= 0
        return letters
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
        let foundAtOffset = nsText.range(
            of: token,
            options: [],
            range: NSRange(location: safeOffset, length: max(0, nsText.length - safeOffset))
        )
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

    /// H8 fix: Loads strictly from the active workspace folder (never leaking pins across folders via global defaults),
    /// and preserves any corrupt pin file as a timestamped backup instead of overwriting it.
    public func reload(from folderURL: URL?) {
        activeFolderURL = folderURL
        statusWarning = nil

        guard let folderURL else {
            pins = []
            nextRunningNumber = 1
            return
        }

        let fileURL = folderURL.appendingPathComponent(diskFileName)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            pins = []
            nextRunningNumber = 1
            return
        }

        do {
            let data = try Data(contentsOf: fileURL)
            let payload = try JSONDecoder().decode(PinStoreDiskPayload.self, from: data)
            self.pins = payload.pins
            self.nextRunningNumber = max(1, payload.nextRunningNumber)
        } catch {
            // Preserve damaged pin file as a backup rather than silently erasing it
            let stamp = Int(Date().timeIntervalSince1970)
            let backupURL = folderURL.appendingPathComponent(".tesselfold-pins.corrupt.\(stamp).json")
            try? FileManager.default.copyItem(at: fileURL, to: backupURL)
            self.pins = []
            self.nextRunningNumber = 1
            self.statusWarning = "Existing pin file could not be read; a backup was saved to \(backupURL.lastPathComponent)."
        }
    }

    private func persist() {
        guard let folderURL = activeFolderURL else { return }
        let payload = PinStoreDiskPayload(nextRunningNumber: nextRunningNumber, pins: pins)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(payload) else { return }

        let fileURL = folderURL.appendingPathComponent(diskFileName)
        try? data.write(to: fileURL, options: .atomic)
    }
}
