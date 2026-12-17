import AppKit

/// Draws a window (title bar included) into a PNG without needing it on screen,
/// so screenshots need no Screen Recording permission and aren't hidden by other windows.
@MainActor
enum WindowSnapshot {
    enum Failure: Error {
        case noFrameView
        case renderingFailed
    }

    static func pngData(of window: NSWindow) throws -> Data {
        guard let frameView = window.contentView?.superview else { throw Failure.noFrameView }
        var data: Data?
        window.effectiveAppearance.performAsCurrentDrawingAppearance {
            frameView.layoutSubtreeIfNeeded()
            guard let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else {
                return
            }
            frameView.cacheDisplay(in: frameView.bounds, to: rep)
            // The capture is in the display's colour space; sRGB makes images identical on any Mac.
            data = rep.converting(to: .sRGB, renderingIntent: .default)?
                .representation(using: .png, properties: [:])
        }
        guard let data else { throw Failure.renderingFailed }
        return data
    }

    static func write(_ window: NSWindow, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try pngData(of: window).write(to: url)
    }
}
