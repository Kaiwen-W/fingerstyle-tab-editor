import AppKit
import Testing

@testable import TabEditor

@MainActor
@Suite struct AppShellTests {
    @Test func appRunsWithOurDelegate() {
        #expect(NSApp.delegate is AppDelegate)
    }

    @Test func theAppIsCalledTirando() {
        // What the menu bar, the Dock and Finder show. The identifier stays the old one: the
        // saved settings are kept under it.
        let info = Bundle.main.infoDictionary ?? [:]
        #expect(info["CFBundleName"] as? String == "Tirando")
        #expect(info["CFBundleDisplayName"] as? String == "Tirando")
        #expect(Bundle.main.bundleIdentifier == "local.tabeditor.TabEditor")
        for folder in ["Downloads", "Desktop", "Documents"] {
            let reason = info["NS\(folder)FolderUsageDescription"] as? String
            #expect(reason?.hasPrefix("Tirando saves") == true, "\(folder)")
        }
    }

    /// The icon's colours at a point, given as fractions of its size from the top left.
    private func iconColour(
        size: Int, x: Double, y: Double
    ) throws -> (red: Int, green: Int, blue: Int) {
        let icon = try #require(NSImage(named: "AppIcon"))
        let bitmap = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0)?.retagging(with: .sRGB))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        icon.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        let colour = try #require(
            bitmap.colorAt(x: Int(x * Double(size)), y: Int(y * Double(size))))
        let part = { (value: CGFloat) in Int((value * 255).rounded()) }
        return (part(colour.redComponent), part(colour.greenComponent), part(colour.blueComponent))
    }

    @Test(arguments: [16, 32, 128, 512]) func theIconIsAGoldTOnBlack(size: Int) throws {
        #expect(Bundle.main.infoDictionary?["CFBundleIconName"] as? String == "AppIcon")
        // Beside the stem: the tile. In the crossbar (its upper line in the large icon): gold.
        let tile = try iconColour(size: size, x: 0.25, y: 0.6)
        #expect(abs(tile.red - 0x1E) < 6 && abs(tile.green - 0x1F) < 6 && abs(tile.blue - 0x1A) < 6)
        let line = try iconColour(size: size, x: 0.5, y: size <= 32 ? 0.25 : 0.272)
        #expect(abs(line.red - 0xDF) < 6 && abs(line.green - 0xD0) < 6 && abs(line.blue - 0x95) < 6)
    }

    @Test func appIsLinkedToTheEngine() {
        #expect(AppDelegate.engineVersion == "0.1.0")
    }

    @Test func gp5FilesOpenAsTabDocuments() throws {
        let controller = NSDocumentController.shared
        #expect(controller is TabDocumentController)
        let type = try controller.typeForContents(of: TestFiles.softSpot)
        #expect(type == TabDocument.typeIdentifier)
        let documentClass: AnyClass = try #require(controller.documentClass(forType: type))
        #expect(ObjectIdentifier(documentClass) == ObjectIdentifier(TabDocument.self))
    }

    @Test func openFailuresReachTheAlert() async {
        // File › Open and Finder go through the document controller, which wraps our error in
        // its own before handing it to presentError; ours must still be found there, or the
        // plain system alert shows.
        let url = TestFiles.url("Fixtures/broken/truncated.gp5")
        do {
            _ = try await NSDocumentController.shared.openDocument(
                withContentsOf: url, display: false)
            Issue.record("truncated.gp5 should not open")
        } catch {
            let failure = OpenFailure.find(in: error)
            #expect(failure?.kind == .damaged, "\(error)")
            #expect(failure?.fileURL == url)
        }
    }

    @Test func startingWithoutAFileShowsTheRecentWindow() throws {
        let delegate = try #require(NSApp.delegate as? AppDelegate)
        #expect(delegate.applicationOpenUntitledFile(NSApp))
        // Closed windows can linger in NSApp.windows, so count only the ones on screen.
        let recent = NSApp.windows.filter {
            $0.windowController is RecentTabsWindowController && $0.isVisible
        }
        #expect(recent.count == 1)
        for window in recent { window.close() }
    }
}
