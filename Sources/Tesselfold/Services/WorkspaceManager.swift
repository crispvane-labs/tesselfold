import AppKit
import Foundation
import Observation

@MainActor
@Observable
public final class WorkspaceManager {
    public static let shared = WorkspaceManager()

    public static let defaultFolderName = "Tesselfold_graph_view_in_document_data"

    private enum Keys {
        static let folderBookmark = "tesselfold.workspace.securityBookmark.v2"
        static let lastFolderDisplayPath = "tesselfold.workspace.displayPath.v2"
    }

    public private(set) var activeFolderURL: URL?
    public private(set) var documents: [DocumentItem] = []
    public private(set) var isScanning: Bool = false
    public private(set) var statusMessage: String = "Reading documents from ~/Documents/\(WorkspaceManager.defaultFolderName)."
    public private(set) var errorMessage: String?

    private var activeSecurityScopedURL: URL?
    private let defaults = UserDefaults.standard

    public var defaultDocumentsDirectoryURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents", isDirectory: true)
    }

    public var defaultFolderURL: URL {
        defaultDocumentsDirectoryURL.appendingPathComponent(Self.defaultFolderName, isDirectory: true)
    }

    public var activeFolderDisplayPath: String {
        if let active = activeFolderURL {
            return active.path
        }
        if let saved = defaults.string(forKey: Keys.lastFolderDisplayPath) {
            return saved
        }
        return "~/Documents/\(Self.defaultFolderName)"
    }

    private init() {
        restoreOrAutoInitializeFolder()
    }

    /// Restores a previously bookmarked folder, or auto-creates ~/Documents/Tesselfold_graph_view_in_document_data if accessible.
    public func restoreOrAutoInitializeFolder() {
        if let bookmarkData = defaults.data(forKey: Keys.folderBookmark) {
            var isStale = false
            do {
                let resolvedURL = try URL(
                    resolvingBookmarkData: bookmarkData,
                    options: [.withSecurityScope],
                    relativeTo: nil,
                    bookmarkDataIsStale: &isStale
                )
                if !FileManager.default.fileExists(atPath: resolvedURL.path) {
                    try? FileManager.default.createDirectory(at: resolvedURL, withIntermediateDirectories: true)
                }
                if isStale {
                    try saveSecurityBookmark(for: resolvedURL)
                }
                activateFolder(resolvedURL)
                return
            } catch {
                errorMessage = "Folder permission expired. Click Change Folder to re-select ~/Documents/\(Self.defaultFolderName)."
            }
        }

        // Attempt direct auto-creation of ~/Documents/Tesselfold_graph_view_in_document_data
        let target = defaultFolderURL
        do {
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            _ = try FileManager.default.contentsOfDirectory(at: target, includingPropertiesForKeys: nil)
            activateFolder(target)
        } catch {
            // App Sandbox requires a one-time user folder selection grant via Change Folder
            statusMessage = "Click Change Folder to grant access to ~/Documents/\(Self.defaultFolderName) (it will be created automatically if it does not exist)."
        }
    }

    /// "Change Folder" button action: lets user pick Documents (auto-creating Tesselfold_graph_view_in_document_data inside it)
    /// or choose any custom folder to read all documents from.
    public func changeFolder() {
        let panel = NSOpenPanel()
        panel.title = "Change Folder"
        panel.message = "Select Documents (to auto-create and read \(Self.defaultFolderName)) or choose any folder to read documents from."
        panel.prompt = "Select Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = activeFolderURL ?? defaultDocumentsDirectoryURL

        if panel.runModal() == .OK, let selectedURL = panel.url {
            var resolvedTarget = selectedURL

            // If user selected ~/Documents directly, auto-create and use Tesselfold_graph_view_in_document_data inside it
            if selectedURL.standardizedFileURL.lastPathComponent == "Documents" {
                let nested = selectedURL.appendingPathComponent(Self.defaultFolderName, isDirectory: true)
                let didStart = selectedURL.startAccessingSecurityScopedResource()
                do {
                    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
                    resolvedTarget = nested
                } catch {
                    resolvedTarget = selectedURL
                }
                if didStart { selectedURL.stopAccessingSecurityScopedResource() }
            }

            do {
                try saveSecurityBookmark(for: resolvedTarget)
                activateFolder(resolvedTarget)
                errorMessage = nil
            } catch {
                // Fallback: bookmark parent selectedURL if nested bookmark wasn't permitted directly
                do {
                    try saveSecurityBookmark(for: selectedURL)
                    activateFolder(resolvedTarget, securityScopeRoot: selectedURL)
                    errorMessage = nil
                } catch {
                    errorMessage = "Could not authorize folder: \(error.localizedDescription)"
                }
            }
        }
    }

    /// Reads ALL file types inside the active folder (excluding hidden system/index dotfiles).
    public func refreshDocuments() {
        guard let root = activeFolderURL else {
            documents = []
            return
        }

        isScanning = true
        defer { isScanning = false }

        let fm = FileManager.default
        if !fm.fileExists(atPath: root.path) {
            try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        }

        guard let contents = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            documents = []
            errorMessage = "Unable to read files in \(root.lastPathComponent). Click Change Folder to authorize access."
            return
        }

        var parsed: [DocumentItem] = []
        for url in contents {
            let isPackage = ["pages", "rtfd", "key", "numbers"].contains(url.pathExtension.lowercased())
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir && !isPackage { continue }

            if let item = DocumentParser.parseDocument(at: url, workspaceRoot: root) {
                parsed.append(item)
            }
        }

        parsed.sort { $0.fileName.localizedCaseInsensitiveCompare($1.fileName) == .orderedAscending }
        documents = parsed
        statusMessage = "Reading \(parsed.count) file(s) from \(root.lastPathComponent)."
        errorMessage = nil
    }

    public func fileURL(for item: DocumentItem) -> URL? {
        activeFolderURL?.appendingPathComponent(item.relativePath)
    }

    private func activateFolder(_ url: URL, securityScopeRoot: URL? = nil) {
        if let previous = activeSecurityScopedURL {
            previous.stopAccessingSecurityScopedResource()
        }
        let scopeTarget = securityScopeRoot ?? url
        _ = scopeTarget.startAccessingSecurityScopedResource()
        activeSecurityScopedURL = scopeTarget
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
}
