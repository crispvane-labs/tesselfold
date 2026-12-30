import AppKit
import Combine
import SwiftUI

public struct GraphCanvasView: View {
    @Environment(\.colorScheme) private var colorScheme

    private let workspace = WorkspaceManager.shared
    private let coordinator = WindowCoordinator.shared

    @State private var engine = ForceDirectedEngine()
    @State private var showControlsPanel: Bool = true
    @State private var panOffset: CGSize = .zero
    @State private var dragStartPan: CGSize?
    @State private var zoomScale: CGFloat = 1.0
    @State private var draggedNodeID: String?
    @State private var hoveredNodeID: String?
    @State private var selectedNodeID: String?
    @State private var canvasSize: CGSize = CGSize(width: 820, height: 600)

    // Manual Link Creator state (for linking .docx, .pages, .pdf, .md, .txt)
    @State private var manualSourceDocID: String = ""
    @State private var manualTargetDocID: String = ""
    @State private var manualLinks: [ManualLinkRecord] = []

    // Feature 6: AI Library of Congress Classification (A–Z) Keyword Graphing State
    @State private var isAnalyzingLCC: Bool = false
    @State private var lccStatusMessage: String?
    @State private var activeLCCSnapshot: LCCGraphSnapshot?
    @State private var selectedInterNoteDocIDs: Set<String> = []
    @State private var selectedLCCFilterClasses: Set<LCCMainClass> = []

    private let timer = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    public let initialMode: GraphViewMode
    public let initialFocusDocumentID: String?
    public let initialSelectedDocumentIDs: Set<String>

    public init(
        initialMode: GraphViewMode = .global,
        initialFocusDocumentID: String? = nil,
        initialSelectedDocumentIDs: Set<String> = []
    ) {
        self.initialMode = initialMode
        self.initialFocusDocumentID = initialFocusDocumentID
        self.initialSelectedDocumentIDs = initialSelectedDocumentIDs
    }

    public var body: some View {
        let palette = MonochromePalette(colorScheme: colorScheme)

        VStack(spacing: 0) {
            topToolbar(palette: palette)

            Rectangle()
                .fill(palette.border)
                .frame(height: 1)

            HSplitView {
                graphInteractiveCanvas(palette: palette)
                    .frame(minWidth: 460, maxWidth: .infinity, minHeight: 400, maxHeight: .infinity)

                if showControlsPanel {
                    controlsSidebar(palette: palette)
                        .frame(minWidth: 300, idealWidth: 340, maxWidth: 420)
                }
            }
        }
        .background(palette.windowBackground)
        .onAppear {
            engine.mode = initialMode
            engine.focusedDocumentID = initialFocusDocumentID ?? workspace.documents.first?.id
            // H1 fix: Only pre-populate Inter-Notes selection with explicitly passed sidebar selection (never silently select all documents)
            if !initialSelectedDocumentIDs.isEmpty {
                selectedInterNoteDocIDs = initialSelectedDocumentIDs
            }
            reloadGraphData()
        }
        .onChange(of: workspace.documents.count) { _, _ in
            let validIDs = Set(workspace.documents.map(\.id))
            selectedInterNoteDocIDs = selectedInterNoteDocIDs.intersection(validIDs)
            reloadGraphData()
        }
        .onChange(of: engine.mode) { _, _ in
            activeLCCSnapshot = nil
            reloadGraphData()
        }
        .onChange(of: engine.focusedDocumentID) { _, _ in
            if engine.mode == .intraNoteLCC { activeLCCSnapshot = nil }
            if engine.mode == .local || engine.mode == .intraNoteLCC { reloadGraphData() }
        }
        .onChange(of: selectedInterNoteDocIDs) { _, _ in
            if engine.mode == .interNotesLCC {
                activeLCCSnapshot = nil
                reloadGraphData()
            }
        }
        .onChange(of: engine.filters) { _, _ in
            reloadGraphData()
        }
        .onChange(of: selectedLCCFilterClasses) { _, _ in
            if engine.mode.isLCCKeywordMode { reloadGraphData() }
        }
        .onReceive(timer) { _ in
            let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
            engine.stepSimulation(canvasCenter: center)
        }
    }

    // MARK: - Top Toolbar

    private func topToolbar(palette: MonochromePalette) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(GraphViewMode.allCases) { mode in
                    TesselfoldButton(mode.rawValue, isSelected: engine.mode == mode) {
                        engine.mode = mode
                        if mode == .local, engine.focusedDocumentID == nil {
                            engine.focusedDocumentID = workspace.documents.first?.id
                        }
                    }
                }

                TesselfoldButton("Zoom In", systemImage: "plus.magnifyingglass") {
                    zoomScale = min(2.8, zoomScale * 1.2)
                }

                TesselfoldButton("Zoom Out", systemImage: "minus.magnifyingglass") {
                    zoomScale = max(0.35, zoomScale / 1.2)
                }

                TesselfoldButton("Reset View", systemImage: "arrow.counterclockwise") {
                    zoomScale = 1.0
                    panOffset = .zero
                    engine.reheat()
                }

                TesselfoldButton(
                    isAnalyzingLCC ? "Analyzing LCC (A–Z)…" : "Analyze & Graph Keywords (LCC A–Z)",
                    systemImage: "sparkles",
                    isSelected: isAnalyzingLCC || engine.mode.isLCCKeywordMode
                ) {
                    runLCCKeywordAnalysis(forceRefresh: false)
                }
                .disabled(isAnalyzingLCC)

                TesselfoldButton("API Keys", systemImage: "key.fill") {
                    coordinator.showSettingsWindow(focusSection: .apiKeys)
                }

                TesselfoldButton(
                    showControlsPanel ? "Hide Controls" : "Show Controls",
                    systemImage: "slider.horizontal.3",
                    isSelected: showControlsPanel
                ) {
                    showControlsPanel.toggle()
                }

                Text("\(engine.nodes.count) nodes · \(engine.edges.count) links")
                    .font(TesselfoldTypography.bodyBold)
                    .foregroundStyle(palette.primaryText)
                    .padding(.leading, 6)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .background(palette.windowBackground)
    }

    // MARK: - Interactive Force-Directed Canvas

    private func graphInteractiveCanvas(palette: MonochromePalette) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
                palette.windowBackground

                if engine.nodes.isEmpty {
                    VStack(spacing: 12) {
                        Text("No Graph Nodes to Display")
                            .font(TesselfoldTypography.headline)
                            .foregroundStyle(palette.primaryText)
                        Text("Import documents or create Markdown notes in your Save Document Folder, or relax your active graph filters.")
                            .font(TesselfoldTypography.body)
                            .foregroundStyle(palette.secondaryText)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 480)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Canvas { context, size in
                        let nodesByID = Dictionary(uniqueKeysWithValues: engine.nodes.map { ($0.id, $0) })
                        let activeFocusID = hoveredNodeID ?? selectedNodeID
                        let connectedToFocus: Set<String> = {
                            guard let focusID = activeFocusID else { return [] }
                            var set: Set<String> = [focusID]
                            for edge in engine.edges {
                                if edge.sourceID == focusID { set.insert(edge.targetID) }
                                if edge.targetID == focusID { set.insert(edge.sourceID) }
                            }
                            return set
                        }()

                        // 1. Draw Edges
                        for edge in engine.edges {
                            guard let source = nodesByID[edge.sourceID],
                                  let target = nodesByID[edge.targetID] else { continue }
                            let p1 = screenPoint(for: source.position, viewport: size)
                            let p2 = screenPoint(for: target.position, viewport: size)

                            let isHighlighted = activeFocusID == nil
                                || (edge.sourceID == activeFocusID || edge.targetID == activeFocusID)

                            var path = Path()
                            path.move(to: p1)
                            path.addLine(to: p2)

                            let strokeOpacity: Double = isHighlighted ? 0.9 : 0.25
                            let lineWidth = CGFloat(engine.display.linkThickness * (0.7 + edge.strength * 0.8))

                            if edge.kind == .manualLink {
                                context.stroke(
                                    path,
                                    with: .color(palette.border.opacity(strokeOpacity)),
                                    style: StrokeStyle(lineWidth: lineWidth, dash: [6, 4])
                                )
                            } else {
                                context.stroke(
                                    path,
                                    with: .color(palette.border.opacity(strokeOpacity)),
                                    lineWidth: lineWidth
                                )
                            }

                            if engine.display.showArrows {
                                drawArrowHead(
                                    context: &context,
                                    from: p1,
                                    to: p2,
                                    targetRadius: nodeRadius(for: target),
                                    color: palette.border.opacity(strokeOpacity)
                                )
                            }
                        }

                        // 2. Draw Nodes & Frequency/Density/Aspect-Ratio-Adaptive Labels
                        for node in engine.nodes {
                            let pt = screenPoint(for: node.position, viewport: size)
                            let radius = nodeRadius(for: node)
                            let isDimmed = activeFocusID != nil && !connectedToFocus.contains(node.id)
                            let opacity: Double = isDimmed ? 0.3 : 1.0

                            let rect = CGRect(
                                x: pt.x - radius,
                                y: pt.y - radius,
                                width: radius * 2,
                                height: radius * 2
                            )

                            let nodePath = Path(ellipseIn: rect)
                            if node.kind == .keyword {
                                let lcc = LCCMainClass.from(code: node.lccClassCode)
                                context.fill(nodePath, with: .color(lcc.categoryColor.opacity(opacity)))
                                context.stroke(
                                    nodePath,
                                    with: .color(palette.border.opacity(opacity)),
                                    lineWidth: 2.2
                                )
                                if node.id == selectedNodeID {
                                    let ring = rect.insetBy(dx: -4, dy: -4)
                                    context.stroke(Path(ellipseIn: ring), with: .color(palette.border), lineWidth: 2.5)
                                }
                            } else if node.kind == .unresolvedGhost {
                                context.fill(nodePath, with: .color(palette.windowBackground))
                                context.stroke(
                                    nodePath,
                                    with: .color(palette.border.opacity(opacity)),
                                    style: StrokeStyle(lineWidth: 2, dash: [4, 3])
                                )
                            } else if node.kind == .tag {
                                context.fill(nodePath, with: .color(palette.windowBackground))
                                context.stroke(
                                    nodePath,
                                    with: .color(palette.border.opacity(opacity)),
                                    lineWidth: 2.5
                                )
                            } else {
                                context.fill(nodePath, with: .color(palette.border.opacity(opacity)))
                                if node.id == selectedNodeID || node.id == engine.focusedDocumentID {
                                    let ring = rect.insetBy(dx: -4, dy: -4)
                                    context.stroke(
                                        Path(ellipseIn: ring),
                                        with: .color(palette.border),
                                        lineWidth: 2.5
                                    )
                                }
                            }

                            if engine.display.showLabels {
                                let fontSize = ForceDirectedEngine.dynamicFontSize(
                                    for: node,
                                    visibleNodes: engine.nodes,
                                    viewportSize: size,
                                    zoomScale: zoomScale
                                )
                                let baseLabel: String
                                if node.kind == .keyword, let code = node.lccClassCode {
                                    baseLabel = "[\(code)] \(node.label)"
                                } else {
                                    baseLabel = node.label
                                }
                                let labelText = node.instanceCount >= 2
                                    ? "\(baseLabel) (\(node.instanceCount))"
                                    : baseLabel
                                // M14 & WCAG 2.2 AA fix: Always render label text in full high-contrast primaryText
                                // while the filled node circle + [A]–[Z] badge carry the LCC category colour coding.
                                let resolved = context.resolve(
                                    Text(labelText)
                                        .font(.system(size: fontSize, weight: node.instanceCount >= 2 ? .bold : .semibold))
                                        .foregroundStyle(palette.primaryText)
                                )
                                context.draw(
                                    resolved,
                                    at: CGPoint(x: pt.x, y: pt.y + radius + (fontSize * 0.72)),
                                    anchor: .center
                                )
                            }
                        }
                    }
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Interactive \(engine.mode.rawValue) with \(engine.nodes.count) nodes and \(engine.edges.count) connections")
                    .accessibilityHint("Drag background to pan, drag nodes to pin, or double-click a document node to open it.")
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            hoveredNodeID = hitTestNode(at: location, viewport: geo.size)?.id
                        case .ended:
                            hoveredNodeID = nil
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 2)
                            .onChanged { value in
                                if draggedNodeID == nil && dragStartPan == nil {
                                    if let hit = hitTestNode(at: value.startLocation, viewport: geo.size) {
                                        draggedNodeID = hit.id
                                        selectedNodeID = hit.id
                                    } else {
                                        dragStartPan = panOffset
                                    }
                                }
                                if let nodeID = draggedNodeID {
                                    let worldPt = worldPoint(for: value.location, viewport: geo.size)
                                    engine.updateNodePosition(id: nodeID, to: worldPt, pinned: true)
                                } else if let startPan = dragStartPan {
                                    panOffset = CGSize(
                                        width: startPan.width + value.translation.width,
                                        height: startPan.height + value.translation.height
                                    )
                                }
                            }
                            .onEnded { _ in
                                draggedNodeID = nil
                                dragStartPan = nil
                            }
                    )
                    .simultaneousGesture(
                        SpatialTapGesture(count: 2)
                            .onEnded { value in
                                if let hit = hitTestNode(at: value.location, viewport: geo.size),
                                   let docID = hit.documentID,
                                   let doc = workspace.documents.first(where: { $0.id == docID }) {
                                    coordinator.openDocument(doc)
                                }
                            }
                    )
                }

                // Bottom-left quick legend & double-click hint
                Text("Drag nodes to pin · Drag background to pan · Double-click any document node to open")
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(palette.primaryText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(palette.windowBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(palette.border, lineWidth: 1)
                    )
                    .padding(14)
            }
            .onAppear {
                canvasSize = geo.size
            }
            .onChange(of: geo.size) { _, newSize in
                canvasSize = newSize
            }
        }
    }

    // MARK: - Obsidian-Parity Controls Sidebar

    private func controlsSidebar(palette: MonochromePalette) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 18) {
                // Feature 6: AI LCC (A–Z) Keyword Graphing Controls & Colour Legend
                if engine.mode.isLCCKeywordMode || activeLCCSnapshot != nil {
                    lccControlsAndLegendPanel(palette: palette)
                }

                // Local Graph Focus & Depth Controls
                if engine.mode == .local {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Local Graph Focus")
                            .font(TesselfoldTypography.headline)
                            .foregroundStyle(palette.primaryText)

                        Picker("Focus Document", selection: Binding(
                            get: { engine.focusedDocumentID ?? "" },
                            set: { engine.focusedDocumentID = $0.isEmpty ? nil : $0 }
                        )) {
                            ForEach(workspace.documents) { doc in
                                Text(doc.fileName).tag(doc.id)
                            }
                        }
                        .font(TesselfoldTypography.body)

                        Text("Depth: \(engine.filters.localDepth) hop(s)")
                            .font(TesselfoldTypography.bodyBold)
                            .foregroundStyle(palette.primaryText)
                        Slider(
                            value: Binding(
                                get: { Double(engine.filters.localDepth) },
                                set: { engine.filters.localDepth = Int($0.rounded()) }
                            ),
                            in: 1...5,
                            step: 1
                        )
                    }
                    .padding(14)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.border, lineWidth: 1.5))
                }

                // Filters Panel
                VStack(alignment: .leading, spacing: 10) {
                    Text("Filters")
                        .font(TesselfoldTypography.headline)
                        .foregroundStyle(palette.primaryText)

                    TesselfoldTextField("Boolean graph filter (AND, OR, NOT, tag:)…", text: $engine.filters.searchQuery)

                    TesselfoldButton("Show Tags", isSelected: engine.filters.showTags, fullWidth: true) {
                        engine.filters.showTags.toggle()
                    }
                    TesselfoldButton("Show Orphans", isSelected: engine.filters.showOrphans, fullWidth: true) {
                        engine.filters.showOrphans.toggle()
                    }
                    TesselfoldButton("Show Unresolved Links", isSelected: engine.filters.showUnresolvedGhosts, fullWidth: true) {
                        engine.filters.showUnresolvedGhosts.toggle()
                    }
                }
                .padding(14)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.border, lineWidth: 1.5))

                // Manual Link Creator (Connects .docx, .pages, .pdf, .md, .txt via sidecar index)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Manual Document Links")
                        .font(TesselfoldTypography.headline)
                        .foregroundStyle(palette.primaryText)

                    Text("Connect any two documents (including Word, Pages, or PDF) without modifying original files.")
                        .font(TesselfoldTypography.body)
                        .foregroundStyle(palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    Picker("Document A", selection: $manualSourceDocID) {
                        Text("Select Document A").tag("")
                        ForEach(workspace.documents) { doc in
                            Text(doc.fileName).tag(doc.id)
                        }
                    }
                    .font(TesselfoldTypography.body)

                    Picker("Document B", selection: $manualTargetDocID) {
                        Text("Select Document B").tag("")
                        ForEach(workspace.documents) { doc in
                            Text(doc.fileName).tag(doc.id)
                        }
                    }
                    .font(TesselfoldTypography.body)

                    TesselfoldButton("Link Documents", systemImage: "link", fullWidth: true) {
                        guard !manualSourceDocID.isEmpty,
                              !manualTargetDocID.isEmpty,
                              manualSourceDocID != manualTargetDocID else { return }
                        GraphSidecarStore.shared.addManualLink(
                            sourceID: manualSourceDocID,
                            targetID: manualTargetDocID,
                            in: workspace.activeFolderURL
                        )
                        reloadGraphData()
                    }
                }
                .padding(14)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.border, lineWidth: 1.5))

                // Display Panel
                VStack(alignment: .leading, spacing: 10) {
                    Text("Display")
                        .font(TesselfoldTypography.headline)
                        .foregroundStyle(palette.primaryText)

                    TesselfoldButton("Directional Arrows", isSelected: engine.display.showArrows, fullWidth: true) {
                        engine.display.showArrows.toggle()
                    }
                    TesselfoldButton("Show Labels", isSelected: engine.display.showLabels, fullWidth: true) {
                        engine.display.showLabels.toggle()
                    }

                    Text("Node Size: \(String(format: "%.1fx", engine.display.nodeSizeScale))")
                        .font(TesselfoldTypography.body)
                        .foregroundStyle(palette.primaryText)
                    Slider(value: $engine.display.nodeSizeScale, in: 0.6...2.0)
                }
                .padding(14)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.border, lineWidth: 1.5))

                // Forces Panel
                VStack(alignment: .leading, spacing: 10) {
                    Text("Forces")
                        .font(TesselfoldTypography.headline)
                        .foregroundStyle(palette.primaryText)

                    Text("Center Force: \(String(format: "%.3f", engine.forces.centerForce))")
                        .font(TesselfoldTypography.body)
                        .foregroundStyle(palette.primaryText)
                    Slider(value: $engine.forces.centerForce, in: 0.005...0.15) { _ in engine.reheat() }

                    Text("Repel Force: \(Int(engine.forces.repelForce))")
                        .font(TesselfoldTypography.body)
                        .foregroundStyle(palette.primaryText)
                    Slider(value: $engine.forces.repelForce, in: 1000...10000) { _ in engine.reheat() }

                    Text("Link Distance: \(Int(engine.forces.baseLinkDistance)) pt")
                        .font(TesselfoldTypography.body)
                        .foregroundStyle(palette.primaryText)
                    Slider(value: $engine.forces.baseLinkDistance, in: 70...280) { _ in engine.reheat() }
                }
                .padding(14)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.border, lineWidth: 1.5))
            }
            .padding(16)
        }
        .background(palette.windowBackground)
    }

    private func lccControlsAndLegendPanel(palette: MonochromePalette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("AI LCC (A–Z) Keyword Graph")
                .font(TesselfoldTypography.headline)
                .foregroundStyle(palette.primaryText)

            Text("Identifies non-function words, categorises them by Library of Congress Main Classes (A–Z), colour-codes nodes, scales font size for 2+ instances, and shortens line length for stronger relationships.")
                .font(TesselfoldTypography.body)
                .foregroundStyle(palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            if engine.mode == .intraNoteLCC {
                Picker("Single Document (Intra-Note)", selection: Binding(
                    get: { engine.focusedDocumentID ?? "" },
                    set: { engine.focusedDocumentID = $0.isEmpty ? nil : $0 }
                )) {
                    ForEach(workspace.documents) { doc in
                        Text(doc.fileName).tag(doc.id)
                    }
                }
                .font(TesselfoldTypography.body)
            } else if engine.mode == .interNotesLCC {
                Text("Select 2+ Documents (Inter-Notes):")
                    .font(TesselfoldTypography.bodyBold)
                    .foregroundStyle(palette.primaryText)

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(workspace.documents) { doc in
                        let isIncluded = selectedInterNoteDocIDs.contains(doc.id)
                        TesselfoldButton(doc.fileName, isSelected: isIncluded, fullWidth: true) {
                            if isIncluded {
                                selectedInterNoteDocIDs.remove(doc.id)
                            } else {
                                selectedInterNoteDocIDs.insert(doc.id)
                            }
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                TesselfoldButton(
                    isAnalyzingLCC ? "Analyzing…" : "Run AI Analysis",
                    systemImage: "sparkles",
                    isSelected: isAnalyzingLCC
                ) {
                    runLCCKeywordAnalysis(forceRefresh: false)
                }
                .disabled(isAnalyzingLCC)

                TesselfoldButton("Re-Analyze") {
                    runLCCKeywordAnalysis(forceRefresh: true)
                }
                .disabled(isAnalyzingLCC)
            }

            if let msg = lccStatusMessage {
                Text(msg)
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(palette.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let snapshot = activeLCCSnapshot {
                let countsByClass = Dictionary(grouping: snapshot.keywords) { LCCMainClass.from(code: $0.lccClass) }
                    .mapValues(\.count)
                let presentClasses = LCCMainClass.allCases.filter { (countsByClass[$0] ?? 0) > 0 }

                if !presentClasses.isEmpty {
                    HStack {
                        Text("LCC (A–Z) Colour Legend")
                            .font(TesselfoldTypography.bodyBold)
                            .foregroundStyle(palette.primaryText)
                        Spacer()
                        if !selectedLCCFilterClasses.isEmpty {
                            TesselfoldButton("Show All") {
                                selectedLCCFilterClasses = []
                            }
                        }
                    }

                    ForEach(presentClasses) { lcc in
                        let isFiltered = selectedLCCFilterClasses.contains(lcc)
                        Button {
                            if isFiltered {
                                selectedLCCFilterClasses.remove(lcc)
                            } else {
                                selectedLCCFilterClasses.insert(lcc)
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(lcc.categoryColor)
                                    .frame(width: 16, height: 16)
                                    .overlay(Circle().stroke(palette.border, lineWidth: 1.5))

                                Text("\(isFiltered ? "✓ " : "")\(lcc.fullLabel)")
                                    .font(TesselfoldTypography.body)
                                    .foregroundStyle(palette.primaryText)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)

                                Spacer()

                                Text("\(countsByClass[lcc] ?? 0)")
                                    .font(TesselfoldTypography.bodyBold)
                                    .foregroundStyle(palette.primaryText)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(palette.border, lineWidth: isFiltered ? 2 : 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.border, lineWidth: 1.5))
    }

    private func runLCCKeywordAnalysis(forceRefresh: Bool) {
        if !engine.mode.isLCCKeywordMode {
            engine.mode = (workspace.documents.count >= 2 && initialMode == .global) ? .interNotesLCC : .intraNoteLCC
        }

        let targetDocs: [DocumentItem]
        let isInter: Bool
        if engine.mode == .interNotesLCC {
            isInter = true
            // H1 fix: Strictly send ONLY user-selected documents (never silently fall back to all workspace documents)
            targetDocs = workspace.documents.filter { selectedInterNoteDocIDs.contains($0.id) }
            guard targetDocs.count >= 2 else {
                lccStatusMessage = "Explicitly select at least 2 documents in the sidebar panel for Inter-Notes graphing, or switch to Intra-Note LCC (A–Z)."
                return
            }
        } else {
            isInter = false
            let focusID = engine.focusedDocumentID ?? workspace.documents.first?.id
            if let doc = workspace.documents.first(where: { $0.id == focusID }) {
                targetDocs = [doc]
            } else {
                targetDocs = []
            }
            guard !targetDocs.isEmpty else {
                lccStatusMessage = "Import or create a document first to run Intra-Note LCC analysis."
                return
            }
        }

        isAnalyzingLCC = true
        lccStatusMessage = "Analyzing \(targetDocs.count) document(s) via top-down API key waterfall…"

        Task { @MainActor in
            defer { isAnalyzingLCC = false }
            do {
                let snapshot = try await LCCGraphAnalyzer.shared.analyze(
                    documents: targetDocs,
                    isInterNotes: isInter,
                    saveFolderURL: workspace.activeFolderURL,
                    forceRefresh: forceRefresh
                )
                activeLCCSnapshot = snapshot
                lccStatusMessage = "\(snapshot.scopeLabel): \(snapshot.keywords.count) keywords, \(snapshot.edges.count) weighted links (via \(snapshot.usedKeyLabel))."
                reloadGraphData()
            } catch {
                lccStatusMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Helpers

    private func reloadGraphData() {
        let center = CGPoint(x: max(300, canvasSize.width / 2), y: max(240, canvasSize.height / 2))
        if engine.mode.isLCCKeywordMode {
            if let snapshot = activeLCCSnapshot {
                engine.loadLCCSnapshot(snapshot, allowedClasses: selectedLCCFilterClasses, canvasCenter: center)
            } else {
                engine.nodes = []
                engine.edges = []
            }
            return
        }

        let manifest = GraphSidecarStore.shared.loadManifest(in: workspace.activeFolderURL)
        manualLinks = manifest.manualLinks
        engine.rebuildGraph(
            documents: workspace.documents,
            manualLinks: manualLinks,
            canvasCenter: center
        )
    }

    private func nodeRadius(for node: GraphNode) -> CGFloat {
        let base: CGFloat = (node.kind == .document) ? 10.0 : 7.5
        let degreeBonus = min(14.0, CGFloat(node.degree) * 1.8)
        let freqBonus = node.instanceCount >= 2 ? min(8.0, CGFloat(log2(Double(node.instanceCount))) * 2.2) : 0
        return (base + degreeBonus + freqBonus) * CGFloat(engine.display.nodeSizeScale)
    }

    private func screenPoint(for world: CGPoint, viewport: CGSize) -> CGPoint {
        let cx = viewport.width / 2
        let cy = viewport.height / 2
        return CGPoint(
            x: (world.x - cx) * zoomScale + cx + panOffset.width,
            y: (world.y - cy) * zoomScale + cy + panOffset.height
        )
    }

    private func worldPoint(for screen: CGPoint, viewport: CGSize) -> CGPoint {
        let cx = viewport.width / 2
        let cy = viewport.height / 2
        return CGPoint(
            x: (screen.x - cx - panOffset.width) / zoomScale + cx,
            y: (screen.y - cy - panOffset.height) / zoomScale + cy
        )
    }

    private func hitTestNode(at location: CGPoint, viewport: CGSize) -> GraphNode? {
        for node in engine.nodes.reversed() {
            let pt = screenPoint(for: node.position, viewport: viewport)
            let hitRadius = max(18.0, nodeRadius(for: node) + 8.0)
            let dx = location.x - pt.x
            let dy = location.y - pt.y
            if dx * dx + dy * dy <= hitRadius * hitRadius {
                return node
            }
        }
        return nil
    }

    private func drawArrowHead(
        context: inout GraphicsContext,
        from p1: CGPoint,
        to p2: CGPoint,
        targetRadius: CGFloat,
        color: Color
    ) {
        let dx = p2.x - p1.x
        let dy = p2.y - p1.y
        let length = hypot(dx, dy)
        guard length > targetRadius + 12 else { return }

        let ux = dx / length
        let uy = dy / length
        let tip = CGPoint(x: p2.x - ux * (targetRadius + 4), y: p2.y - uy * (targetRadius + 4))
        let arrowLen: CGFloat = 9
        let arrowHalfWidth: CGFloat = 4.5
        let baseCenter = CGPoint(x: tip.x - ux * arrowLen, y: tip.y - uy * arrowLen)
        let left = CGPoint(x: baseCenter.x - uy * arrowHalfWidth, y: baseCenter.y + ux * arrowHalfWidth)
        let right = CGPoint(x: baseCenter.x + uy * arrowHalfWidth, y: baseCenter.y - ux * arrowHalfWidth)

        var arrow = Path()
        arrow.move(to: tip)
        arrow.addLine(to: left)
        arrow.addLine(to: right)
        arrow.closeSubpath()
        context.fill(arrow, with: .color(color))
    }
}
