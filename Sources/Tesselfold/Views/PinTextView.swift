import AppKit
import SwiftUI

/// Custom NSTextAttachment storing the pin's ascending alphanumeric code (e.g., "A1", "A2")
/// and rendering a thick red-bordered rectangle/square matching the nearest adjacent character's size.
public final class PinTextAttachment: NSTextAttachment {
    public let pinCode: String

    public init(pinCode: String, referenceFont: NSFont, adjacentCharWidth: CGFloat, isDark: Bool) {
        self.pinCode = pinCode
        super.init(data: nil, ofType: nil)

        // Enforce >= 16 pt readable typography inside pin badges while aligning cleanly with adjacent text
        let codeFont = NSFont.systemFont(ofSize: 16, weight: .bold)
        let textSize = (pinCode as NSString).size(withAttributes: [.font: codeFont])
        let charHeight = max(ceil(referenceFont.ascender - referenceFont.descender), ceil(textSize.height) + 4)
        let badgeWidth = max(charHeight, max(adjacentCharWidth, ceil(textSize.width) + 10))
        let badgeSize = NSSize(width: badgeWidth, height: charHeight)

        self.image = Self.renderRedBorderBadge(code: pinCode, font: codeFont, size: badgeSize, isDark: isDark)
        self.bounds = CGRect(x: 0, y: referenceFont.descender * 0.72, width: badgeSize.width, height: badgeSize.height)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static func renderRedBorderBadge(code: String, font: NSFont, size: NSSize, isDark: Bool) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocus()
        defer { image.unlockFocus() }

        let borderWidth: CGFloat = 2.5
        let rect = NSRect(origin: .zero, size: size).insetBy(dx: borderWidth / 2, dy: borderWidth / 2)

        (isDark ? NSColor.black : NSColor.white).setFill()
        NSBezierPath(rect: rect).fill()

        NSColor(calibratedRed: 0.90, green: 0.10, blue: 0.10, alpha: 1.0).setStroke()
        let borderPath = NSBezierPath(rect: rect)
        borderPath.lineWidth = borderWidth
        borderPath.stroke()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: isDark ? NSColor.white : NSColor.black
        ]
        let attrStr = NSAttributedString(string: code, attributes: attrs)
        let textSize = attrStr.size()
        let textPoint = NSPoint(
            x: (size.width - textSize.width) / 2.0,
            y: (size.height - textSize.height) / 2.0
        )
        attrStr.draw(at: textPoint)

        return image
    }
}

public struct PinJumpRequest: Equatable, Sendable {
    public let id: UUID
    public let pinCode: String
    public let fallbackOffset: Int

    public init(pinCode: String, fallbackOffset: Int) {
        self.id = UUID()
        self.pinCode = pinCode
        self.fallbackOffset = fallbackOffset
    }
}

/// Native AppKit NSTextView wrapper supporting inline thick-red-bordered Pin markers (A1, A2, ...),
/// live multi-view/split synchronization, cursor tracking, and exact jump-to-pin scrolling.
public struct PinTextView: NSViewRepresentable {
    @Binding public var serializedText: String
    public var isEditable: Bool
    public var isDarkMode: Bool
    public var insertPinTriggerID: UUID?
    public var pendingJumpRequest: PinJumpRequest?
    public var paneIndex: Int = 0
    public var isTargetPaneForPin: Bool = true
    public var onFocusPane: ((Int) -> Void)?
    public var onPinInserted: ((_ code: String, _ rawText: String, _ tokenOffset: Int) -> Void)?
    public var onJumpHandled: (() -> Void)?

    public init(
        serializedText: Binding<String>,
        isEditable: Bool = true,
        isDarkMode: Bool,
        paneIndex: Int = 0,
        isTargetPaneForPin: Bool = true,
        insertPinTriggerID: UUID? = nil,
        pendingJumpRequest: PinJumpRequest? = nil,
        onFocusPane: ((Int) -> Void)? = nil,
        onPinInserted: ((_ code: String, _ rawText: String, _ tokenOffset: Int) -> Void)? = nil,
        onJumpHandled: (() -> Void)? = nil
    ) {
        self._serializedText = serializedText
        self.isEditable = isEditable
        self.isDarkMode = isDarkMode
        self.paneIndex = paneIndex
        self.isTargetPaneForPin = isTargetPaneForPin
        self.insertPinTriggerID = insertPinTriggerID
        self.pendingJumpRequest = pendingJumpRequest
        self.onFocusPane = onFocusPane
        self.onPinInserted = onPinInserted
        self.onJumpHandled = onJumpHandled
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true

        let textView = NSTextView()
        textView.isEditable = isEditable
        textView.isSelectable = true
        textView.isRichText = true
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.textContainerInset = NSSize(width: 14, height: 14)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.textContainer?.widthTracksTextView = true
        textView.delegate = context.coordinator

        applyTheme(to: textView, scrollView: scrollView, isDark: isDarkMode)

        let attributed = Self.deserializeToAttributedString(serializedText, isDark: isDarkMode)
        textView.textStorage?.setAttributedString(attributed)
        context.coordinator.lastSyncedSerializedText = serializedText
        context.coordinator.lastDarkMode = isDarkMode
        context.coordinator.textView = textView

        scrollView.documentView = textView
        return scrollView
    }

    public func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? NSTextView else { return }

        textView.isEditable = isEditable
        applyTheme(to: textView, scrollView: scrollView, isDark: isDarkMode)

        // Rebuild attributed text when external edits (from another window/split pane) or Dark/Light mode change
        if context.coordinator.lastSyncedSerializedText != serializedText
            || context.coordinator.lastDarkMode != isDarkMode {
            let previousSelection = textView.selectedRange()
            context.coordinator.isApplyingExternalUpdate = true
            // H9(c) fix: Clear stale undo actions tied to replaced textStorage before syncing external edits
            textView.undoManager?.removeAllActions()
            let attributed = Self.deserializeToAttributedString(serializedText, isDark: isDarkMode)
            textView.textStorage?.setAttributedString(attributed)
            let safeLoc = min(previousSelection.location, textView.string.utf16.count)
            textView.setSelectedRange(NSRange(location: safeLoc, length: 0))
            context.coordinator.lastSyncedSerializedText = serializedText
            context.coordinator.lastDarkMode = isDarkMode
            context.coordinator.isApplyingExternalUpdate = false
        }

        // H10 fix: Only the active/target pane inserts a pin, and only once per trigger ID
        if isTargetPaneForPin,
           let triggerID = insertPinTriggerID,
           triggerID != context.coordinator.lastHandledInsertTriggerID {
            context.coordinator.lastHandledInsertTriggerID = triggerID
            context.coordinator.insertPinAtCurrentCursor(in: textView)
        }

        // Handle exact Jump-to-Pin navigation request
        if let jump = pendingJumpRequest,
           jump.id != context.coordinator.lastHandledJumpID {
            context.coordinator.lastHandledJumpID = jump.id
            context.coordinator.jumpToPin(jump, in: textView)
        }
    }

    private func applyTheme(to textView: NSTextView, scrollView: NSScrollView, isDark: Bool) {
        let bg = isDark ? NSColor.black : NSColor.white
        let fg = isDark ? NSColor.white : NSColor.black
        scrollView.backgroundColor = bg
        textView.backgroundColor = bg
        textView.insertionPointColor = fg
        textView.typingAttributes = [
            .font: Self.editorFont,
            .foregroundColor: fg
        ]
    }

    public static let editorFont = NSFont.systemFont(ofSize: 16, weight: .regular)

    // MARK: - Serialization (⟪PIN:A1⟫ <-> PinTextAttachment)

    public static func serialize(_ attributed: NSAttributedString) -> String {
        let fullNS = attributed.string as NSString
        var output = ""
        var index = 0

        while index < fullNS.length {
            let char = fullNS.character(at: index)
            if char == 0xFFFC,
               let attachment = attributed.attribute(.attachment, at: index, effectiveRange: nil) as? PinTextAttachment {
                output.append(DocumentPin.token(for: attachment.pinCode))
                index += 1
            } else {
                var runEnd = index + 1
                while runEnd < fullNS.length && fullNS.character(at: runEnd) != 0xFFFC {
                    runEnd += 1
                }
                output.append(fullNS.substring(with: NSRange(location: index, length: runEnd - index)))
                index = runEnd
            }
        }
        return output
    }

    public static func deserializeToAttributedString(_ raw: String, isDark: Bool) -> NSAttributedString {
        let fg = isDark ? NSColor.white : NSColor.black
        let baseAttrs: [NSAttributedString.Key: Any] = [
            .font: editorFont,
            .foregroundColor: fg
        ]
        let result = NSMutableAttributedString()
        let nsRaw = raw as NSString

        guard let regex = try? NSRegularExpression(pattern: #"⟪PIN:([A-Z0-9]+)⟫"#) else {
            return NSAttributedString(string: raw, attributes: baseAttrs)
        }

        let matches = regex.matches(in: raw, range: NSRange(location: 0, length: nsRaw.length))
        var cursor = 0

        for match in matches {
            if match.range.location > cursor {
                let plain = nsRaw.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                result.append(NSAttributedString(string: plain, attributes: baseAttrs))
            }

            let code = nsRaw.substring(with: match.range(at: 1))
            let adjacentWidth = measureNearestAdjacentCharacterWidth(in: nsRaw, around: match.range, font: editorFont)
            let attachment = PinTextAttachment(
                pinCode: code,
                referenceFont: editorFont,
                adjacentCharWidth: adjacentWidth,
                isDark: isDark
            )
            let attachStr = NSMutableAttributedString(attachment: attachment)
            attachStr.addAttributes(baseAttrs, range: NSRange(location: 0, length: attachStr.length))
            result.append(attachStr)

            cursor = match.range.location + match.range.length
        }

        if cursor < nsRaw.length {
            let tail = nsRaw.substring(from: cursor)
            result.append(NSAttributedString(string: tail, attributes: baseAttrs))
        }

        return result
    }

    private static func measureNearestAdjacentCharacterWidth(in text: NSString, around range: NSRange, font: NSFont) -> CGFloat {
        var sampleChar: String?
        if range.location > 0 {
            let prev = text.substring(with: NSRange(location: range.location - 1, length: 1))
            if !prev.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                sampleChar = prev
            }
        }
        if sampleChar == nil, range.location + range.length < text.length {
            let next = text.substring(with: NSRange(location: range.location + range.length, length: 1))
            if !next.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                sampleChar = next
            }
        }
        let sample = sampleChar ?? "M"
        return ceil((sample as NSString).size(withAttributes: [.font: font]).width)
    }

    // MARK: - Coordinator

    @MainActor
    public final class Coordinator: NSObject, NSTextViewDelegate {
        public var parent: PinTextView
        public weak var textView: NSTextView?
        public var lastSyncedSerializedText: String = ""
        public var lastDarkMode: Bool = false
        public var isApplyingExternalUpdate: Bool = false
        public var lastHandledInsertTriggerID: UUID?
        public var lastHandledJumpID: UUID?

        public init(parent: PinTextView) {
            self.parent = parent
        }

        public func textDidBeginEditing(_ notification: Notification) {
            parent.onFocusPane?(parent.paneIndex)
        }

        public func textViewDidChangeSelection(_ notification: Notification) {
            if let tv = notification.object as? NSTextView, tv.window?.firstResponder === tv {
                parent.onFocusPane?(parent.paneIndex)
            }
        }

        public func textDidChange(_ notification: Notification) {
            guard !isApplyingExternalUpdate,
                  let textView = notification.object as? NSTextView,
                  let storage = textView.textStorage else { return }

            let serialized = PinTextView.serialize(storage)
            lastSyncedSerializedText = serialized
            parent.serializedText = serialized
        }

        public func insertPinAtCurrentCursor(in textView: NSTextView) {
            guard let storage = textView.textStorage else { return }
            let cursorLocation = min(max(0, textView.selectedRange().location), storage.length)
            let code = PinStore.shared.allocateNextCode()

            let nsStr = storage.string as NSString
            let adjRange = NSRange(location: cursorLocation, length: 0)
            let adjacentWidth = PinTextView.measureNearestAdjacentCharacterWidth(
                in: nsStr,
                around: adjRange,
                font: PinTextView.editorFont
            )

            let attachment = PinTextAttachment(
                pinCode: code,
                referenceFont: PinTextView.editorFont,
                adjacentCharWidth: adjacentWidth,
                isDark: parent.isDarkMode
            )
            let fg = parent.isDarkMode ? NSColor.white : NSColor.black
            let attachStr = NSMutableAttributedString(attachment: attachment)
            attachStr.addAttributes([
                .font: PinTextView.editorFont,
                .foregroundColor: fg
            ], range: NSRange(location: 0, length: attachStr.length))

            isApplyingExternalUpdate = true
            storage.insert(attachStr, at: cursorLocation)
            textView.setSelectedRange(NSRange(location: cursorLocation + 1, length: 0))
            let serialized = PinTextView.serialize(storage)
            lastSyncedSerializedText = serialized
            parent.serializedText = serialized
            isApplyingExternalUpdate = false

            let tokenRange = (serialized as NSString).range(of: DocumentPin.token(for: code))
            let tokenOffset = (tokenRange.location == NSNotFound) ? cursorLocation : tokenRange.location
            parent.onPinInserted?(code, serialized, tokenOffset)
        }

        public func jumpToPin(_ request: PinJumpRequest, in textView: NSTextView) {
            guard let storage = textView.textStorage else { return }
            var foundRange: NSRange?

            let fullNS = storage.string as NSString
            for idx in 0..<fullNS.length {
                if fullNS.character(at: idx) == 0xFFFC,
                   let attachment = storage.attribute(.attachment, at: idx, effectiveRange: nil) as? PinTextAttachment,
                   attachment.pinCode == request.pinCode {
                    foundRange = NSRange(location: idx, length: 1)
                    break
                }
            }

            let targetRange = foundRange ?? NSRange(location: min(max(0, request.fallbackOffset), storage.length), length: 0)
            textView.window?.makeFirstResponder(textView)
            textView.setSelectedRange(targetRange)
            textView.scrollRangeToVisible(targetRange)
            if targetRange.length > 0 {
                textView.showFindIndicator(for: targetRange)
            }
            parent.onJumpHandled?()
        }
    }
}
