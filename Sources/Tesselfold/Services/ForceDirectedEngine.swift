import CoreGraphics
import Foundation
import Observation

public struct GraphFilterSettings: Equatable, Sendable {
    public var searchQuery: String = ""
    public var showTags: Bool = true
    public var showOrphans: Bool = true
    public var showUnresolvedGhosts: Bool = true
    public var localDepth: Int = 2
}

public struct GraphDisplaySettings: Equatable, Sendable {
    public var showArrows: Bool = true
    public var showLabels: Bool = true
    public var nodeSizeScale: Double = 1.0
    public var linkThickness: Double = 1.6
}

public struct GraphForceSettings: Equatable, Sendable {
    public var centerForce: Double = 0.045
    public var repelForce: Double = 4200.0
    public var linkForce: Double = 0.08
    public var baseLinkDistance: Double = 140.0
}

@MainActor
@Observable
public final class ForceDirectedEngine {
    public var nodes: [GraphNode] = []
    public var edges: [GraphEdge] = []

    public var filters = GraphFilterSettings()
    public var display = GraphDisplaySettings()
    public var forces = GraphForceSettings()

    public var mode: GraphViewMode = .global
    public var focusedDocumentID: String?

    private var simulationAlpha: Double = 1.0

    public init() {}

    /// Rebuilds the graph from WorkspaceManager documents + sidecar manual links, preserving existing node positions where possible.
    public func rebuildGraph(
        documents: [DocumentItem],
        manualLinks: [ManualLinkRecord],
        canvasCenter: CGPoint = CGPoint(x: 420, y: 300)
    ) {
        let oldPositions = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0.position) })
        let oldPinned = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0.isPinned) })

        // Filter documents with BooleanSearchEngine if search query is active
        let matchedDocs: [DocumentItem]
        if filters.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            matchedDocs = documents
        } else {
            matchedDocs = BooleanSearchEngine.filter(documents, query: filters.searchQuery).map(\.document)
        }

        // H9(b) fix: Use uniquingKeysWith so case-differing filenames on case-sensitive volumes never trap.
        let docsByID = Dictionary(matchedDocs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let docsByTitleLower = Dictionary(
            matchedDocs.map { ($0.titleWithoutExtension.lowercased(), $0) },
            uniquingKeysWith: { first, _ in first }
        )

        var nodeMap: [String: GraphNode] = [:]
        var edgeList: [GraphEdge] = []
        var seenEdges = Set<String>()

        // 1. Add Document Nodes
        for (idx, doc) in matchedDocs.enumerated() {
            let angle = (Double(idx) / Double(max(1, matchedDocs.count))) * 2.0 * .pi
            let radius = 140.0 + Double((idx % 3) * 35)
            let defaultPos = CGPoint(
                x: canvasCenter.x + cos(angle) * radius,
                y: canvasCenter.y + sin(angle) * radius
            )
            nodeMap[doc.id] = GraphNode(
                id: doc.id,
                label: doc.titleWithoutExtension,
                kind: .document,
                documentID: doc.id,
                instanceCount: max(1, doc.wikiLinks.count + doc.tags.count),
                position: oldPositions[doc.id] ?? defaultPos,
                isPinned: oldPinned[doc.id] ?? false
            )
        }

        // 2. Add Wiki-Link Edges & Optional Unresolved Ghost Nodes (counting repeated instances across documents)
        var ghostCounts: [String: Int] = [:]
        for doc in matchedDocs {
            for linkTarget in doc.wikiLinks {
                let targetLower = linkTarget.lowercased()
                if let resolvedDoc = docsByTitleLower[targetLower] {
                    // Self-link check: do not create a ghost node or self-edge when a doc links to itself
                    guard resolvedDoc.id != doc.id else { continue }
                    let edge = GraphEdge(sourceID: doc.id, targetID: resolvedDoc.id, strength: 0.78, kind: .wikiLink)
                    if seenEdges.insert(edge.id).inserted {
                        edgeList.append(edge)
                    }
                    // Count how often this linked concept is referenced across documents
                    if var targetNode = nodeMap[resolvedDoc.id] {
                        targetNode.instanceCount += 1
                        nodeMap[resolvedDoc.id] = targetNode
                    }
                } else if filters.showUnresolvedGhosts {
                    let ghostID = "ghost::\(targetLower)"
                    ghostCounts[ghostID, default: 0] += 1
                    if nodeMap[ghostID] == nil {
                        let angle = Double(ghostID.hashValue & 0xFF) / 255.0 * 2.0 * .pi
                        let defaultPos = CGPoint(
                            x: canvasCenter.x + cos(angle) * 210.0,
                            y: canvasCenter.y + sin(angle) * 210.0
                        )
                        nodeMap[ghostID] = GraphNode(
                            id: ghostID,
                            label: linkTarget,
                            kind: .unresolvedGhost,
                            instanceCount: ghostCounts[ghostID] ?? 1,
                            position: oldPositions[ghostID] ?? defaultPos,
                            isPinned: oldPinned[ghostID] ?? false
                        )
                    } else {
                        nodeMap[ghostID]?.instanceCount = ghostCounts[ghostID] ?? 1
                    }
                    let edge = GraphEdge(sourceID: doc.id, targetID: ghostID, strength: 0.45, kind: .wikiLink)
                    if seenEdges.insert(edge.id).inserted {
                        edgeList.append(edge)
                    }
                }
            }
        }

        // 3. Add Manual Sidecar Links (works for .docx, .pages, .pdf, .md, .txt)
        for link in manualLinks {
            guard docsByID[link.sourceDocumentID] != nil,
                  docsByID[link.targetDocumentID] != nil else { continue }
            let edge = GraphEdge(
                sourceID: link.sourceDocumentID,
                targetID: link.targetDocumentID,
                strength: 0.85,
                kind: .manualLink
            )
            if seenEdges.insert(edge.id).inserted {
                edgeList.append(edge)
            }
        }

        // 4. Add Tag Nodes & Tag Edges (tracking tag repetition count across documents)
        if filters.showTags {
            var tagCounts: [String: Int] = [:]
            for doc in matchedDocs {
                for tag in doc.tags {
                    let tagID = "tag::\(tag)"
                    tagCounts[tagID, default: 0] += 1
                    if nodeMap[tagID] == nil {
                        let angle = Double(abs(tag.hashValue) % 360) * .pi / 180.0
                        let defaultPos = CGPoint(
                            x: canvasCenter.x + cos(angle) * 185.0,
                            y: canvasCenter.y + sin(angle) * 185.0
                        )
                        nodeMap[tagID] = GraphNode(
                            id: tagID,
                            label: "#\(tag)",
                            kind: .tag,
                            instanceCount: tagCounts[tagID] ?? 1,
                            position: oldPositions[tagID] ?? defaultPos,
                            isPinned: oldPinned[tagID] ?? false
                        )
                    } else {
                        nodeMap[tagID]?.instanceCount = tagCounts[tagID] ?? 1
                    }
                    let edge = GraphEdge(sourceID: doc.id, targetID: tagID, strength: 0.55, kind: .tagLink)
                    if seenEdges.insert(edge.id).inserted {
                        edgeList.append(edge)
                    }
                }
            }
        }

        // 5. Compute degrees
        var degreeMap: [String: Int] = [:]
        for edge in edgeList {
            degreeMap[edge.sourceID, default: 0] += 1
            degreeMap[edge.targetID, default: 0] += 1
        }
        for id in nodeMap.keys {
            nodeMap[id]?.degree = degreeMap[id] ?? 0
        }

        // 6. Filter Orphans if disabled
        if !filters.showOrphans {
            nodeMap = nodeMap.filter { $0.value.degree > 0 || $0.key == focusedDocumentID }
            edgeList = edgeList.filter { nodeMap[$0.sourceID] != nil && nodeMap[$0.targetID] != nil }
        }

        // 7. Apply Local Graph BFS Depth Filter if mode == .local
        if mode == .local, let centerID = focusedDocumentID ?? matchedDocs.first?.id, nodeMap[centerID] != nil {
            let allowed = bfsNeighborhood(centerID: centerID, maxDepth: filters.localDepth, edges: edgeList)
            nodeMap = nodeMap.filter { allowed.contains($0.key) }
            edgeList = edgeList.filter { allowed.contains($0.sourceID) && allowed.contains($0.targetID) }
        }

        self.nodes = Array(nodeMap.values).sorted { $0.id < $1.id }
        self.edges = edgeList
        self.simulationAlpha = 1.0
    }

    /// Loads an AI-generated Library of Congress Classification (A–Z) Intra-Note or Inter-Notes keyword graph.
    /// Edge length is inversely proportional to relationship strength (stronger relationship = shorter line).
    public func loadLCCSnapshot(
        _ snapshot: LCCGraphSnapshot,
        allowedClasses: Set<LCCMainClass>,
        canvasCenter: CGPoint = CGPoint(x: 420, y: 300)
    ) {
        let oldPositions = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0.position) })
        let oldPinned = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0.isPinned) })

        let queryLower = filters.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let filteredKeywords = snapshot.keywords.filter { entry in
            let lcc = LCCMainClass.from(code: entry.lccClass)
            let classAllowed = allowedClasses.isEmpty || allowedClasses.contains(lcc)
            let queryAllowed = queryLower.isEmpty
                || entry.keyword.lowercased().contains(queryLower)
                || lcc.rawValue.lowercased() == queryLower
                || lcc.englishName.lowercased().contains(queryLower)
            return classAllowed && queryAllowed
        }

        var nodeMap: [String: GraphNode] = [:]
        for (idx, entry) in filteredKeywords.enumerated() {
            let nodeID = "kw::\(entry.keyword.lowercased())"
            let angle = (Double(idx) / Double(max(1, filteredKeywords.count))) * 2.0 * .pi
            let radius = 150.0 + Double((idx % 3) * 40)
            let defaultPos = CGPoint(
                x: canvasCenter.x + cos(angle) * radius,
                y: canvasCenter.y + sin(angle) * radius
            )
            nodeMap[nodeID] = GraphNode(
                id: nodeID,
                label: entry.keyword,
                kind: .keyword,
                documentID: entry.sourceDocumentIDs.first,
                instanceCount: entry.instanceCount,
                lccClassCode: entry.lccClass,
                position: oldPositions[nodeID] ?? defaultPos,
                isPinned: oldPinned[nodeID] ?? false
            )
        }

        var edgeList: [GraphEdge] = []
        var degreeMap: [String: Int] = [:]
        for rel in snapshot.edges {
            let sID = "kw::\(rel.sourceKeyword.lowercased())"
            let tID = "kw::\(rel.targetKeyword.lowercased())"
            guard nodeMap[sID] != nil, nodeMap[tID] != nil else { continue }
            let edge = GraphEdge(sourceID: sID, targetID: tID, strength: rel.strength, kind: .semanticKeyword)
            edgeList.append(edge)
            degreeMap[sID, default: 0] += 1
            degreeMap[tID, default: 0] += 1
        }

        for id in nodeMap.keys {
            nodeMap[id]?.degree = degreeMap[id] ?? 0
        }

        if !filters.showOrphans {
            nodeMap = nodeMap.filter { $0.value.degree > 0 }
            edgeList = edgeList.filter { nodeMap[$0.sourceID] != nil && nodeMap[$0.targetID] != nil }
        }

        self.nodes = Array(nodeMap.values).sorted { $0.id < $1.id }
        self.edges = edgeList
        self.simulationAlpha = 1.0
    }

    public func reheat() {
        simulationAlpha = 1.0
    }

    /// Advances one frame of the force-directed physics simulation (center, repel, weighted link distance).
    public func stepSimulation(canvasCenter: CGPoint) {
        guard !nodes.isEmpty, simulationAlpha > 0.005 else { return }

        let count = nodes.count
        var forcesX = [Double](repeating: 0, count: count)
        var forcesY = [Double](repeating: 0, count: count)
        let indexByID = Dictionary(uniqueKeysWithValues: nodes.enumerated().map { ($0.element.id, $0.offset) })

        // 1. Repulsion Force (Pairwise Coulomb repulsion)
        let repel = forces.repelForce
        for i in 0..<count {
            for j in (i + 1)..<count {
                let dx = Double(nodes[j].position.x - nodes[i].position.x)
                let dy = Double(nodes[j].position.y - nodes[i].position.y)
                let distSq = max(dx * dx + dy * dy, 225.0)
                let dist = sqrt(distSq)
                let strength = repel / distSq
                let fx = (dx / dist) * strength
                let fy = (dy / dist) * strength
                forcesX[i] -= fx
                forcesY[i] -= fy
                forcesX[j] += fx
                forcesY[j] += fy
            }
        }

        // 2. Spring Link Attraction (Stronger relationship => shorter rest length)
        let linkStiffness = forces.linkForce
        let maxRest = forces.baseLinkDistance * 1.45
        let minRest = max(55.0, forces.baseLinkDistance * 0.45)

        for edge in edges {
            guard let i = indexByID[edge.sourceID], let j = indexByID[edge.targetID] else { continue }
            let dx = Double(nodes[j].position.x - nodes[i].position.x)
            let dy = Double(nodes[j].position.y - nodes[i].position.y)
            let dist = max(sqrt(dx * dx + dy * dy), 1.0)
            let targetLength = maxRest - edge.strength * (maxRest - minRest)
            let displacement = dist - targetLength
            let pull = displacement * linkStiffness
            let fx = (dx / dist) * pull
            let fy = (dy / dist) * pull
            forcesX[i] += fx
            forcesY[i] += fy
            forcesX[j] -= fx
            forcesY[j] -= fy
        }

        // 3. Centering Force & Velocity Integration
        let centerPull = forces.centerForce
        let damping = 0.82
        let alpha = simulationAlpha

        for i in 0..<count {
            if nodes[i].isPinned {
                nodes[i].velocity = .zero
                continue
            }
            let toCenterX = (Double(canvasCenter.x) - Double(nodes[i].position.x)) * centerPull
            let toCenterY = (Double(canvasCenter.y) - Double(nodes[i].position.y)) * centerPull

            var vx = (Double(nodes[i].velocity.x) + (forcesX[i] + toCenterX) * alpha) * damping
            var vy = (Double(nodes[i].velocity.y) + (forcesY[i] + toCenterY) * alpha) * damping

            // Clamp per-frame velocity for visual stability
            let maxSpeed = 18.0
            let speed = sqrt(vx * vx + vy * vy)
            if speed > maxSpeed {
                vx = (vx / speed) * maxSpeed
                vy = (vy / speed) * maxSpeed
            }

            nodes[i].velocity = CGPoint(x: vx, y: vy)
            nodes[i].position.x += CGFloat(vx)
            nodes[i].position.y += CGFloat(vy)
        }

        simulationAlpha *= 0.985
    }

    public func updateNodePosition(id: String, to point: CGPoint, pinned: Bool) {
        guard let idx = nodes.firstIndex(where: { $0.id == id }) else { return }
        nodes[idx].position = point
        nodes[idx].velocity = .zero
        nodes[idx].isPinned = pinned
        simulationAlpha = max(simulationAlpha, 0.35)
    }

    /// Dynamic keyword/node font size calculation:
    /// 1. Grows larger when a keyword/node is repeated 2 or more times (`instanceCount >= 2`).
    /// 2. Adapts dynamically to active graph view density (visible nodes per viewport area + zoom).
    /// 3. Adapts to viewport & sibling label aspect ratio so keywords remain proportional and readable.
    public static func dynamicFontSize(
        for node: GraphNode,
        visibleNodes: [GraphNode],
        viewportSize: CGSize,
        zoomScale: CGFloat
    ) -> CGFloat {
        let baseSize: Double = 16.0

        // 1. Frequency / Repetition Multiplier (scales up when repeated 2+ times)
        let repetitionMultiplier: Double
        if node.instanceCount >= 2 {
            repetitionMultiplier = min(2.15, 1.0 + 0.24 * log2(Double(node.instanceCount)))
        } else {
            repetitionMultiplier = 1.0
        }

        // 2. Active Graph View Density Factor
        let areaUnits = max(1.0, Double(viewportSize.width * viewportSize.height) / 100_000.0)
        let density = Double(max(1, visibleNodes.count)) / areaUnits
        // Higher density slightly tightens labels; sparse views give extra breathing room
        let densityFactor = min(1.22, max(0.78, 1.12 / pow(max(1.0, density / 2.2), 0.18)))

        // 3. Aspect Ratio & Relative Sibling Keyword Aspect-Ratio Factor
        let viewportAspect = Double(max(1, viewportSize.width)) / Double(max(1, viewportSize.height))
        let aspectBalance = min(1.12, max(0.88, pow(viewportAspect / 1.45, 0.12)))

        let labelCharCount = Double(max(3, node.label.count))
        let siblingLengths = visibleNodes.map { Double(max(3, $0.label.count)) }.sorted()
        let medianSiblingLength = siblingLengths.isEmpty ? 10.0 : siblingLengths[siblingLengths.count / 2]
        let relativeLengthRatio = medianSiblingLength / labelCharCount
        let siblingAspectFactor = min(1.12, max(0.86, pow(relativeLengthRatio, 0.15)))

        // 4. Gentle Zoom Compensation
        let zoomFactor = min(1.35, max(0.85, pow(Double(zoomScale), 0.22)))

        let rawSize = baseSize * repetitionMultiplier * densityFactor * aspectBalance * siblingAspectFactor * zoomFactor
        // Maintain elderly-readable floor (>= 16 pt) while capping upper size cleanly
        return CGFloat(min(36.0, max(16.0, rawSize)))
    }

    private func bfsNeighborhood(centerID: String, maxDepth: Int, edges: [GraphEdge]) -> Set<String> {
        var adjacency: [String: [String]] = [:]
        for edge in edges {
            adjacency[edge.sourceID, default: []].append(edge.targetID)
            adjacency[edge.targetID, default: []].append(edge.sourceID)
        }

        var visited: Set<String> = [centerID]
        var queue: [(String, Int)] = [(centerID, 0)]
        var head = 0

        while head < queue.count {
            let (current, depth) = queue[head]
            head += 1
            guard depth < maxDepth else { continue }
            for neighbor in adjacency[current] ?? [] {
                if visited.insert(neighbor).inserted {
                    queue.append((neighbor, depth + 1))
                }
            }
        }
        return visited
    }
}
