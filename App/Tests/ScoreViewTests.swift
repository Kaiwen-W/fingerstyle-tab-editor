import AppKit
import TabKit
import TabRender
import Testing

@testable import TabEditor

/// The tab in the song window: drawn across the score area, zoom, jumping to a section, the
/// sidebar following the scroll, and colours in dark mode.
@MainActor
@Suite struct ScoreViewTests {
    private func window(
        for url: URL = TestFiles.softSpot
    ) throws -> (TabDocument, DocumentWindowController) {
        let document = try TabDocument(contentsOf: url, ofType: TabDocument.typeIdentifier)
        document.makeWindowControllers()
        let controller = try #require(document.windowControllers.first as? DocumentWindowController)
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        controller.score.animatesScrolling = false
        return (document, controller)
    }

    /// The width the tab gets: the score area less its margins.
    private func tabWidth(_ score: ScoreViewController) -> CGFloat {
        score.scrollView.contentView.bounds.width - 2 * ScoreView.margin
    }

    /// The document y at the top of the visible area (below the toolbar).
    private func visibleTop(_ score: ScoreViewController) -> CGFloat {
        let clip = score.scrollView.contentView
        return clip.bounds.minY + clip.contentInsets.top
    }

    @Test func theWindowShowsTheTab() throws {
        let (document, controller) = try window()
        defer { document.close() }
        let score = controller.score
        let layout = score.scoreView.layout
        #expect(layout.lines.flatMap(\.bars).count == 89)
        #expect(abs(layout.width - tabWidth(score)) < 1)
        // Soft Spot's sections come out 4 + 4 bars per line in the default window, as in the mockup.
        #expect(layout.lines.first?.bars.count == 4)
        // The tab starts below the song header, and the page is long enough for all of it.
        #expect(score.scoreView.tabOrigin.y > score.tuningLabel.frame.maxY)
        #expect(score.scoreView.frame.height >= score.scoreView.tabOrigin.y + layout.height)
        // It opens at the top: the title is visible.
        #expect(abs(visibleTop(score)) < 1)
    }

    @Test func zoomStepsAndLimits() throws {
        let (document, controller) = try window()
        defer { document.close() }
        let score = controller.score
        #expect(score.zoom == 1)
        var steps: [CGFloat] = []
        for _ in 0..<4 {
            score.zoomIn()
            steps.append(score.zoom)
        }
        #expect(steps == [1.25, 1.5, 2, 2])
        score.resetZoom()
        #expect(score.zoom == 1)
        steps = []
        for _ in 0..<4 {
            score.zoomOut()
            steps.append(score.zoom)
        }
        #expect(steps == [0.9, 0.75, 0.5, 0.5])
        score.zoom = 3
        #expect(score.zoom == 2)
        score.zoom = 0.1
        #expect(score.zoom == 0.5)
    }

    @Test func zoomingReflowsTheBars() throws {
        let (document, controller) = try window()
        defer { document.close() }
        let score = controller.score
        let atHundred = score.scoreView.layout.lines.count
        score.zoom = 2
        #expect(score.scoreView.layout.lines.count > atHundred)
        #expect(abs(score.scoreView.layout.width * 2 - tabWidth(score)) < 1)
        score.zoom = 0.5
        #expect(score.scoreView.layout.lines.count < atHundred)
    }

    @Test func toolbarAndMenuCommandsZoom() throws {
        let (document, controller) = try window()
        defer { document.close() }
        let toolbar = try #require(controller.window?.toolbar)
        #expect(controller.toolbarDefaultItemIdentifiers(toolbar).contains(.zoom))
        let item = try #require(
            controller.toolbar(
                toolbar, itemForItemIdentifier: .zoom, willBeInsertedIntoToolbar: true))
        let control = try #require(item.view as? NSSegmentedControl)
        #expect(control === controller.zoomControl)
        #expect(control.label(forSegment: 1) == "100%")

        // A click reaches the window; what it does depends on the segment clicked. (A momentary
        // control can't be given a selected segment in code, so the click is simulated here.)
        #expect(control.target === controller)
        #expect(control.action == #selector(DocumentWindowController.zoomControlClicked(_:)))
        controller.zoomSegmentClicked(2)  // +
        #expect(controller.score.zoom == 1.25)
        #expect(control.label(forSegment: 1) == "125%")
        controller.zoomSegmentClicked(1)  // the percentage: back to 100%
        #expect(controller.score.zoom == 1)

        controller.zoomOut(nil)
        #expect(controller.score.zoom == 0.9)
        #expect(control.label(forSegment: 1) == "90%")
        controller.zoomIn(nil)
        controller.zoomIn(nil)
        #expect(controller.score.zoom == 1.25)
        controller.actualSize(nil)
        #expect(controller.score.zoom == 1)
    }

    @Test func pinchingZooms() throws {
        let (document, controller) = try window()
        defer { document.close() }
        controller.score.scoreView.onMagnify?(0.5)
        #expect(controller.score.zoom == 1.5)
        controller.score.scoreView.onMagnify?(10)
        #expect(controller.score.zoom == 2)
    }

    @Test func clickingASectionScrollsToItAndHighlightsItsFirstBar() throws {
        let (document, controller) = try window()
        defer { document.close() }
        let score = controller.score
        // Chorus 1 is the 4th section, at bar 25.
        controller.sidebar.sectionsTable.selectRowIndexes([3], byExtendingSelection: false)
        let lineTop = try #require(score.scoreView.lineTop(ofBar: 24))
        #expect(abs(visibleTop(score) - (lineTop - 8)) < 1)
        let highlight = try #require(score.scoreView.highlight)
        let bar = try #require(score.scoreView.frame(ofBar: 24))
        #expect(highlight.frame.contains(bar))
    }

    @Test func theFirstSectionScrollsBackToTheTop() throws {
        let (document, controller) = try window()
        defer { document.close() }
        let score = controller.score
        score.jump(toBar: 56)
        #expect(visibleTop(score) > 100)
        controller.sidebar.sectionsTable.selectRowIndexes([0], byExtendingSelection: false)
        #expect(abs(visibleTop(score)) < 1)
    }

    @Test func zoomKeepsTheSameBarsInView() throws {
        let (document, controller) = try window()
        defer { document.close() }
        let score = controller.score
        score.jump(toBar: 56)  // Chorus 2
        score.zoom = 1.5
        #expect(score.topBar == 56)
    }

    @Test func scrollingShowsTheCurrentSectionInTheSidebar() throws {
        let (document, controller) = try window()
        defer { document.close() }
        let score = controller.score
        let table = controller.sidebar.sectionsTable
        let clip = score.scrollView.contentView
        let chorus2 = try #require(score.scoreView.lineTop(ofBar: 56))
        clip.scroll(to: NSPoint(x: 0, y: chorus2 - clip.contentInsets.top))
        score.scrollView.reflectScrolledClipView(clip)
        #expect(table.selectedRow == 7)
        clip.scroll(to: NSPoint(x: 0, y: -clip.contentInsets.top))
        score.scrollView.reflectScrolledClipView(clip)
        #expect(table.selectedRow == 0)
    }

    /// The toolbar sits on a solid strip in the page's colour with a thin line under it: the
    /// tab scrolls up to the line and never shows through the toolbar (S2.5a).
    @Test func theTabStopsBelowTheToolbar() throws {
        let (document, controller) = try window(for: TestFiles.noPunctuation)
        defer { document.close() }
        let window = try #require(controller.window)
        window.appearance = NSAppearance(named: .aqua)
        let score = controller.score
        score.jump(toBar: 7)  // Verse 1: the lines before it are scrolled up past the toolbar
        window.layoutIfNeeded()
        let toolbarBottom = window.contentLayoutRect.maxY
        let scrollArea = score.scrollView.convert(score.scrollView.bounds, to: nil)
        #expect(scrollArea.maxY <= toolbarBottom + 0.5)
        #expect(score.scrollView.contentView.contentInsets.top == 0)

        // In a picture of the window: page white just above the line, the line itself grey.
        let image = try #require(NSBitmapImageRep(data: try WindowSnapshot.pngData(of: window)))
        let scale = CGFloat(image.pixelsWide) / window.frame.width
        func pixel(x: CGFloat, y: CGFloat) -> [Int] {
            var value = [Int](repeating: 0, count: 4)
            image.getPixel(&value, atX: Int(x * scale), y: Int((window.frame.height - y) * scale))
            return value
        }
        let column = scrollArea.insetBy(dx: 12, dy: 0)
        for x in stride(from: column.minX, to: column.maxX, by: 5) {
            let strip = pixel(x: x, y: toolbarBottom + 3)
            #expect(strip.prefix(3).allSatisfy { $0 > 245 }, "strip at x \(x): \(strip)")
        }
        let line = pixel(x: column.midX, y: toolbarBottom + 0.25)
        #expect(line.prefix(3).allSatisfy { $0 < 240 }, "line: \(line)")
    }

    /// The sidebar marks the section you're in; its row must stay readable, not turn black
    /// (as AppKit's own sidebar highlight did in window pictures).
    @Test func theCurrentSectionRowIsLightInLightMode() throws {
        let (document, controller) = try window()
        defer { document.close() }
        let window = try #require(controller.window)
        window.appearance = NSAppearance(named: .aqua)
        controller.sidebar.showSection(containingBar: 24)  // Chorus 1, row 4
        let table = controller.sidebar.sectionsTable
        try #require(table.selectedRow == 3)
        let image = try #require(NSBitmapImageRep(data: try WindowSnapshot.pngData(of: window)))
        // A point in the row between the name and "bar 25".
        let row = table.convert(table.rect(ofRow: 3), to: nil)
        let scale = CGFloat(image.pixelsWide) / window.frame.width
        var pixel = [Int](repeating: 0, count: 4)
        image.getPixel(
            &pixel, atX: Int((row.minX + row.width * 0.62) * scale),
            y: Int((window.frame.height - row.midY) * scale))
        #expect(pixel[0] > 150 && pixel[1] > 150 && pixel[2] > 150, "row colour \(pixel)")
    }

    @Test func tabColoursFollowDarkMode() throws {
        func red(_ color: CGColor) throws -> CGFloat {
            let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            return try #require(
                color.converted(to: space, intent: .defaultIntent, options: nil)?.components?.first)
        }
        let dark = ScoreView.colors(for: try #require(NSAppearance(named: .darkAqua)))
        let light = ScoreView.colors(for: try #require(NSAppearance(named: .aqua)))
        #expect(try red(dark.ink) > 0.8)
        #expect(try red(light.ink) < 0.2)
        // Strings and bar lines like the numbers (S2.5a): dark on the light page, light on the
        // dark one, and nearly opaque rather than a faint grey.
        for line in [dark.strings, dark.barLines] {
            #expect(try red(line) > 0.6)
            #expect(line.alpha > 0.7)
        }
        for line in [light.strings, light.barLines] {
            #expect(try red(line) < 0.2)
            #expect(line.alpha > 0.7)
        }
    }
}
