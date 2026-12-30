import AppKit
import Foundation
import Observation

/// Shared live document buffer so multiple windows ("New Window") and split panes ("Split")
/// of the same Document A stay instantaneously synchronized on every keystroke.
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
        didSet {
            if text != savedTextSnapshot {
                isDirty = true
            }
        }
    }

    public var companionNotesText: String {
        didSet {
            if companionNotesText != savedNotesSnapshot {
                isDirty = true
            }
        }
    }

    public private(set) var isDirty: Bool = false
    public private(set) var statusMessage: String = "Synced across all open views."

    private var savedTextSnapshot: String
    private var savedNotesSnapshot: String

    public init(item: DocumentItem, fileURL: URL) {
        self.documentID = item.id
        self.fileURL = fileURL
        self.fileName = item.fileName
        self.format = item.format

        let directEditable = (item.format == .markdown || item.format == .plainText)
        self.isReadOnlyOriginalWithSidecar = !directEditable

        if directEditable {
            let loaded = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? item.extractedText
            self.text = loaded
            self.savedTextSnapshot = loaded
            self.sidecarNotesURL = nil
            self.companionNotesText = ""
            self.savedNotesSnapshot = ""
        } else {
            let extracted = item.extractedText.isEmpty
                ? "(No extractable plain text found in \(item.fileName). Use Companion Notes below to add annotations and [[wiki-links]].)"
                : item.extractedText
            self.text = extracted
            self.savedTextSnapshot = extracted

            let sidecar = fileURL
                .deletingLastPathComponent()
                .appendingPathComponent("\(item.titleWithoutExtension).notes.md")
            self.sidecarNotesURL = sidecar
            let existingNotes = (try? String(contentsOf: sidecar, encoding: .utf8))
                ?? "# Companion Notes for \(item.fileName)\n\nAdd annotations, #tags, and [[Document Links]] here without altering the original \(item.format.badgeLabel) file.\n"
            self.companionNotesText = existingNotes
            self.savedNotesSnapshot = existingNotes
        }
    }

    public func save() {
        do {
            if isReadOnlyOriginalWithSidecar {
                if let sidecarURL = sidecarNotesURL {
                    try companionNotesText.write(to: sidecarURL, atomically: true, encoding: .utf8)
                    savedNotesSnapshot = companionNotesText
                    isDirty = false
                    statusMessage = "Saved companion notes to \(sidecarURL.lastPathComponent)."
                    WorkspaceManager.shared.refreshDocuments()
                }
            } else {
                try text.write(to: fileURL, atomically: true, encoding: .utf8)
                savedTextSnapshot = text
                isDirty = false
                statusMessage = "Saved \(fileName) at \(Self.timeFormatter.string(from: Date()))."
                WorkspaceManager.shared.refreshDocuments()
            }
        } catch {
            statusMessage = "Save failed: \(error.localizedDescription)"
        }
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

    private var buffers: [String: DocumentBuffer] = [:]

    private init() {}

    public func buffer(for item: DocumentItem, fileURL: URL) -> DocumentBuffer {
        if let existing = buffers[item.id] {
            return existing
        }
        let created = DocumentBuffer(item: item, fileURL: fileURL)
        buffers[item.id] = created
        return created
    }

    public func removeBuffer(for documentID: String) {
        buffers.removeValue(forKey: documentID)
    }
}
