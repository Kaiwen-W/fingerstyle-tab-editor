import AppKit

/// Draws a window (title bar included) into a PNG without needing it on screen,
/// so screenshots need no Screen Recording permission and aren't hidden by other windows.
@MainActor
enum WindowSnapshot {
    enum Failure: Error {
        case noFrameView
        case renderingFailed
    }

    /// `backdrop` is painted behind the window, for see-through windows such as alerts, whose
    /// glass background shows nothing offscreen.
    static func pngData(of window: NSWindow, backdrop: NSColor? = nil) throws -> Data {
        guard let frameView = window.contentView?.superview else { throw Failure.noFrameView }
        var data: Data?
        window.effectiveAppearance.performAsCurrentDrawingAppearance {
            frameView.layoutSubtreeIfNeeded()
            // Keep AppKit's backing scale but set sRGB on the empty bitmap. Drawing into the
            // display profile first would permanently clip colours outside its gamut.
            guard
                var image = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds)?
                    .retagging(with: .sRGB)
            else { return }
            frameView.cacheDisplay(in: frameView.bounds, to: image)
            if let backdrop {
                guard let painted = painted(image, over: backdrop) else { return }
                image = painted
            }
            data = image.representation(using: .png, properties: [:])
        }
        guard let data else { throw Failure.renderingFailed }
        return data
    }

    /// A copy of `image` (sRGB) drawn over a solid colour.
    private static func painted(
        _ image: NSBitmapImageRep, over backdrop: NSColor
    ) -> NSBitmapImageRep? {
        guard
            let canvas = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: image.pixelsWide, pixelsHigh: image.pixelsHigh,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            )?.retagging(with: .sRGB),
            let context = NSGraphicsContext(bitmapImageRep: canvas)
        else { return nil }
        let bounds = NSRect(x: 0, y: 0, width: image.pixelsWide, height: image.pixelsHigh)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        backdrop.setFill()
        bounds.fill()
        image.draw(
            in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false,
            hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        canvas.size = image.size
        return canvas
    }

    static func write(_ window: NSWindow, to url: URL, backdrop: NSColor? = nil) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try pngData(of: window, backdrop: backdrop).write(to: url)
    }
}
