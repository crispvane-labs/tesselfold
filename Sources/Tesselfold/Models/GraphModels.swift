import CoreGraphics
import Foundation

public enum GraphViewMode: String, CaseIterable, Identifiable, Sendable {
    case global = "Global Graph"
    case local = "Local Graph"
    case intraNoteLCC = "Intra-Note LCC (A–Z)"
    case interNotesLCC = "Inter-Notes LCC (A–Z)"

    public var id: String { rawValue }

    public var isLCCKeywordMode: Bool {
        self == .intraNoteLCC || self == .interNotesLCC
    }
}

public enum GraphNodeKind: String, Codable, Sendable {
    case document
    case tag
    case unresolvedGhost
    case keyword
}

public enum GraphEdgeKind: String, Codable, Sendable {
    case wikiLink
    case manualLink
    case tagLink
    case semanticKeyword
}

public struct GraphNode: Identifiable, Sendable {
    public let id: String
    public var label: String
    public var kind: GraphNodeKind
    public var documentID: String?
    /// Number of instances this keyword/tag/reference appears (2+ scales font size upward).
    public var instanceCount: Int
    /// Optional Library of Congress Classification Main Class letter ("A"–"Z") used in Feature 6.
    public var lccClassCode: String?
    public var position: CGPoint
    public var velocity: CGPoint
    public var isPinned: Bool
    public var degree: Int

    public init(
        id: String,
        label: String,
        kind: GraphNodeKind,
        documentID: String? = nil,
        instanceCount: Int = 1,
        lccClassCode: String? = nil,
        position: CGPoint = .zero,
        velocity: CGPoint = .zero,
        isPinned: Bool = false,
        degree: Int = 0
    ) {
        self.id = id
        self.label = label
        self.kind = kind
        self.documentID = documentID
        self.instanceCount = max(1, instanceCount)
        self.lccClassCode = lccClassCode
        self.position = position
        self.velocity = velocity
        self.isPinned = isPinned
        self.degree = degree
    }
}

public struct GraphEdge: Identifiable, Sendable {
    public let id: String
    public let sourceID: String
    public let targetID: String
    /// Normalized relationship strength in [0.1, 1.0]. Stronger relationship => shorter rest length.
    public var strength: Double
    public var kind: GraphEdgeKind

    public init(
        sourceID: String,
        targetID: String,
        strength: Double = 0.6,
        kind: GraphEdgeKind
    ) {
        self.id = "\(sourceID)->\(targetID)::\(kind.rawValue)"
        self.sourceID = sourceID
        self.targetID = targetID
        self.strength = min(max(strength, 0.1), 1.0)
        self.kind = kind
    }
}

public struct ManualLinkRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: String { "\(sourceDocumentID)<->\(targetDocumentID)" }
    public let sourceDocumentID: String
    public let targetDocumentID: String
    public let createdAt: Date

    public init(sourceDocumentID: String, targetDocumentID: String, createdAt: Date = Date()) {
        if sourceDocumentID <= targetDocumentID {
            self.sourceDocumentID = sourceDocumentID
            self.targetDocumentID = targetDocumentID
        } else {
            self.sourceDocumentID = targetDocumentID
            self.targetDocumentID = sourceDocumentID
        }
        self.createdAt = createdAt
    }
}

public struct WorkspaceIndexManifest: Codable, Sendable {
    public var manualLinks: [ManualLinkRecord] = []
    public init(manualLinks: [ManualLinkRecord] = []) {
        self.manualLinks = manualLinks
    }
}

/// Persists manual links between any two documents (including .docx, .pages, .pdf) inside
/// `<SaveFolder>/.tesselfold-index.json` without modifying original binary files.
@MainActor
public final class GraphSidecarStore {
    public static let shared = GraphSidecarStore()

    private let indexFileName = ".tesselfold-index.json"

    private init() {}

    public func loadManifest(in folderURL: URL?) -> WorkspaceIndexManifest {
        guard let folderURL else { return WorkspaceIndexManifest() }
        let fileURL = folderURL.appendingPathComponent(indexFileName)
        guard let data = try? Data(contentsOf: fileURL),
              let manifest = try? JSONDecoder().decode(WorkspaceIndexManifest.self, from: data) else {
            return WorkspaceIndexManifest()
        }
        return manifest
    }

    public func saveManifest(_ manifest: WorkspaceIndexManifest, in folderURL: URL?) {
        guard let folderURL else { return }
        let fileURL = folderURL.appendingPathComponent(indexFileName)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(manifest) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    public func addManualLink(sourceID: String, targetID: String, in folderURL: URL?) {
        guard sourceID != targetID, let folderURL else { return }
        var manifest = loadManifest(in: folderURL)
        let record = ManualLinkRecord(sourceDocumentID: sourceID, targetDocumentID: targetID)
        if !manifest.manualLinks.contains(where: { $0.id == record.id }) {
            manifest.manualLinks.append(record)
            saveManifest(manifest, in: folderURL)
        }
    }

    public func removeManualLink(id: String, in folderURL: URL?) {
        guard let folderURL else { return }
        var manifest = loadManifest(in: folderURL)
        manifest.manualLinks.removeAll { $0.id == id }
        saveManifest(manifest, in: folderURL)
    }
}
