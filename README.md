# Tesselfold (macOS)

A zero-PII, local-first native Swift 6 macOS workspace combining multi-format document reading, Microsoft Word-style multi-view window management, Obsidian-style Global & Local force-directed knowledge graphs, inline red-bordered document pins, and optional BYOK AI Library of Congress Classification (A–Z) keyword graphing.

## Core Features

- **Folder-Only Live Data Source:** Reads all file types directly from `~/Documents/Tesselfold_graph_view_in_document_data` (auto-created if missing, customizable via **Change Folder**) with a real-time macOS `FSEventStream` + `kqueue` watcher that updates the collapsible left sidebar immediately when files are added, renamed, modified, or removed.
- **Collapsible Multi-Select Left Sidebar:** Top-left sidebar toggle, Select All / Deselect All checkbox, live search/filter textbox, per-row checkboxes, `SHIFT`-click adjacent range selection, and `⌘`-click non-adjacent selection.
- **Multi-View Window Management:** Live-synchronized `DocumentBuffer` supporting **New Window** (multiple live views of the same document), **Split / Remove Split** (Top/Bottom & Left/Right), **Arrange All** window tiling, and **Switch Windows**.
- **Inline Red-Bordered Pin Markers (`A1`, `A2`, …) & Separate Pin Index Window:** Insert ascending alphanumeric red-bordered markers at the exact text cursor spot (sized to the nearest adjacent character) and jump directly to any pin from the separate **Pin Index** window (automatically opening closed documents), with `<= 3` words before/after context, per-row comment textboxes, and date/timestamps.
- **Global & Local Force-Directed Knowledge Graphs:** Native Swift 6 force-directed physics engine with Filters, Display, Forces, sidecar manual links (`.tesselfold-index.json`), and dynamic frequency-scaled (`2+` instances), active-view density- and aspect-ratio-adaptive keyword typography.
- **Top-Down Keychain API Key Waterfall & AI LCC (A–Z) Graphing:** Left natural-language label textbox, Keychain-backed API key textbox, right `+` add-row button, top-down automatic fallback, explicit opt-in AI consent gate, non-function word extraction, 21-class Library of Congress Classification (A–Z) colour-coded nodes, and weighted relationship-strength edge lengths for Intra-Note and Inter-Notes graphs.
- **Accessible High-Contrast Monochrome UI:** Pure black/white monochrome chrome across Light, Dark, and Auto modes, `>= 16 pt` elderly-readable minimum font size, alphabetized menu bar, synchronized `Launch App at Login`, unassigned-by-default `Shortcut Mapping`, and persistent multi-monitor window restoration across reboots.

## Build Requirements

- macOS 14.0+ (Apple silicon `arm64` or Universal binary — never Intel-only `x86_64`)
- Xcode 26+ / Swift 6.0+
- Run `./scripts/build_app.sh` to compile and ad-hoc sign `dist/Tesselfold.app` locally.

## Documentation & Support

- Public Documentation & Privacy Policy: https://www.crispvanelabs.com/tesselfold
