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

    /// M3 fix: Cache parsed DocumentItems keyed by (path, fileSize, modifiedDate) so folder events only re-parse changed files.
    private struct FileCacheKey: Hashable {
        let path: String
        let size: Int64
        let modifiedTime: TimeInterval
    }
    private var parseCache: [FileCacheKey: DocumentItem] = [:]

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
                if !resolvedURL.path.contains("/Library/Containers/") {
                    // M10 fix: Keep security scope active while renewing stale bookmark and validating folder
                    guard resolvedURL.startAccessingSecurityScopedResource() else {
                        errorMessage = "Folder permission could not be activated. Click Change Folder to re-select \(Self.defaultFolderName)."
                        return
                    }

                    var targetURL = resolvedURL
                    if resolvedURL.standardizedFileURL == realUserDocumentsDirectoryURL.standardizedFileURL {
                        let nested = resolvedURL.appendingPathComponent(Self.defaultFolderName, isDirectory: true)
                        try? FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
                        targetURL = nested
                    } else if !FileManager.default.fileExists(atPath: resolvedURL.path) {
                        try? FileManager.default.createDirectory(at: resolvedURL, withIntermediateDirectories: true)
                    }

                    if isStale {
                        try? saveSecurityBookmark(for: resolvedURL)
                    }
                    activateAlreadyScopedFolder(targetURL, securityScopeRoot: resolvedURL)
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
            activateUnscopedFolder(realTarget)
        } catch {
            activeFolderURL = nil
            PinStore.shared.reload(from: nil)
            statusMessage = "Click Change Folder and select \(Self.defaultFolderName) (or Documents) to grant read access."
        }
    }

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
            guard selectedURL.startAccessingSecurityScopedResource() else {
                errorMessage = "macOS did not grant access to the selected folder."
                return
            }

            var resolvedTarget = selectedURL
            // M10 fix: Only auto-create nested folder when the user selected the REAL ~/Documents directory
            if selectedURL.standardizedFileURL == realUserDocumentsDirectoryURL.standardizedFileURL {
                let nested = selectedURL.appendingPathComponent(Self.defaultFolderName, isDirectory: true)
                do {
                    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
                    resolvedTarget = nested
                } catch {
                    resolvedTarget = selectedURL
                }
            }

            do {
                try saveSecurityBookmark(for: selectedURL)
                parseCache.removeAll()
                activateAlreadyScopedFolder(resolvedTarget, securityScopeRoot: selectedURL)
                errorMessage = nil
            } catch {
                selectedURL.stopAccessingSecurityScopedResource()
                errorMessage = "Could not authorize folder: \(error.localizedDescription)"
            }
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
        var liveCacheKeys = Set<FileCacheKey>()

        for url in contents {
            let resourceValues = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey, .isPackageKey])
            let isDir = resourceValues?.isDirectory ?? false
            let isPackage = (resourceValues?.isPackage ?? false)
                || ["pages", "rtfd", "key", "numbers"].contains(url.pathExtension.lowercased())
            if isDir && !isPackage { continue }

            let size = Int64(resourceValues?.fileSize ?? 0)
            let modTime = (resourceValues?.contentModificationDate ?? .distantPast).timeIntervalSince1970
            let cacheKey = FileCacheKey(path: url.standardizedFileURL.path, size: size, modifiedTime: modTime)
            liveCacheKeys.insert(cacheKey)

            if let cached = parseCache[cacheKey] {
                parsed.append(cached)
            } else if let item = DocumentParser.parseDocument(at: url, workspaceRoot: root) {
                parseCache[cacheKey] = item
                parsed.append(item)
            }
        }

        // Prune deleted/modified cache entries
        parseCache = parseCache.filter { liveCacheKeys.contains($0.key) }

        parsed.sort { $0.fileName.localizedCaseInsensitiveCompare($1.fileName) == .orderedAscending }
        documents = parsed
        statusMessage = "Live watching \(parsed.count) file(s) in \(root.lastPathComponent)."
        errorMessage = nil

        // H5 fix: Auto-reload clean (unedited) open document buffers when files update on disk
        DocumentBufferStore.shared.reloadCleanBuffers()
    }

    /// HIGH-3 fix: Strict resolved-path containment check ensuring fileURL(for:) can never escape activeFolderURL.
    public func fileURL(for item: DocumentItem) -> URL? {
        guard let root = activeFolderURL else { return nil }
        let components = item.relativePath.split(separator: "/")
        guard !components.contains("..") else { return nil }

        let rootResolved = root.resolvingSymlinksInPath().standardizedFileURL
        let candidate = rootResolved.appendingPathComponent(item.relativePath).resolvingSymlinksInPath().standardizedFileURL
        let rootPrefix = rootResolved.path.hasSuffix("/") ? rootResolved.path : (rootResolved.path + "/")
        guard candidate.path.hasPrefix(rootPrefix) else { return nil }
        return candidate
    }

    private func activateAlreadyScopedFolder(_ url: URL, securityScopeRoot: URL) {
        if let previous = activeSecurityScopedURL, previous != securityScopeRoot {
            previous.stopAccessingSecurityScopedResource()
        }
        activeSecurityScopedURL = securityScopeRoot
        finishFolderActivation(url)
    }

    private func activateUnscopedFolder(_ url: URL) {
        if let previous = activeSecurityScopedURL {
            previous.stopAccessingSecurityScopedResource()
            activeSecurityScopedURL = nil
        }
        finishFolderActivation(url)
    }

    private func finishFolderActivation(_ url: URL) {
        activeFolderURL = url
        defaults.set(url.path, forKey: Keys.lastFolderDisplayPath)

        refreshDocuments()
        // C1 fix: Pass folder URL directly so PinStore never calls back into WorkspaceManager.shared during init
        PinStore.shared.reload(from: url)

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
