import AppKit
import SwiftUI

/// Accessible high-contrast monochrome button with four rounded corners and active/clicked "✓ " prefix.
public struct TesselfoldButton: View {
    @Environment(\.colorScheme) private var colorScheme

    public let title: String
    public let systemImage: String?
    public let isSelected: Bool
    public let fullWidth: Bool
    public let action: () -> Void

    @State private var recentlyClicked = false

    public init(
        _ title: String,
        systemImage: String? = nil,
        isSelected: Bool = false,
        fullWidth: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.isSelected = isSelected
        self.fullWidth = fullWidth
        self.action = action
    }

    public var body: some View {
        let palette = MonochromePalette(colorScheme: colorScheme)
        let showActiveState = isSelected || recentlyClicked
        let displayTitle: String = {
            if showActiveState {
                return title.hasPrefix("✓") ? title : "✓ \(title)"
            }
            return title
        }()

        Button {
            recentlyClicked = true
            action()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(450))
                recentlyClicked = false
            }
        } label: {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 16, weight: .semibold))
                }
                Text(displayTitle)
                    .font(TesselfoldTypography.bodyBold)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: fullWidth ? .infinity : nil, alignment: .center)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .foregroundStyle(showActiveState ? palette.buttonSelectedForeground : palette.buttonDefaultForeground)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(showActiveState ? palette.buttonSelectedBackground : palette.buttonDefaultBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(
                        showActiveState ? palette.buttonSelectedOutline : palette.border,
                        lineWidth: showActiveState ? 2 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

/// High-contrast monochrome textbox with inverse placeholder text (white in Dark Mode, black in Light Mode) and >= 16 pt typography.
public struct TesselfoldTextField: View {
    @Environment(\.colorScheme) private var colorScheme

    public let placeholder: String
    @Binding public var text: String
    public var onSubmit: (() -> Void)?

    public init(_ placeholder: String, text: Binding<String>, onSubmit: (() -> Void)? = nil) {
        self.placeholder = placeholder
        self._text = text
        self.onSubmit = onSubmit
    }

    public var body: some View {
        let palette = MonochromePalette(colorScheme: colorScheme)

        ZStack(alignment: .leading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(TesselfoldTypography.body)
                    .foregroundStyle(palette.placeholderText)
                    .allowsHitTesting(false)
                    .padding(.horizontal, 12)
            }

            TextField("", text: $text)
                .textFieldStyle(.plain)
                .font(TesselfoldTypography.body)
                .foregroundStyle(palette.primaryText)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .accessibilityLabel(placeholder)
                .onSubmit {
                    onSubmit?()
                }
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(palette.windowBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.border, lineWidth: 1.5)
        )
    }
}

/// High-contrast monochrome secure textbox with inverse placeholder text and show/hide toggle.
public struct TesselfoldSecureField: View {
    @Environment(\.colorScheme) private var colorScheme

    public let placeholder: String
    @Binding public var text: String
    @State private var isRevealed: Bool = false

    public init(_ placeholder: String, text: Binding<String>) {
        self.placeholder = placeholder
        self._text = text
    }

    public var body: some View {
        let palette = MonochromePalette(colorScheme: colorScheme)

        HStack(spacing: 6) {
            ZStack(alignment: .leading) {
                if text.isEmpty {
                    Text(placeholder)
                        .font(TesselfoldTypography.body)
                        .foregroundStyle(palette.placeholderText)
                        .allowsHitTesting(false)
                        .padding(.horizontal, 12)
                }

                if isRevealed {
                    TextField("", text: $text)
                        .textFieldStyle(.plain)
                        .font(TesselfoldTypography.body)
                        .foregroundStyle(palette.primaryText)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .accessibilityLabel(placeholder)
                } else {
                    SecureField("", text: $text)
                        .textFieldStyle(.plain)
                        .font(TesselfoldTypography.body)
                        .foregroundStyle(palette.primaryText)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .accessibilityLabel(placeholder)
                }
            }

            Button {
                isRevealed.toggle()
            } label: {
                Image(systemName: isRevealed ? "eye.slash" : "eye")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isRevealed ? "Hide API key" : "Show API key")
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(palette.windowBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.border, lineWidth: 1.5)
        )
    }
}

/// Alternating black (#000000) and white (#FFFFFF) dotted-line border for drop zones and outlined frames.
public struct AlternatingDottedBorder: View {
    public let cornerRadius: CGFloat
    public let lineWidth: CGFloat

    public init(cornerRadius: CGFloat = 12, lineWidth: CGFloat = 2) {
        self.cornerRadius = cornerRadius
        self.lineWidth = lineWidth
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(
                    Color.black,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt, dash: [5, 5], dashPhase: 0)
                )
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(
                    Color.white,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt, dash: [5, 5], dashPhase: 5)
                )
        }
        .allowsHitTesting(false)
    }
}

/// Interactive resizable/movable box:
/// - Hovering/dragging any of the 4 borders shows double-arrow resize pointers and resizes along that edge.
/// - Hovering/dragging any of the 4 corners (given hit-target priority) shows open/closed hand pointer and repositions the entire box.
public struct ResizableMovableBox<Content: View>: View {
    @Binding public var frame: CGRect
    public let minSize: CGSize
    public let content: () -> Content

    @State private var dragStartFrame: CGRect?

    private let borderThickness: CGFloat = 10
    private let cornerSize: CGFloat = 20

    public init(
        frame: Binding<CGRect>,
        minSize: CGSize = CGSize(width: 180, height: 120),
        @ViewBuilder content: @escaping () -> Content
    ) {
        self._frame = frame
        self.minSize = minSize
        self.content = content
    }

    public var body: some View {
        ZStack {
            content()
                .frame(width: frame.width, height: frame.height)
                .overlay(AlternatingDottedBorder(cornerRadius: 10, lineWidth: 2))

            // 4 Borders (Resize with double-arrow pointers)
            edgeHandle(cursor: .resizeUpDown, width: max(0, frame.width - cornerSize * 2), height: borderThickness) { dy in
                applyResize(top: dy)
            }
            .position(x: frame.width / 2, y: borderThickness / 2)

            edgeHandle(cursor: .resizeUpDown, width: max(0, frame.width - cornerSize * 2), height: borderThickness) { dy in
                applyResize(bottom: dy)
            }
            .position(x: frame.width / 2, y: frame.height - borderThickness / 2)

            edgeHandle(cursor: .resizeLeftRight, width: borderThickness, height: max(0, frame.height - cornerSize * 2)) { dx in
                applyResize(left: dx)
            }
            .position(x: borderThickness / 2, y: frame.height / 2)

            edgeHandle(cursor: .resizeLeftRight, width: borderThickness, height: max(0, frame.height - cornerSize * 2)) { dx in
                applyResize(right: dx)
            }
            .position(x: frame.width - borderThickness / 2, y: frame.height / 2)

            // 4 Corners (Priority over borders — Hand pointer to reposition entire box)
            cornerHandle().position(x: cornerSize / 2, y: cornerSize / 2)
            cornerHandle().position(x: frame.width - cornerSize / 2, y: cornerSize / 2)
            cornerHandle().position(x: cornerSize / 2, y: frame.height - cornerSize / 2)
            cornerHandle().position(x: frame.width - cornerSize / 2, y: frame.height - cornerSize / 2)
        }
        .frame(width: frame.width, height: frame.height)
        .position(x: frame.midX, y: frame.midY)
    }

    private func edgeHandle(
        cursor: NSCursor,
        width: CGFloat,
        height: CGFloat,
        onDelta: @escaping (CGFloat) -> Void
    ) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .frame(width: width, height: height)
            .onHover { hovering in
                if hovering { cursor.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(coordinateSpace: .global)
                    .onChanged { value in
                        if dragStartFrame == nil { dragStartFrame = frame }
                        let delta = (cursor == .resizeLeftRight) ? value.translation.width : value.translation.height
                        onDelta(delta)
                    }
                    .onEnded { _ in
                        dragStartFrame = nil
                    }
            )
    }

    private func cornerHandle() -> some View {
        Color.clear
            .contentShape(Rectangle())
            .frame(width: cornerSize, height: cornerSize)
            .onHover { hovering in
                if hovering { NSCursor.openHand.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(coordinateSpace: .global)
                    .onChanged { value in
                        if dragStartFrame == nil {
                            dragStartFrame = frame
                            NSCursor.closedHand.push()
                        }
                        guard let start = dragStartFrame else { return }
                        frame.origin.x = start.origin.x + value.translation.width
                        frame.origin.y = start.origin.y + value.translation.height
                    }
                    .onEnded { _ in
                        dragStartFrame = nil
                        NSCursor.pop()
                    }
            )
    }

    private func applyResize(left: CGFloat = 0, right: CGFloat = 0, top: CGFloat = 0, bottom: CGFloat = 0) {
        guard let start = dragStartFrame else { return }
        var updated = start

        if left != 0 {
            let newWidth = max(minSize.width, start.width - left)
            updated.origin.x = start.maxX - newWidth
            updated.size.width = newWidth
        }
        if right != 0 {
            updated.size.width = max(minSize.width, start.width + right)
        }
        if top != 0 {
            let newHeight = max(minSize.height, start.height - top)
            updated.origin.y = start.maxY - newHeight
            updated.size.height = newHeight
        }
        if bottom != 0 {
            updated.size.height = max(minSize.height, start.height + bottom)
        }
        frame = updated
    }
}
