import AppKit
import Foundation

public struct SavedWindowFrame: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var screenLocalizedName: String?
    public var displayID: UInt32?

    public var rect: NSRect {
        NSRect(x: x, y: y, width: width, height: height)
    }
}

@MainActor
public final class WindowFrameStore {
    public static let shared = WindowFrameStore()

    private let defaultsKey = "tesselfold.windowFrames.v1"
    private let defaults: UserDefaults
    private var frames: [String: SavedWindowFrame]

    /// Reasonable 14-inch MacBook Pro default size (fits comfortably within 1512 x 982 pt minus menu bar and Dock).
    public static let defaultMainWindowSize = NSSize(width: 1120, height: 720)
    public static let defaultHelpWindowSize = NSSize(width: 780, height: 620)
    public static let defaultAboutWindowSize = NSSize(width: 560, height: 420)

    private init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode([String: SavedWindowFrame].self, from: data) {
            self.frames = decoded
        } else {
            self.frames = [:]
        }
    }

    public func hasSavedFrame(for key: String) -> Bool {
        frames[key] != nil
    }

    public func saveFrame(for window: NSWindow, key: String) {
        let frame = window.frame
        guard frame.width >= 200, frame.height >= 160 else { return }

        let screen = window.screen ?? NSScreen.main
        let displayID = screen.flatMap { Self.displayID(for: $0) }
        let saved = SavedWindowFrame(
            x: frame.origin.x,
            y: frame.origin.y,
            width: frame.size.width,
            height: frame.size.height,
            screenLocalizedName: screen?.localizedName,
            displayID: displayID
        )
        frames[key] = saved
        persist()
    }

    public func restoredFrame(
        for key: String,
        defaultSize: NSSize,
        fallbackScreen: NSScreen? = nil
    ) -> NSRect {
        if let saved = frames[key] {
            let targetScreen = matchingScreen(for: saved) ?? fallbackScreen ?? NSScreen.main ?? NSScreen.screens.first
            if let visible = targetScreen?.visibleFrame {
                return clamp(saved.rect, to: visible)
            }
            return saved.rect
        }

        let screen = fallbackScreen ?? NSScreen.main ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else {
            return NSRect(origin: NSPoint(x: 120, y: 120), size: defaultSize)
        }

        let clampedWidth = min(defaultSize.width, visible.width - 24)
        let clampedHeight = min(defaultSize.height, visible.height - 24)
        let originX = visible.origin.x + floor((visible.width - clampedWidth) / 2.0)
        let originY = visible.origin.y + floor((visible.height - clampedHeight) / 2.0)
        return NSRect(x: originX, y: originY, width: clampedWidth, height: clampedHeight)
    }

    private func matchingScreen(for saved: SavedWindowFrame) -> NSScreen? {
        if let savedID = saved.displayID,
           let byID = NSScreen.screens.first(where: { Self.displayID(for: $0) == savedID }) {
            return byID
        }
        if let savedName = saved.screenLocalizedName,
           let byName = NSScreen.screens.first(where: { $0.localizedName == savedName }) {
            return byName
        }
        return nil
    }

    private func clamp(_ rect: NSRect, to visible: NSRect) -> NSRect {
        let width = min(max(rect.width, 360), visible.width)
        let height = min(max(rect.height, 260), visible.height)
        var x = rect.origin.x
        var y = rect.origin.y

        if x < visible.minX { x = visible.minX }
        if x + width > visible.maxX { x = visible.maxX - width }
        if y < visible.minY { y = visible.minY }
        if y + height > visible.maxY { y = visible.maxY - height }

        return NSRect(x: x, y: y, width: width, height: height)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(frames) {
            defaults.set(data, forKey: defaultsKey)
        }
    }

    private static func displayID(for screen: NSScreen) -> UInt32? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return (screen.deviceDescription[key] as? NSNumber)?.uint32Value
    }
}
