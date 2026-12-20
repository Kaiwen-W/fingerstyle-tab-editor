import AppKit
import Testing

@testable import TabEditor

@MainActor
@Suite struct WindowSnapshotTests {
    /// A window that is never shown on screen, like the one screenshot mode uses.
    private func makeRedWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = FillView(color: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        return window
    }

    @Test func snapshotCoversTheWholeWindowAtBackingScale() throws {
        let window = makeRedWindow()
        let image = try #require(NSBitmapImageRep(data: try WindowSnapshot.pngData(of: window)))
        let scale = window.backingScaleFactor
        #expect(image.pixelsWide == Int(window.frame.width * scale))
        #expect(image.pixelsHigh == Int(window.frame.height * scale))
    }

    @Test func snapshotShowsTheWindowContent() throws {
        let window = makeRedWindow()
        let image = try #require(NSBitmapImageRep(data: try WindowSnapshot.pngData(of: window)))
        // Screenshots are always sRGB, so stored values can be read as-is. (AppKit labels
        // colorAt's result with the wrong colour space, so converting it would shift the values.)
        #expect(image.colorSpace == .sRGB)
        // Bottom-centre of the image is inside the content area (the title bar is at the top).
        let pixel = try #require(image.colorAt(x: image.pixelsWide / 2, y: image.pixelsHigh - 10))
        #expect(pixel.redComponent > 0.99)
        #expect(pixel.greenComponent < 0.01)
        #expect(pixel.blueComponent < 0.01)
    }

    @Test func snapshotDrawsDirectlyInSRGBRegardlessOfWindowProfile() throws {
        let window = makeRedWindow()
        window.colorSpace = .displayP3
        let view = try #require(window.contentView as? FillView)

        _ = try WindowSnapshot.pngData(of: window)

        // A conversion after drawing cannot recover colours clipped by a display profile.
        #expect(view.drawingSpace == .sRGB)
        #expect(window.colorSpace == .displayP3)
    }

    @Test func backdropShowsBehindSeeThroughWindows() throws {
        // Alerts have a see-through glass background; offscreen there's nothing behind it.
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = FillView(color: .clear)
        let blue = NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
        let data = try WindowSnapshot.pngData(of: window, backdrop: blue)
        let image = try #require(NSBitmapImageRep(data: data))
        #expect(image.colorSpace == .sRGB)
        var pixel = [Int](repeating: 0, count: 4)
        image.getPixel(&pixel, atX: image.pixelsWide / 2, y: image.pixelsHigh / 2)
        #expect(pixel == [0, 0, 255, 255])
    }

    @Test func writeCreatesFoldersAndAPNGFile() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("WindowSnapshotTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("nested/shot.png")

        try WindowSnapshot.write(makeRedWindow(), to: url)

        let data = try Data(contentsOf: url)
        #expect(data.starts(with: [0x89, 0x50, 0x4E, 0x47]))  // PNG signature
    }
}

private final class FillView: NSView {
    private let color: NSColor
    private(set) var drawingSpace: NSColorSpace?

    init(color: NSColor) {
        self.color = color
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("not used")
    }

    override func draw(_ dirtyRect: NSRect) {
        drawingSpace = NSGraphicsContext.current?.cgContext.colorSpace.flatMap {
            NSColorSpace(cgColorSpace: $0)
        }
        color.setFill()
        bounds.fill()
    }
}
