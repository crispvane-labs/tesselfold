import AppKit
import Darwin
import Foundation
import Observation

@MainActor
@Observable
public final class WorkspaceManager {
    public static let shared = WorkspaceManager()

    public static let defaultFolderName = "Tesselfold_graph_view_in_document_data"

    private enum Keys {
        static let folderBookmark = "tesselfold.workspace.securityBookmark.v3"
        static let lastFolderDisplayPath = "tesselfold.workspace.displayPath.v3"
    }

    public private(set) var activeFolderURL: URL?
    public private(set) var documents: [DocumentItem] = []
    public private(set) var isScanning: Bool = false
    public private(set) var statusMessage: String = "Select ~/Documents/\(WorkspaceManager.defaultFolderName) to start live folder syncing."
    public private(set) var errorMessage: String?

    private var activeSecurityScopedURL: URL?
    private let defaults = UserDefaults.standard
    private let folderWatcher = LiveFolderWatcher()

    /// Resolves the REAL user home directory (never the App Sandbox ~/Library/Containers/.../Data redirect).
    public var realUserHomeDirectoryURL: URL {
        if let pw = getpwuid(getuid()), let homeDir = pw.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: homeDir), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    public var realUserDocumentsDirectoryURL: URL {
        realUserHomeDirectoryURL.appendingPathComponent("Documents", isDirectory: true)
    }

    public var defaultFolderURL: URL {
        realUserDocumentsDirectoryURL.appendingPathComponent(Self.defaultFolderName, isDirectory: true)
    }

    public var activeFolderDisplayPath: String {
        if let active = activeFolderURL {
            return active.path
        }
        if let saved = defaults.string(forKey: Keys.lastFolderDisplayPath),
           !saved.contains("/Library/Containers/") {
            return saved
        }
        return defaultFolderURL.path
    }

    private init() {
        restoreOrAutoInitializeFolder()
    }

    /// Restores a previously bookmarked real folder, or auto-creates ~/Documents/Tesselfold_graph_view_in_document_data if accessible.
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
                // Ignore any legacy sandbox-container path so we always target the user's real folder
                if !resolvedURL.path.contains("/Library/Containers/") {
                    let didStart = resolvedURL.startAccessingSecurityScopedResource()
                    var targetURL = resolvedURL
                    if resolvedURL.standardizedFileURL.lastPathComponent == "Documents" {
                        let nested = resolvedURL.appendingPathComponent(Self.defaultFolderName, isDirectory: true)
                        try? FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
                        targetURL = nested
                    } else if !FileManager.default.fileExists(atPath: resolvedURL.path) {
                        try? FileManager.default.createDirectory(at: resolvedURL, withIntermediateDirectories: true)
                    }
                    if didStart { resolvedURL.stopAccessingSecurityScopedResource() }

                    if isStale {
                        try? saveSecurityBookmark(for: resolvedURL)
                    }
                    activateFolder(targetURL, securityScopeRoot: resolvedURL)
                    return
                }
            } catch {
                errorMessage = "Saved folder permission expired. Click Change Folder to re-select \(Self.defaultFolderName)."
            }
        }

        // Attempt direct access to the REAL ~/Documents/Tesselfold_graph_view_in_document_data
        let realTarget = defaultFolderURL
        do {
            try FileManager.default.createDirectory(at: realTarget, withIntermediateDirectories: true)
            _ = try FileManager.default.contentsOfDirectory(at: realTarget, includingPropertiesForKeys: nil)
            activateFolder(realTarget)
        } catch {
            // App Sandbox requires a one-time user folder selection grant via Change Folder
            activeFolderURL = nil
            statusMessage = "Click Change Folder and select \(Self.defaultFolderName) (or Documents) to grant read access."
        }
    }

    /// "Change Folder" button action: pre-navigates directly to the real ~/Documents/Tesselfold_graph_view_in_document_data
    /// (or real ~/Documents), auto-creates Tesselfold_graph_view_in_document_data if Documents is selected,
    /// saves the security-scoped bookmark, and starts the real-time live folder watcher.
    public func changeFolder() {
        let panel = NSOpenPanel()
        panel.title = "Change Folder"
        panel.message = "Select \(Self.defaultFolderName) (or select Documents to auto-create and read \(Self.defaultFolderName)), or choose any folder."
        panel.prompt = "Select Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false

        if let current = activeFolderURL {
            panel.directoryURL = current
        } else if FileManager.default.fileExists(atPath: defaultFolderURL.path) {
            panel.directoryURL = defaultFolderURL
        } else {
            panel.directoryURL = realUserDocumentsDirectoryURL
        }

        if panel.runModal() == .OK, let selectedURL = panel.url {
            var resolvedTarget = selectedURL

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
                try saveSecurityBookmark(for: selectedURL)
                activateFolder(resolvedTarget, securityScopeRoot: selectedURL)
                errorMessage = nil
            } catch {
                errorMessage = "Could not authorize folder: \(error.localizedDescription)"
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
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey, .isPackageKey],
            options: [.skipsHiddenFiles]
        ) else {
            documents = []
            errorMessage = "Unable to read files in \(root.lastPathComponent). Click Change Folder to authorize access."
            return
        }

        var parsed: [DocumentItem] = []
        for url in contents {
            let resourceValues = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            let isDir = resourceValues?.isDirectory ?? false
            let isPackage = (resourceValues?.isPackage ?? false)
                || ["pages", "rtfd", "key", "numbers"].contains(url.pathExtension.lowercased())
            if isDir && !isPackage { continue }

            if let item = DocumentParser.parseDocument(at: url, workspaceRoot: root) {
                parsed.append(item)
            }
        }

        parsed.sort { $0.fileName.localizedCaseInsensitiveCompare($1.fileName) == .orderedAscending }
        documents = parsed
        statusMessage = "Live watching \(parsed.count) file(s) in \(root.lastPathComponent)."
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
        PinStore.shared.reloadFromWorkspaceFolder()

        // Start real-time FSEvents + kqueue live folder watcher so sidebar updates the second any file is added/changed
        folderWatcher.startWatching(url: url) { [weak self] in
            self?.refreshDocuments()
        }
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
