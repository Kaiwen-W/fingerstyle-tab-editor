import AppKit
import Testing

@testable import TabEditor

/// The menu bar: File › Open…, Open Recent, Close; View › Show Sidebar.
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

    @Test func viewMenuTogglesTheSidebar() throws {
        let toggle = try item("View", "Show Sidebar")
        #expect(toggle.action == #selector(NSSplitViewController.toggleSidebar(_:)))
        #expect(toggle.keyEquivalent == "s")
        #expect(toggle.keyEquivalentModifierMask == [.control, .command])
    }

    @Test func quitIsInTheAppMenu() throws {
        let appMenu = try #require(menu.items.first?.submenu)
        let quit = try #require(appMenu.items.first { $0.title == "Quit Tab Editor" })
        #expect(quit.keyEquivalent == "q")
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
