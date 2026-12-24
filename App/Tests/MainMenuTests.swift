import AppKit
import Testing

@testable import TabEditor

/// The menu bar: File › New, Open…, Open Recent, Close, Save, Save As…; Edit › Undo, Redo;
/// View › Show Sidebar, zoom.
@MainActor
@Suite struct MainMenuTests {
    private let menu = MainMenu.make()

    private func item(_ menuTitle: String, _ title: String) throws -> NSMenuItem {
        let submenu = try #require(menu.items.first { $0.title == menuTitle }?.submenu)
        return try #require(submenu.items.first { $0.title == title }, "\(menuTitle) › \(title)")
    }

    @Test func fileMenu() throws {
        let open = try item("File", "Open…")
        #expect(open.action == #selector(NSDocumentController.openDocument(_:)))
        #expect(open.keyEquivalent == "o")
        #expect(open.keyEquivalentModifierMask == .command)
        #expect(try item("File", "Open Recent").submenu != nil)
        let close = try item("File", "Close")
        #expect(close.action == #selector(NSWindow.performClose(_:)))
        #expect(close.keyEquivalent == "w")
    }

    @Test func fileMenuMakesAndSavesSongs() throws {
        let file = try #require(menu.items.first { $0.title == "File" }?.submenu)
        #expect(
            file.items.map(\.title)
                == [
                    "New", "Open…", "Open Recent", "", "Close", "", "Save", "Save As…", "",
                    "Export as PDF…",
                ])
        let new = try item("File", "New")
        #expect(new.action == #selector(NSDocumentController.newDocument(_:)))
        #expect(new.keyEquivalent == "n")
        #expect(new.keyEquivalentModifierMask == .command)
        let save = try item("File", "Save")
        #expect(save.action == #selector(NSDocument.save(_:)))
        #expect(save.keyEquivalent == "s")
        #expect(save.keyEquivalentModifierMask == .command)
        let saveAs = try item("File", "Save As…")
        #expect(saveAs.action == #selector(NSDocument.saveAs(_:)))
        #expect(saveAs.keyEquivalent == "s")
        #expect(saveAs.keyEquivalentModifierMask == [.shift, .command])
        let export = try item("File", "Export as PDF…")
        #expect(export.action == #selector(DocumentWindowController.exportPDF(_:)))
        #expect(export.keyEquivalent == "e")
        #expect(export.keyEquivalentModifierMask == [.shift, .command])
    }

    @Test func editMenuUndoesAndRedoes() throws {
        #expect(
            menu.items.map(\.title) == [
                "Tirando", "File", "Edit", "Note", "Technique", "Bar", "Play", "View", "Window",
            ])
        let undo = try item("Edit", "Undo")
        #expect(undo.action == #selector(ScoreViewController.undoEdit(_:)))
        #expect(undo.keyEquivalent == "z")
        #expect(undo.keyEquivalentModifierMask == .command)
        let redo = try item("Edit", "Redo")
        #expect(redo.action == #selector(ScoreViewController.redoEdit(_:)))
        #expect(redo.keyEquivalent == "z")
        #expect(redo.keyEquivalentModifierMask == [.shift, .command])
    }

    /// The usual actions, so text fields answer them too (S3.9).
    @Test func editMenuCopiesAndSelects() throws {
        for (title, action, key) in [
            ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
            ("Paste", #selector(NSText.paste(_:)), "v"),
            ("Select All", #selector(NSText.selectAll(_:)), "a"),
            ("Select Bar", #selector(ScoreViewController.selectBar(_:)), "b"),
        ] {
            let item = try item("Edit", title)
            #expect(item.action == action && item.keyEquivalent == key)
            #expect(item.keyEquivalentModifierMask == .command)
        }
    }

    @Test func viewMenuTogglesTheSidebar() throws {
        let toggle = try item("View", "Show Sidebar")
        #expect(toggle.action == #selector(NSSplitViewController.toggleSidebar(_:)))
        #expect(toggle.keyEquivalent == "s")
        #expect(toggle.keyEquivalentModifierMask == [.control, .command])
    }

    @Test func viewMenuZooms() throws {
        let zoomIn = try item("View", "Zoom In")
        #expect(zoomIn.action == #selector(DocumentWindowController.zoomIn(_:)))
        #expect(zoomIn.keyEquivalent == "+")
        #expect(zoomIn.keyEquivalentModifierMask == .command)
        let zoomOut = try item("View", "Zoom Out")
        #expect(zoomOut.action == #selector(DocumentWindowController.zoomOut(_:)))
        #expect(zoomOut.keyEquivalent == "-")
        let actual = try item("View", "Actual Size")
        #expect(actual.action == #selector(DocumentWindowController.actualSize(_:)))
        #expect(actual.keyEquivalent == "0")
        // ⌘= also zooms in, so Shift isn't needed for ⌘+.
        let view = try #require(menu.items.first { $0.title == "View" }?.submenu)
        let alternate = try #require(view.items.first { $0.keyEquivalent == "=" })
        #expect(alternate.action == zoomIn.action)
        #expect(alternate.isHidden && alternate.allowsKeyEquivalentWhenHidden)
    }

    @Test func viewMenuSwitchesTheRhythmStyle() throws {
        let rhythm = try #require(try item("View", "Rhythm").submenu)
        #expect(
            rhythm.items.map(\.title)
                == ["One Line Under the Tab", "Melody Above, Thumb Below", "Stems on the Numbers"])
        #expect(rhythm.items.map(\.keyEquivalent) == ["1", "2", "3"])
        #expect(rhythm.items.map(\.tag) == [0, 1, 2])
        #expect(
            rhythm.items.allSatisfy {
                $0.action == #selector(DocumentWindowController.setRhythmStyle(_:))
                    && $0.keyEquivalentModifierMask == .command
            })
    }

    @Test func viewMenuOffersBothHitStyles() throws {
        let heading = try item("View", "Tap, Slap & Pop")
        #expect(heading.isSectionHeader)
        let words = try item("View", "Full words")
        let initials = try item("View", "Boxed initials")
        #expect(words.action != nil && words.action == initials.action)
        #expect(words.tag != initials.tag)
    }

    @Test func quitIsInTheAppMenu() throws {
        let appMenu = try #require(menu.items.first?.submenu)
        let quit = try #require(appMenu.items.first { $0.title == "Quit Tirando" })
        #expect(quit.keyEquivalent == "q")
        #expect(appMenu.items.contains { $0.title == "Hide Tirando" })
        #expect(appMenu.items.prefix(4).map(\.title) == ["About Tirando", "", "Settings…", ""])
        let settings = appMenu.items[2]
        #expect(settings.action == #selector(AppDelegate.showSettings(_:)))
        #expect(settings.keyEquivalent == "," && settings.keyEquivalentModifierMask == .command)
    }

    @Test func openRecentListsRecentFilesThenClearMenu() throws {
        let recent = NSMenu()
        RecentMenu.fill(recent, with: [TestFiles.softSpot, TestFiles.noPunctuation])
        try #require(
            recent.items.map(\.title) == ["soft-spot.gp5", "no-punctuation.gp5", "", "Clear Menu"])
        #expect(recent.items[0].representedObject as? URL == TestFiles.softSpot)
        #expect(recent.items[2].isSeparatorItem)
    }

    @Test func openRecentWithNothingRecent() throws {
        let recent = NSMenu()
        RecentMenu.fill(recent, with: [])
        try #require(recent.items.map(\.title) == ["Clear Menu"])
        #expect(recent.items[0].action == nil)  // greyed out
    }
}
