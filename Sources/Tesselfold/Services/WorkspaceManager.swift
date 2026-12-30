import AppKit
import Foundation
import Observation
import UniformTypeIdentifiers

@MainActor
@Observable
public final class WorkspaceManager {
    public static let shared = WorkspaceManager()

    private enum Keys {
        static let folderBookmark = "tesselfold.workspace.securityBookmark.v1"
        static let lastFolderDisplayPath = "tesselfold.workspace.displayPath.v1"
    }

    public private(set) var activeFolderURL: URL?
    public private(set) var documents: [DocumentItem] = []
    public private(set) var isScanning: Bool = false
    public private(set) var statusMessage: String = "Select or confirm ~/Documents/Tesselfold to begin importing documents."
    public private(set) var errorMessage: String?

    private var activeSecurityScopedURL: URL?
    private let defaults = UserDefaults.standard

    public var defaultSuggestedFolderURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents", isDirectory: true)
        return docs.appendingPathComponent("Tesselfold", isDirectory: true)
    }

    public var activeFolderDisplayPath: String {
        activeFolderURL?.path ?? defaults.string(forKey: Keys.lastFolderDisplayPath) ?? "~/Documents/Tesselfold (Not Yet Authorized)"
    }

    private init() {
        restoreSavedFolderIfAvailable()
    }

    public func restoreSavedFolderIfAvailable() {
        guard let bookmarkData = defaults.data(forKey: Keys.folderBookmark) else {
            return
        }
        var isStale = false
        do {
            let resolvedURL = try URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            if isStale {
                try saveSecurityBookmark(for: resolvedURL)
            }
            activateFolder(resolvedURL)
        } catch {
            errorMessage = "Saved folder permission expired. Click Change Save Document Folder to re-authorize."
        }
    }

    /// Presents NSOpenPanel to authorize ~/Documents/Tesselfold or switch to any user-chosen folder.
    public func changeSaveDocumentFolder() {
        let panel = NSOpenPanel()
        panel.title = "Change Save Document Folder"
        panel.message = "Choose or create your Tesselfold save folder (recommended: Documents/Tesselfold)."
        panel.prompt = "Use This Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false

        if let current = activeFolderURL {
            panel.directoryURL = current
        } else {
            let docsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            panel.directoryURL = docsURL
        }

        if panel.runModal() == .OK, let selectedURL = panel.url {
            do {
                try saveSecurityBookmark(for: selectedURL)
                activateFolder(selectedURL)
                errorMessage = nil
                statusMessage = "Active save folder set to \(selectedURL.lastPathComponent)."
            } catch {
                errorMessage = "Could not save folder bookmark: \(error.localizedDescription)"
            }
        }
    }

    public func presentImportDocumentsPanel() {
        guard ensureFolderAuthorized() else { return }

        let panel = NSOpenPanel()
        panel.title = "Import Documents into Tesselfold"
        panel.message = "Select Microsoft Word (.docx), Apple Pages (.pages), exported Google Docs, Markdown (.md), TXT, RTF, HTML, or PDF files."
        panel.prompt = "Import"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [
            .plainText,
            .rtf,
            .rtfd,
            .html,
            .pdf,
            .data,
            UTType(filenameExtension: "md") ?? .plainText,
            UTType(filenameExtension: "docx") ?? .data,
            UTType(filenameExtension: "pages") ?? .package
        ]

        if panel.runModal() == .OK {
            importDocuments(from: panel.urls)
        }
    }

    /// Non-destructively copies dropped or selected files into the active save folder without overwriting existing files.
    public func importDocuments(from sourceURLs: [URL]) {
        guard !sourceURLs.isEmpty else { return }
        guard ensureFolderAuthorized(), let destinationRoot = activeFolderURL else { return }

        var importedCount = 0
        var skippedCount = 0

        for sourceURL in sourceURLs {
            let needsStop = sourceURL.startAccessingSecurityScopedResource()
            defer {
                if needsStop { sourceURL.stopAccessingSecurityScopedResource() }
            }

            // If file is already inside the active save folder, just re-index it without duplicating
            if sourceURL.standardizedFileURL.deletingLastPathComponent() == destinationRoot.standardizedFileURL {
                importedCount += 1
                continue
            }

            let destinationURL = uniqueDestinationURL(for: sourceURL.lastPathComponent, in: destinationRoot)
            do {
                try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
                importedCount += 1
            } catch {
                skippedCount += 1
            }
        }

        refreshDocuments()
        if skippedCount > 0 {
            statusMessage = "Imported \(importedCount) document(s) (\(skippedCount) skipped)."
        } else {
            statusMessage = "Imported \(importedCount) document(s) into \(destinationRoot.lastPathComponent)."
        }
    }

    public func createNewMarkdownNote(named rawTitle: String) {
        guard ensureFolderAuthorized(), let destinationRoot = activeFolderURL else { return }

        let cleaned = rawTitle
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let baseName = cleaned.isEmpty ? "Untitled Note" : cleaned
        let fileName = baseName.lowercased().hasSuffix(".md") ? baseName : "\(baseName).md"
        let destinationURL = uniqueDestinationURL(for: fileName, in: destinationRoot)

        let starterContent = """
        # \(baseName)

        Created in Tesselfold. Link other documents using [[Document Name]] or tag topics with #research.
        """
        do {
            try starterContent.write(to: destinationURL, atomically: true, encoding: .utf8)
            refreshDocuments()
            statusMessage = "Created \(destinationURL.lastPathComponent)."
            errorMessage = nil
        } catch {
            errorMessage = "Could not create note: \(error.localizedDescription)"
        }
    }

    public func refreshDocuments() {
        guard let root = activeFolderURL else {
            documents = []
            return
        }

        isScanning = true
        defer { isScanning = false }

        let fm = FileManager.default
        guard let contents = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            documents = []
            errorMessage = "Unable to read files in the active save folder."
            return
        }

        var parsed: [DocumentItem] = []
        for url in contents {
            // Skip dotfiles and regular subdirectories (except .pages / .rtfd document packages)
            let isPackage = ["pages", "rtfd"].contains(url.pathExtension.lowercased())
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir && !isPackage { continue }

            if let item = DocumentParser.parseDocument(at: url, workspaceRoot: root) {
                parsed.append(item)
            }
        }

        parsed.sort { $0.modifiedDate > $1.modifiedDate }
        documents = parsed
        statusMessage = "\(parsed.count) document(s) indexed in \(root.lastPathComponent)."
        errorMessage = nil
    }

    public func revealSaveFolderInFinder() {
        guard let url = activeFolderURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    public func fileURL(for item: DocumentItem) -> URL? {
        activeFolderURL?.appendingPathComponent(item.relativePath)
    }

    private func ensureFolderAuthorized() -> Bool {
        if activeFolderURL != nil { return true }
        changeSaveDocumentFolder()
        return activeFolderURL != nil
    }

    private func activateFolder(_ url: URL) {
        if let previous = activeSecurityScopedURL {
            previous.stopAccessingSecurityScopedResource()
        }
        _ = url.startAccessingSecurityScopedResource()
        activeSecurityScopedURL = url
        activeFolderURL = url
        defaults.set(url.path, forKey: Keys.lastFolderDisplayPath)
        refreshDocuments()
    }

    private func saveSecurityBookmark(for url: URL) throws {
        let data = try url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        defaults.set(data, forKey: Keys.folderBookmark)
    }

    private func uniqueDestinationURL(for fileName: String, in directory: URL) -> URL {
        let fm = FileManager.default
        var candidate = directory.appendingPathComponent(fileName)
        guard fm.fileExists(atPath: candidate.path) else { return candidate }

        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        var counter = 2
        while fm.fileExists(atPath: candidate.path) {
            let newName = ext.isEmpty ? "\(base) (\(counter))" : "\(base) (\(counter)).\(ext)"
            candidate = directory.appendingPathComponent(newName)
            counter += 1
        }
        return candidate
    }
}
