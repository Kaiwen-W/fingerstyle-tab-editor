import AppKit
import TabKit
import Testing

@testable import TabEditor

/// Typing frets, deleting notes, undo and redo in the song window (S3.2).
@MainActor
@Suite struct EditingViewTests {
    private func window(
        for url: URL = TestFiles.softSpot
    ) throws -> (TabDocument, DocumentWindowController, NSWindow) {
        let document = try TabDocument(contentsOf: url, ofType: TabDocument.typeIdentifier)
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

    private func fret(_ score: ScoreViewController, bar: Int, voice: Int, beat: Int, string: Int)
        -> Int8?
    {
        score.song.tracks[0].measures[bar].voices[voice].beats[beat].notes
            .first { $0.string == string }?.value?.fret
    }

    /// Voice 1's 5 on the high e string in bar 1.
    private let onFive = TabCursor(bar: 0, tick: 2400, string: 1, voice: 0, beat: 2)

    @Test func twoDigitsTypedQuicklyMakeOneFret() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let score = controller.score
        score.cursor = onFive
        press("1 2", in: window)
        #expect(fret(score, bar: 0, voice: 0, beat: 2, string: 1) == 12)
        #expect(score.statusBar.stringValue.hasSuffix("· Eighth note · Fret 12"))
        // The tab is drawn again with the new number.
        let bar = try #require(score.scoreView.layout.lines.first?.bars.first)
        #expect(bar.notes.contains { $0.string == 1 && $0.text == "12" })
    }

    @Test func aSlowSecondDigitIsANewFretAndTheHintGoesAway() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let score = controller.score
        var time = 100.0
        score.clock = { time }
        score.cursor = onFive
        press("1", in: window)
        #expect(
            score.statusBar.stringValue.hasSuffix(
                "· Fret 1 · type another digit within a moment for 10–19"))
        time += 1
        score.refreshStatus()
        #expect(score.statusBar.stringValue.hasSuffix("· Fret 1"))
        press("2", in: window)
        #expect(fret(score, bar: 0, voice: 0, beat: 2, string: 1) == 2)
    }

    @Test func escapePutsBackAHalfTypedFret() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let score = controller.score
        let original = score.song
        score.cursor = onFive
        press("1", in: window)
        #expect(fret(score, bar: 0, voice: 0, beat: 2, string: 1) == 1)
        press("esc", in: window)
        #expect(score.song == original)
        #expect(score.statusBar.stringValue.hasSuffix("· Fret 5"))
    }

    @Test func bothDeleteKeysRemoveTheNote() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let score = controller.score
        score.cursor = TabCursor(bar: 0, tick: 2880, string: 1, voice: 0, beat: 3)
        press("delete", in: window)
        #expect(score.song.tracks[0].measures[0].voices[0].beats[3].status == 2)
        #expect(score.statusBar.stringValue.hasSuffix("· Quarter rest"))
        score.cursor = onFive
        press("forwarddelete", in: window)
        #expect(fret(score, bar: 0, voice: 0, beat: 2, string: 1) == nil)
    }

    @Test func undoAndRedoByKeyAndMenu() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let score = controller.score
        let original = score.song
        score.cursor = onFive
        press("7", in: window)
        let edited = score.song
        let undo = NSMenuItem(
            title: "Undo", action: #selector(ScoreViewController.undoEdit(_:)), keyEquivalent: "z")
        let redo = NSMenuItem(
            title: "Redo", action: #selector(ScoreViewController.redoEdit(_:)), keyEquivalent: "z")
        #expect(score.validateMenuItem(undo))
        #expect(undo.title == "Undo Typing")
        #expect(!score.validateMenuItem(redo))
        #expect(redo.title == "Redo")
        // Elsewhere first, so undo has to bring the cursor back.
        score.cursor = score.cursorMap.moved(onFive, .songEnd)
        press("cmd+z", in: window)
        #expect(score.song == original)
        #expect(score.cursor == onFive)
        #expect(score.validateMenuItem(redo))
        #expect(redo.title == "Redo Typing")
        press("shift+cmd+z", in: window)
        #expect(score.song == edited)
        // The menu items do the same.
        score.undoEdit(undo)
        #expect(score.song == original)
        score.redoEdit(redo)
        #expect(score.song == edited)
    }

    @Test func aRefusedEditSaysWhyInTheStatusBar() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let score = controller.score
        let original = score.song
        score.cursor = TabCursor(bar: 0, tick: 0, string: 2, voice: 1, beat: 0)
        press("3", in: window)
        #expect(score.song == original)
        #expect(
            score.statusBar.stringValue
                == "Voice 1 already has fret 12 on this string here. Press Tab to type in that voice."
        )
        // Moving brings the usual description back.
        press("right", in: window)
        #expect(score.statusBar.stringValue.hasPrefix("Bar 1 of 89"))
    }

    /// Saving arrives in S3.3: until then edits are never marked as unsaved, macOS never offers
    /// to save, and closing the window leaves the file exactly as it was.
    @Test func editsAreNeverSavedAndClosingLeavesTheFileAlone() throws {
        let folder = try TestFiles.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let copy = folder.appendingPathComponent("soft-spot.gp5")
        try FileManager.default.copyItem(at: TestFiles.softSpot, to: copy)
        let fingerprint = try TestFiles.sha256(copy)
        let (document, controller, window) = try window(for: copy)
        controller.score.cursor = onFive
        press("1 2 down 4 delete cmd+z cmd+f 2 5 esc", in: window)
        #expect(controller.score.song != (try GP5.read(Array(Data(contentsOf: copy)))))
        #expect(!document.isDocumentEdited)
        #expect(!window.isDocumentEdited)
        document.close()
        #expect(try TestFiles.sha256(copy) == fingerprint)
    }
}
