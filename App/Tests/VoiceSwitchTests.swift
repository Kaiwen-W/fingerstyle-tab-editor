import AppKit
import TabKit
import Testing

@testable import TabEditor

/// The Melody | Thumb switch in the status bar, the Note menu's voice items, and writing a thumb
/// part with the keyboard (S3.6).
@MainActor
@Suite struct VoiceSwitchTests {
    /// A new song's window with a melody of crotchets: 0 2 3 5.
    private func window() throws -> (TabDocument, ScoreViewController, NSWindow) {
        let document = try TabDocument(type: TabDocument.typeIdentifier)
        document.makeWindowControllers()
        let controller = try #require(document.windowControllers.first as? DocumentWindowController)
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        controller.score.animatesScrolling = false
        press("0 opt+3 right 2 right 3 right 5", in: window)
        controller.score.cursor = controller.score.cursorMap.start
        return (document, controller.score, window)
    }

    private func press(_ names: String, in window: NSWindow) {
        KeyReplay.press(
            names.split(separator: " ").compactMap { KeyStroke(name: String($0)) }, in: window)
    }

    private func beats(_ score: ScoreViewController, voice: Int) -> [Beat] {
        score.song.tracks[0].measures[0].voices[voice].beats
    }

    @Test func aMelodyAndAThumbPartAreWrittenWithTheKeyboard() throws {
        let (document, score, window) = try window()
        defer { document.close() }
        #expect(beats(score, voice: 0).map { $0.notes.first?.value?.fret } == [0, 2, 3, 5])
        press("opt+down down down down down down right right 3", in: window)
        let thumb = beats(score, voice: 1)
        #expect(thumb.map(\.status) == [2, nil, 2])
        #expect(thumb.dropFirst().first?.notes.first?.string == 6)
        #expect(beats(score, voice: 0).count == 4)
    }

    @Test func theSwitchShowsTheVoiceAndFollowsTheKeys() throws {
        let (document, score, window) = try window()
        defer { document.close() }
        let voices = score.voiceSwitch
        #expect(voices.isDescendant(of: score.view))
        #expect((0..<voices.segmentCount).map(voices.label(forSegment:)) == ["Melody", "Thumb"])
        #expect(voices.selectedSegment == 0)
        press("tab", in: window)
        #expect(voices.selectedSegment == 1)
        press("down right", in: window)
        #expect(voices.selectedSegment == 1)
        press("opt+up", in: window)
        #expect(voices.selectedSegment == 0)
        // Left of the words, on the same line, and it never overlaps them.
        window.layoutIfNeeded()
        let words = score.statusBar.convert(score.statusBar.bounds, to: nil)
        let frame = voices.convert(voices.bounds, to: nil)
        #expect(frame.maxX < words.minX)
        #expect(abs(frame.midY - words.midY) < 3)
    }

    @Test func clickingTheSwitchChangesTheVoiceAndKeepsTheKeyboardOnTheTab() throws {
        let (document, score, window) = try window()
        defer { document.close() }
        press("right", in: window)
        let voices = score.voiceSwitch
        voices.selectedSegment = 1
        voices.sendAction(voices.action, to: voices.target)
        #expect(score.cursor.voice == 1)
        #expect(score.cursor.tick == 960)
        #expect(window.firstResponder === score.scoreView)
        // Keys still go to the tab.
        press("tab", in: window)
        #expect(score.cursor.voice == 0)
    }

    @Test func theNoteMenuChoosesTheVoiceAndTicksIt() throws {
        let (document, score, _) = try window()
        defer { document.close() }
        let menu = try #require(MainMenu.make().items.first { $0.title == "Note" }?.submenu)
        let wanted: [(String, NSEvent.ModifierFlags)] = [
            ("Melody Voice", .option), ("Thumb Voice", .option), ("Other Voice", []),
        ]
        let items = wanted.compactMap { name, _ in menu.item(withTitle: name) }
        try #require(items.count == 3)
        #expect(items.map(\.keyEquivalentModifierMask) == wanted.map(\.1))
        #expect(items.allSatisfy { !$0.keyEquivalent.isEmpty })
        func choose(_ item: NSMenuItem) { _ = score.perform(item.action, with: item) }
        choose(items[1])
        #expect(score.cursor.voice == 1)
        #expect(score.validateMenuItem(items[1]))
        #expect(score.validateMenuItem(items[0]))
        #expect(items[1].state == .on && items[0].state == .off)
        choose(items[2])
        #expect(score.cursor.voice == 0)
        choose(items[1])
        choose(items[0])
        #expect(score.cursor.voice == 0)
    }

    @Test func theCursorIsDrawnAtTheFreePlace() throws {
        let (document, score, window) = try window()
        defer { document.close() }
        // Only the melody's first note is left: the free place is after it.
        press("shift+delete shift+delete shift+delete", in: window)
        score.cursor = score.cursorMap.start
        let onNote = try #require(score.scoreView.cursorFrame)
        press("right", in: window)
        #expect(score.cursor.beat == nil)
        let free = try #require(score.scoreView.cursorFrame)
        #expect(free.minX > onNote.maxX - 4)
    }
}
