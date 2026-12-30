import SwiftUI

/// Separate app window instance [1] showing the running index of inline red-bordered pin markers (A1, A2, ...).
/// Clicking the alphanumeric code or any part of the list row jumps directly to that exact spot
/// (and automatically opens the document first if it is currently closed).
public struct PinIndexWindowView: View {
    @Environment(\.colorScheme) private var colorScheme

    private let pinStore = PinStore.shared
    private let coordinator = WindowCoordinator.shared

    @State private var filterText: String = ""

    public init() {}

    private var filteredPins: [DocumentPin] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return pinStore.pins }
        return pinStore.pins.filter { pin in
            pin.code.lowercased().contains(q)
            || pin.documentFileName.lowercased().contains(q)
            || pin.wordsBefore.lowercased().contains(q)
            || pin.wordsAfter.lowercased().contains(q)
            || pin.comment.lowercased().contains(q)
        }
    }

    public var body: some View {
        let palette = MonochromePalette(colorScheme: colorScheme)

        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Pin Index")
                        .font(TesselfoldTypography.title)
                        .foregroundStyle(palette.primaryText)
                    Text("Click any pin code or row to jump directly to that exact spot in the document (opens automatically if closed).")
                        .font(TesselfoldTypography.body)
                        .foregroundStyle(palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 12)

                Text("\(filteredPins.count) pin(s)")
                    .font(TesselfoldTypography.bodyBold)
                    .foregroundStyle(palette.primaryText)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)

            // Filter box & any corrupt-pin recovery notice
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    TesselfoldTextField("Filter pins by code (A1, A2…), words, document, or comment…", text: $filterText)
                    if !filterText.isEmpty {
                        TesselfoldButton("Clear") { filterText = "" }
                    }
                }
                if let warning = pinStore.statusWarning {
                    Text(warning)
                        .font(TesselfoldTypography.bodyBold)
                        .foregroundStyle(palette.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 14)

            Rectangle()
                .fill(palette.border)
                .frame(height: 1)

            // List View of Pins
            if filteredPins.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text(pinStore.pins.isEmpty
                         ? "No pins created yet."
                         : "No pins match your filter.")
                        .font(TesselfoldTypography.headline)
                        .foregroundStyle(palette.primaryText)
                    Text("Open any document, place the text cursor where you want to mark a spot, and click the Pin button in the document toolbar.")
                        .font(TesselfoldTypography.body)
                        .foregroundStyle(palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(24)
                Spacer(minLength: 0)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(filteredPins) { pin in
                            pinRow(pin: pin, palette: palette)
                        }
                    }
                    .padding(20)
                }
            }
        }
        .background(palette.windowBackground)
    }

    private func pinRow(pin: DocumentPin, palette: MonochromePalette) -> some View {
        HStack(alignment: .center, spacing: 14) {
            // Clickable left+middle area: thick red-bordered square/rectangle + <=3 words before & <=3 words after
            Button {
                coordinator.jumpToPin(pin)
            } label: {
                HStack(alignment: .center, spacing: 14) {
                    // Thick red-bordered alphanumeric code badge (A1, A2, ...)
                    Text(pin.code)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(palette.primaryText)
                        .frame(minWidth: 38, minHeight: 34)
                        .padding(.horizontal, 6)
                        .background(palette.windowBackground)
                        .overlay(
                            Rectangle()
                                .stroke(Color(red: 0.90, green: 0.10, blue: 0.10), lineWidth: 3)
                        )

                    VStack(alignment: .leading, spacing: 4) {
                        // <= 3 words before + [code] + <= 3 words after
                        HStack(spacing: 6) {
                            if !pin.wordsBefore.isEmpty {
                                Text(pin.wordsBefore)
                                    .font(TesselfoldTypography.body)
                                    .foregroundStyle(palette.primaryText)
                            }
                            Text("[\(pin.code)]")
                                .font(TesselfoldTypography.bodyBold)
                                .foregroundStyle(Color(red: 0.90, green: 0.10, blue: 0.10))
                            if !pin.wordsAfter.isEmpty {
                                Text(pin.wordsAfter)
                                    .font(TesselfoldTypography.body)
                                    .foregroundStyle(palette.primaryText)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)

                        Text(pin.documentFileName)
                            .font(TesselfoldTypography.body)
                            .foregroundStyle(palette.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(minWidth: 220, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 8)

            // Comment textbox at the end of the row
            TesselfoldTextField(
                "Add comment…",
                text: Binding(
                    get: { pin.comment },
                    set: { pinStore.updateComment($0, for: pin.id) }
                )
            )
            .frame(minWidth: 200, maxWidth: 280)

            // Date and timestamp on the right of the comment textbox
            Text(PinStore.timestampFormatter.string(from: pin.createdAt))
                .font(TesselfoldTypography.body)
                .foregroundStyle(palette.secondaryText)
                .frame(minWidth: 170, alignment: .trailing)
                .fixedSize(horizontal: false, vertical: true)

            TesselfoldButton("Delete") {
                pinStore.deletePin(id: pin.id)
            }
            .accessibilityLabel("Delete pin \(pin.code)")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.windowBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.border, lineWidth: 1.5)
        )
    }
}
