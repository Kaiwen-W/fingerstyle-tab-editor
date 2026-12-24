import AppKit
import TabKit
import TabRender
import Testing

@testable import TabEditor

/// The editing cursor in the song window (S3.1): keys and clicks move it, the page follows it,
/// the status bar describes it, and ⌘F opens Go to.
@MainActor
@Suite struct CursorViewTests {
    private func window() throws -> (TabDocument, DocumentWindowController, NSWindow) {
        let document = try TabDocument(
            contentsOf: TestFiles.softSpot, ofType: TabDocument.typeIdentifier)
        document.makeWindowControllers()
        let controller = try #require(document.windowControllers.first as? DocumentWindowController)
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        controller.score.animatesScrolling = false
        return (document, controller, window)
    }

    private func press(_ names: String, in window: NSWindow) {
        KeyReplay.press(
            names.split(separator: " ").compactMap { KeyStroke(name: String($0)) }, in: window)
    }

    private func at(_ bar: Int, _ tick: Int, string: Int = 1, voice: Int, beat: Int?) -> TabCursor {
        TabCursor(bar: bar, tick: tick, string: string, voice: voice, beat: beat)
    }

    /// Where a point of the tab's layout is on the page.
    private func pagePoint(_ point: CGPoint, in view: ScoreView) -> CGPoint {
        CGPoint(
            x: view.tabOrigin.x + point.x * view.zoom, y: view.tabOrigin.y + point.y * view.zoom)
    }

    private func click(_ view: ScoreView, atPage point: CGPoint) throws {
        let window = try #require(view.window)
        let event = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseDown, location: view.convert(point, to: nil), modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                clickCount: 1, pressure: 1))
        view.mouseDown(with: event)
    }

    // MARK: Keys

    @Test func replayedKeysMoveTheCursor() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        #expect(controller.score.cursor == controller.score.cursorMap.start)
        press("right right opt+right", in: window)
        #expect(controller.score.cursor == at(1, 0, voice: 0, beat: 0))
    }

    @Test func everyMoveKeyDoesItsMove() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let score = controller.score
        let map = score.cursorMap
        let start = map.start
        let firstLine = try #require(score.scoreView.layout.lines.first?.bars.map(\.index))
        let cases: [(String, TabCursor)] = [
            ("right", map.moved(start, .nextMoment)),
            ("down", map.moved(start, .stringDown)),
            ("opt+right", map.moved(start, .nextBar)),
            ("cmd+right", map.moved(start, .lastMoment(ofBar: try #require(firstLine.last)))),
            ("cmd+down", map.moved(start, .songEnd)),
            ("end", map.moved(start, .songEnd)),
            ("tab", map.moved(start, .otherVoice)),
            ("opt+down", map.moved(start, .voice(1))),
            ("opt+cmd+right", map.moved(start, .nextSection)),
            // ⇧ extends a selection, and the cursor goes along (S3.9).
            ("shift+right", map.extended(nil, from: start, .nextBeat).head),
        ]
        for (keys, expected) in cases {
            score.cursor = start
            press(keys, in: window)
            #expect(score.cursor == expected, "\(keys)")
            #expect((score.selection != nil) == keys.hasPrefix("shift"), "\(keys)")
        }
        // Back again.
        score.cursor = map.moved(start, .songEnd)
        press("cmd+up", in: window)
        #expect(score.cursor.bar == 0 && score.cursor.tick == 0)
        score.cursor = map.moved(start, .nextBar)
        press("opt+left", in: window)
        #expect(score.cursor.bar == 0)
        score.cursor = map.moved(start, .lastMoment(ofBar: 2))
        press("cmd+left", in: window)
        #expect(score.cursor.bar == 0 && score.cursor.tick == 0)
        score.cursor = map.moved(start, .firstMoment(ofBar: 9))
        press("opt+cmd+left", in: window)
        #expect(score.cursor.bar == 8)
        press("left up opt+up home", in: window)
        #expect(score.cursor.bar == 0 && score.cursor.tick == 0)
    }

    @Test func thePageScrollsToKeepTheCursorInViewAndTheSidebarFollows() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let score = controller.score
        press("cmd+down", in: window)
        let frame = try #require(score.scoreView.cursorFrame)
        #expect(score.scrollView.documentVisibleRect.contains(frame))
        #expect(controller.sidebar.sectionsTable.selectedRow == 11)  // Let fade
        press("cmd+up", in: window)
        let top = try #require(score.scoreView.cursorFrame)
        #expect(score.scrollView.documentVisibleRect.contains(top))
        #expect(controller.sidebar.sectionsTable.selectedRow == 0)
        // Page Down scrolls without moving the cursor.
        let before = score.scrollView.documentVisibleRect.minY
        let cursor = score.cursor
        press("pagedown", in: window)
        #expect(score.scrollView.documentVisibleRect.minY > before + 100)
        #expect(score.cursor == cursor)
    }

    // MARK: Clicks

    @Test(arguments: [1.0, 1.5])
    func clickingANumberMovesTheCursorThere(zoom: CGFloat) throws {
        let (document, controller, _) = try window()
        defer { document.close() }
        let score = controller.score
        score.zoom = zoom
        let view = score.scoreView
        let bar = try #require(view.layout.lines.first?.bars[1])
        let note = try #require(bar.notes.first { $0.string == 2 && $0.kind == .fret })
        try click(
            view, atPage: pagePoint(CGPoint(x: note.frame.midX, y: note.frame.midY), in: view))
        let moment = try #require(bar.moments.first { abs($0.x - note.frame.midX) < 0.01 })
        #expect(score.cursor.bar == 1)
        #expect(score.cursor.tick == moment.tick)
        #expect(score.cursor.string == 2)
    }

    @Test func clickingAmongTheStemsChoosesTheVoice() throws {
        let (document, controller, _) = try window()
        defer { document.close() }
        let score = controller.score
        let view = score.scoreView
        let line = try #require(view.layout.lines.first)
        let moment = line.bars[0].moments[2]  // voice 2's beat; voice 1's half note sounds
        try click(view, atPage: pagePoint(CGPoint(x: moment.x, y: line.staffBottom + 20), in: view))
        #expect(score.cursor == at(0, moment.tick, voice: 1, beat: 2))
        try click(view, atPage: pagePoint(CGPoint(x: moment.x, y: line.staffTop - 20), in: view))
        #expect(score.cursor == at(0, 0, voice: 0, beat: 0))
    }

    // MARK: Status bar and drawing

    @Test func theStatusBarDescribesTheCursor() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let status = controller.score.statusBar
        #expect(
            status.stringValue
                == "Bar 1 of 89 · Intro · Beat 1 of 4 · Voice 1 (melody) · High e string · Minim · No note"
        )
        press("down", in: window)
        #expect(status.stringValue.hasSuffix("· B string · Minim · Fret 12 · Loudness f"))
        // It sits along the bottom of the score column, below the page.
        let score = controller.score
        #expect(status.superview != nil)
        let statusFrame = status.convert(status.bounds, to: nil)
        let pageFrame = score.scrollView.convert(score.scrollView.bounds, to: nil)
        #expect(statusFrame.maxY <= pageFrame.minY + 0.5)
    }

    @Test func theCursorIsGreyInABackgroundWindow() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let view = controller.score.scoreView
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        #expect(view.cursorColor == .controlAccentColor)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        #expect(view.cursorColor == .tertiaryLabelColor)
        #expect(controller.score.statusBar.textColor == .secondaryLabelColor)
    }

    @Test func theCursorIsDrawnAtItsSlot() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        window.appearance = NSAppearance(named: .aqua)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        let view = controller.score.scoreView
        let frame = try #require(view.cursorFrame)
        let line = try #require(view.layout.lines.first)
        // Centred on the top string at the first moment.
        #expect(abs(frame.midY - pagePoint(CGPoint(x: 0, y: line.stringYs[0]), in: view).y) < 0.5)
        #expect(
            abs(frame.midX - pagePoint(CGPoint(x: line.bars[0].moments[0].x, y: 0), in: view).x)
                < 0.5)
        // In a picture of the window, the outline's left edge is in the accent colour.
        let image = try #require(NSBitmapImageRep(data: try WindowSnapshot.pngData(of: window)))
        let scale = CGFloat(image.pixelsWide) / window.frame.width
        let edge = view.convert(CGPoint(x: frame.minX + 0.5, y: frame.midY), to: nil)
        var pixel = [Int](repeating: 0, count: 4)
        image.getPixel(
            &pixel, atX: Int(edge.x * scale), y: Int((window.frame.height - edge.y) * scale))
        let accent = try #require(NSColor.controlAccentColor.usingColorSpace(.sRGB))
        let wanted = [accent.redComponent, accent.greenComponent, accent.blueComponent].map {
            Int($0 * 255)
        }
        #expect(
            zip(pixel.prefix(3), wanted).allSatisfy { abs($0 - $1) < 60 },
            "edge \(pixel) vs \(wanted)")
    }

    // MARK: Go to

    @Test func commandFOpensGoToAndReturnGoes() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let score = controller.score
        let panel = score.goTo
        #expect(!panel.isOpen)
        press("down cmd+f", in: window)
        #expect(panel.isOpen)
        #expect((window.firstResponder as? NSText)?.delegate === panel.field)
        press("2 5", in: window)
        #expect(panel.field.stringValue == "25")
        #expect(panel.outcome.results.map(\.title) == ["Bar 25"])
        press("return", in: window)
        #expect(!panel.isOpen)
        // The first moment of bar 25, keeping the B string; the bar is highlighted.
        #expect(score.cursor == score.cursorMap.cursor(bar: 24, tick: 0, string: 2, voice: 0))
        #expect(score.scoreView.highlight != nil)
        #expect(window.firstResponder === score.scoreView)
    }

    @Test func escapeAndClickingOutsideCloseWithoutMoving() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let score = controller.score
        let panel = score.goTo
        press("cmd+f 3 0 esc", in: window)
        #expect(!panel.isOpen)
        #expect(score.cursor == score.cursorMap.start)
        press("cmd+f", in: window)
        // ⌘F reopens with the last search highlighted.
        #expect(panel.field.stringValue == "30")
        #expect(panel.field.currentEditor()?.selectedRange == NSRange(location: 0, length: 2))
        let outside = CGPoint(x: panel.bounds.minX + 4, y: panel.bounds.maxY - 4)
        let event = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseDown, location: panel.convert(outside, to: nil), modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                clickCount: 1, pressure: 1))
        panel.mouseDown(with: event)
        #expect(!panel.isOpen)
        #expect(score.cursor == score.cursorMap.start)
    }

    @Test func goToNarrowsChoosesAndWarns() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let score = controller.score
        let panel = score.goTo
        press("cmd+f 1 2 0", in: window)
        #expect(panel.outcome.message?.text == "Soft Spot has 89 bars. Try a number from 1 to 89.")
        #expect(
            panel.messageLabel.stringValue == "Soft Spot has 89 bars. Try a number from 1 to 89.")
        press("cmd+s", in: window)
        #expect(panel.kind == .sections)
        press("cmd+s", in: window)
        #expect(panel.kind == .all)
        press("cmd+a c h o r u s", in: window)
        #expect(panel.outcome.results.map(\.title).prefix(2) == ["Chorus 1", "Chorus 1 - reply"])
        #expect(panel.chosen == 0)
        press("down", in: window)
        #expect(panel.chosen == 1)
        press("return", in: window)
        #expect(score.cursor.bar == 32)  // Chorus 1 - reply starts at bar 33
    }
}
