import AppKit
import CryptoKit
import Foundation
import Observation

/// Shared live document buffer so multiple windows ("New Window") and split panes ("Split")
/// of the same Document A stay instantaneously synchronized on every keystroke.
/// Includes external-edit conflict detection, non-UTF-8 safety, and exact dirty-state tracking.
@MainActor
@Observable
public final class DocumentBuffer {
    public let documentID: String
    public let fileURL: URL
    public let fileName: String
    public let format: DocumentFormat
    public let isReadOnlyOriginalWithSidecar: Bool
    public let sidecarNotesURL: URL?

    public var text: String {
        didSet { recomputeDirtyState() }
    }

    public var companionNotesText: String {
        didSet { recomputeDirtyState() }
    }

    public private(set) var isDirty: Bool = false
    public private(set) var statusMessage: String = "Synced across all open views."

    private var savedTextSnapshot: String
    private var savedNotesSnapshot: String
    private var loadedDiskSHA256: String?

    public init(item: DocumentItem, fileURL: URL) {
        self.documentID = item.id
        self.fileURL = fileURL
        self.fileName = item.fileName
        self.format = item.format

        // H7 fix: Only allow direct editing when format is .markdown/.plainText AND the file is valid UTF-8.
        let isPlainFormat = (item.format == .markdown || item.format == .plainText)
        let rawData = isPlainFormat ? (try? Data(contentsOf: fileURL)) : nil
        let utf8Decoded: String? = rawData.flatMap { String(data: $0, encoding: .utf8) }
        let directEditable = isPlainFormat && (rawData == nil || utf8Decoded != nil)

        self.isReadOnlyOriginalWithSidecar = !directEditable

        if directEditable {
            let loaded = utf8Decoded ?? item.extractedText
            self.text = loaded
            self.savedTextSnapshot = loaded
            self.loadedDiskSHA256 = rawData.map(Self.sha256Hex)
            self.sidecarNotesURL = nil
            self.companionNotesText = ""
            self.savedNotesSnapshot = ""
        } else {
            let extracted = item.extractedText.isEmpty
                ? "(No extractable plain text found in \(item.fileName). Use Companion Notes below to add annotations and [[wiki-links]].)"
                : item.extractedText
            self.text = extracted
            self.savedTextSnapshot = extracted

            // Non-colliding sidecar path: <fileName>.notes.md (falls back to reading legacy <base>.notes.md if present)
            let parentDir = fileURL.deletingLastPathComponent()
            let preferredSidecar = parentDir.appendingPathComponent("\(item.fileName).notes.md")
            let legacySidecar = parentDir.appendingPathComponent("\(item.titleWithoutExtension).notes.md")
            let readSource = FileManager.default.fileExists(atPath: preferredSidecar.path)
                ? preferredSidecar
                : (FileManager.default.fileExists(atPath: legacySidecar.path) ? legacySidecar : preferredSidecar)

            self.sidecarNotesURL = preferredSidecar
            let sidecarData = try? Data(contentsOf: readSource)
            let existingNotes = sidecarData.flatMap { String(data: $0, encoding: .utf8) }
                ?? "# Companion Notes for \(item.fileName)\n\nAdd annotations, #tags, and [[Document Links]] here without altering the original \(item.format.badgeLabel) file.\n"
            self.companionNotesText = existingNotes
            self.savedNotesSnapshot = existingNotes
            self.loadedDiskSHA256 = sidecarData.map(Self.sha256Hex)
        }
    }

    private func recomputeDirtyState() {
        if isReadOnlyOriginalWithSidecar {
            isDirty = (companionNotesText != savedNotesSnapshot)
        } else {
            isDirty = (text != savedTextSnapshot)
        }
    }

    /// H5 fix: Checks for external modifications before saving; prompts on conflict instead of silently overwriting.
    @discardableResult
    public func save(forceOverwrite: Bool = false) -> Bool {
        let targetURL = isReadOnlyOriginalWithSidecar ? sidecarNotesURL : fileURL
        guard let targetURL else { return false }

        if !forceOverwrite, let expectedHash = loadedDiskSHA256,
           let currentDiskData = try? Data(contentsOf: targetURL) {
            let currentHash = Self.sha256Hex(currentDiskData)
            if currentHash != expectedHash {
                let alert = NSAlert()
                alert.messageText = "External Modification Detected"
                alert.informativeText = "\(targetURL.lastPathComponent) was modified by another app since you opened it. Overwrite with your Tesselfold edits?"
                alert.alertStyle = .warning
                alert.addButton(withTitle: "Overwrite")
                alert.addButton(withTitle: "Cancel")
                if alert.runModal() != .alertFirstButtonReturn {
                    statusMessage = "Save cancelled to protect external changes."
                    return false
                }
            }
        }

        do {
            if isReadOnlyOriginalWithSidecar {
                try companionNotesText.write(to: targetURL, atomically: true, encoding: .utf8)
                savedNotesSnapshot = companionNotesText
                loadedDiskSHA256 = Self.sha256Hex(Data(companionNotesText.utf8))
                isDirty = false
                statusMessage = "Saved companion notes to \(targetURL.lastPathComponent)."
                WorkspaceManager.shared.refreshDocuments()
            } else {
                try text.write(to: targetURL, atomically: true, encoding: .utf8)
                savedTextSnapshot = text
                loadedDiskSHA256 = Self.sha256Hex(Data(text.utf8))
                isDirty = false
                statusMessage = "Saved \(fileName) at \(Self.timeFormatter.string(from: Date()))."
                WorkspaceManager.shared.refreshDocuments()
            }
            return true
        } catch {
            statusMessage = "Save failed: \(error.localizedDescription)"
            return false
        }
    }

    /// H5 fix: Automatically reloads clean (unedited) buffers when the underlying file changes on disk.
    public func reloadFromDiskIfClean() {
        guard !isDirty else { return }
        let targetURL = isReadOnlyOriginalWithSidecar ? sidecarNotesURL : fileURL
        guard let targetURL, let diskData = try? Data(contentsOf: targetURL) else { return }
        let diskHash = Self.sha256Hex(diskData)
        guard diskHash != loadedDiskSHA256,
              let decoded = String(data: diskData, encoding: .utf8) else { return }

        if isReadOnlyOriginalWithSidecar {
            savedNotesSnapshot = decoded
            companionNotesText = decoded
        } else {
            savedTextSnapshot = decoded
            text = decoded
        }
        loadedDiskSHA256 = diskHash
        isDirty = false
        statusMessage = "Reloaded external changes from disk."
    }

    private static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .medium
        f.dateStyle = .none
        return f
    }()
}

@MainActor
public final class DocumentBufferStore {
    public static let shared = DocumentBufferStore()

    /// H6 fix: Keyed by canonical full file path so identically named files across different folders never collide.
    private var buffers: [String: DocumentBuffer] = [:]

    private init() {}

    public func buffer(for item: DocumentItem, fileURL: URL) -> DocumentBuffer {
        let key = fileURL.standardizedFileURL.path
        if let existing = buffers[key] {
            return existing
        }
        let created = DocumentBuffer(item: item, fileURL: fileURL)
        buffers[key] = created
        return created
    }

    public func reloadCleanBuffers() {
        for buffer in buffers.values {
            buffer.reloadFromDiskIfClean()
        }
    }

    public var hasAnyDirtyBuffers: Bool {
        buffers.values.contains { $0.isDirty }
    }

    public func removeBuffer(for fileURL: URL) {
        buffers.removeValue(forKey: fileURL.standardizedFileURL.path)
    }
}
