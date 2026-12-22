import Foundation
import Testing

@testable import TabKit
@testable import TabRender

/// Section names on bars (S4.2, choices C 1a 2a 3a): .gp5 section markers.
@Suite struct MarkerTests {
    private func editor(_ path: String = "gp5-examples/soft-spot.gp5") throws -> NoteEditor {
        NoteEditor(song: try GP5.read(Array(RepoFiles.data(path))), track: 0)
    }

    private func at(_ bar: Int) -> TabCursor {
        TabCursor(bar: bar, tick: 0, string: 2, voice: 0, beat: 0)
    }

    private func name(_ editor: NoteEditor, _ bar: Int) -> String? {
        editor.barSettings(at: bar)?.sectionName
    }

    @Test func aNameIsAddedChangedAndRemoved() throws {
        var editor = try editor()
        let original = editor.song
        #expect(name(editor, 0) == "Intro" && name(editor, 2) == nil)

        let added = editor.setSectionName("Verse 2", at: at(2))
        #expect(added.changed && added.message == nil && added.cursor == at(2))
        #expect(name(editor, 2) == "Verse 2")
        // Guitar Pro's own colour for a new one.
        #expect(
            editor.song.measureHeaders[2].marker
                == Marker(title: "Verse 2", color: Color(red: 255, green: 0, blue: 0)))
        #expect(editor.undoName == "Add Section Name")

        #expect(editor.setSectionName("Bridge", at: at(2)).changed)
        #expect(name(editor, 2) == "Bridge" && editor.undoName == "Change Section Name")

        #expect(editor.setSectionName("  ", at: at(2)).changed)
        #expect(editor.song == original && editor.undoName == "Remove Section Name")

        #expect(editor.undo() == at(2))
        #expect(name(editor, 2) == "Bridge")
        _ = editor.undo()
        _ = editor.undo()
        #expect(editor.song == original && editor.undoName == nil)
    }

    @Test func onlyTheNameOfItsOwnBarChanges() throws {
        var editor = try editor()
        var expected = editor.song
        let color = Color(red: 10, green: 200, blue: 30, spare: 7)
        expected.measureHeaders[8].marker?.color = color
        editor = NoteEditor(song: expected, track: 0)
        expected.measureHeaders[8].marker?.title = "Verse one"
        #expect(editor.setSectionName("Verse one", at: at(8)).changed)
        #expect(editor.song == expected)  // its colour too
    }

    @Test func theSameNameIsNoEdit() throws {
        var editor = try editor()
        #expect(!editor.setSectionName(" Intro ", at: at(0)).changed)
        #expect(!editor.setSectionName("", at: at(2)).changed)
        #expect(editor.undoName == nil)
        // A marker without words is shown as "Untitled section", which is not its text.
        var song = editor.song
        song.measureHeaders[0].marker?.title = ""
        editor = NoteEditor(song: song, track: 0)
        #expect(name(editor, 0) == "Untitled section")
        #expect(!editor.setSectionName("Untitled section", at: at(0)).changed)
        #expect(editor.setSectionName("", at: at(0)).changed)
        #expect(editor.song.measureHeaders[0].marker == nil)
    }

    @Test func spacesAroundANameGo() throws {
        var editor = try editor()
        _ = editor.setSectionName("  Verse 2 ", at: at(2))
        #expect(editor.song.measureHeaders[2].marker?.title == "Verse 2")
    }

    @Test func whatTheFileCannotHoldIsRefused() throws {
        var editor = try editor()
        let original = editor.song
        for (text, message) in [
            ("副歌 2", "“副” can't be saved in a GP5 file. The name was not changed."),
            ("Verse 🎸", "“🎸” can't be saved in a GP5 file. The name was not changed."),
            ("Verse\n2", "A section name is a single line."),
            (
                String(repeating: "a", count: 256),
                "A section name can have at most 255 characters."
            ),
        ] {
            let outcome = editor.setSectionName(text, at: at(0))
            #expect(!outcome.changed && outcome.message == message)
        }
        #expect(!editor.setSectionName("Verse", at: at(999)).changed)
        #expect(editor.song == original && editor.undoName == nil)
        #expect(editor.setSectionName(String(repeating: "é", count: 255), at: at(0)).changed)
        #expect(try GP5.read(GP5.write(editor.song)) == editor.song)
    }

    /// "é" can also be typed as an e and an accent; the file has one byte for it.
    @Test func namesAreKeptWhenSaved() throws {
        for path in RepoFiles.allFixtures {
            var editor = try editor(path)
            let last = editor.song.measureHeaders.count - 1
            #expect(editor.setSectionName("Cafe\u{301} – “fin” €", at: at(last)).changed)
            let reread = try GP5.read(GP5.write(editor.song))
            #expect(reread == editor.song, "\(path)")
            #expect(reread.measureHeaders[last].marker?.title == "Café – “fin” €")
            _ = editor.undo()
            #expect(try GP5.write(editor.song) == Array(RepoFiles.data(path)), "\(path)")
        }
    }

    // MARK: On the page

    private func layout(_ song: Song) -> TabLayout { TabLayout(song: song, track: 0, width: 760) }

    /// 1a: a named bar starts a new line, and joins the line before again without its name.
    @Test func aNamedBarStartsALineWithItsNameAbove() throws {
        var editor = try editor()
        let before = layout(editor.song)
        #expect(before.lines[0].bars.count > 2)
        _ = editor.setSectionName("Verse 2", at: at(2))
        let line = try #require(layout(editor.song).lines.first { $0.bars[0].index == 2 })
        let label = try #require(line.labels.first { $0.kind == .sectionName })
        #expect(label.text == "Verse 2" && label.frame.maxY < line.stringYs[0])
        _ = editor.setSectionName("", at: at(2))
        #expect(layout(editor.song) == before)
    }

    @Test func aPointOnANameFindsItsBar() throws {
        let layout = layout(try editor().song)
        for line in layout.lines {
            for label in line.labels {
                let middle = CGPoint(x: label.frame.midX, y: label.frame.midY)
                #expect(
                    layout.namedBar(at: middle)
                        == (label.kind == .sectionName ? line.bars[0].index : nil))
            }
        }
        #expect(layout.namedBar(at: CGPoint(x: 300, y: layout.lines[0].stringYs[2])) == nil)
    }

    @Test func theSidebarAndGoToHaveIt() throws {
        var editor = try editor()
        _ = editor.setSectionName("Solo", at: at(2))
        let sections = SongOverview(editor.song, fileName: "x").sections
        #expect(sections[1].name == "Solo" && sections[1].bar == 3)
        let found = GoTo(song: editor.song, title: "x").search("solo", in: .all).results
        #expect(found.first?.bar == 3)
    }

    // MARK: Files

    /// Both real songs with new, changed and removed names, for the other readers.
    @Test(arguments: RepoFiles.realExamples)
    func aCopyForOtherReaders(_ path: String) throws {
        let folder = RepoFiles.url("out/s42")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var editor = try editor(path)
        #expect(editor.setSectionName("S42 added é", at: at(4)).changed)
        #expect(editor.setSectionName("S42 changed", at: at(0)).changed)
        let removed = try #require(
            editor.song.measureHeaders.indices.dropFirst(5).first {
                editor.song.measureHeaders[$0].marker != nil
            })
        #expect(editor.setSectionName("", at: at(removed)).changed)
        let bytes = try GP5.write(editor.song)
        #expect(try GP5.read(bytes) == editor.song)
        try Data(bytes).write(
            to: folder.appendingPathComponent("written-" + (path as NSString).lastPathComponent))
    }
}
