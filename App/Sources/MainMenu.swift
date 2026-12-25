import AppKit
import TabRender

/// The menu bar: Tirando, File, Edit, Note, Technique, Bar, Play, View,
/// Window.
@MainActor
enum MainMenu {
    static func make() -> NSMenu {
        let main = NSMenu()
        for menu in [
            appMenu(), fileMenu(), editMenu(), NoteMenu.make(), TechniqueMenu.make(),
            BarMenu.make(), PlayMenu.make(), viewMenu(), windowMenu(),
        ] {
            let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
            item.submenu = menu
            main.addItem(item)
        }
        return main
    }

    private static func appMenu() -> NSMenu {
        let menu = NSMenu(title: "Tirando")
        menu.addItem(
            withTitle: "About Tirando",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Settings…", action: #selector(AppDelegate.showSettings(_:)),
            keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Hide Tirando", action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h")
        menu.addItem(
            withTitle: "Hide Others",
            action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h"
        ).keyEquivalentModifierMask = [.option, .command]
        menu.addItem(
            withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)),
            keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Quit Tirando", action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        return menu
    }

    private static func fileMenu() -> NSMenu {
        let menu = NSMenu(title: "File")
        menu.addItem(
            withTitle: "New", action: #selector(NSDocumentController.newDocument(_:)),
            keyEquivalent: "n")
        menu.addItem(
            withTitle: "Open…", action: #selector(NSDocumentController.openDocument(_:)),
            keyEquivalent: "o")
        menu.addItem(withTitle: "Open Recent", action: nil, keyEquivalent: "").submenu =
            RecentMenu.make()
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Save", action: #selector(NSDocument.save(_:)), keyEquivalent: "s")
        menu.addItem(
            withTitle: "Save As…", action: #selector(NSDocument.saveAs(_:)), keyEquivalent: "s"
        ).keyEquivalentModifierMask = [.shift, .command]
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Export as PDF…",
            action: #selector(DocumentWindowController.exportPDF(_:)), keyEquivalent: "e"
        ).keyEquivalentModifierMask = [.shift, .command]
        return menu
    }

    /// Undo and Redo take their names from the edit ("Undo Typing"); the song window sets them.
    private static func editMenu() -> NSMenu {
        let menu = NSMenu(title: "Edit")
        menu.addItem(
            withTitle: "Undo", action: #selector(ScoreViewController.undoEdit(_:)),
            keyEquivalent: "z")
        menu.addItem(
            withTitle: "Redo", action: #selector(ScoreViewController.redoEdit(_:)),
            keyEquivalent: "z"
        ).keyEquivalentModifierMask = [.shift, .command]
        menu.addItem(.separator())
        // The usual actions, so text fields answer them too.
        for (title, action, key) in [
            ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
            ("Paste", #selector(NSText.paste(_:)), "v"),
        ] {
            menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        }
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Select Bar", action: #selector(ScoreViewController.selectBar(_:)),
            keyEquivalent: "b")
        menu.addItem(
            withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        return menu
    }

    private static func viewMenu() -> NSMenu {
        let menu = NSMenu(title: "View")
        // The split view renames this to "Hide Sidebar" while the sidebar shows.
        menu.addItem(
            withTitle: "Show Sidebar", action: #selector(NSSplitViewController.toggleSidebar(_:)),
            keyEquivalent: "s"
        ).keyEquivalentModifierMask = [.control, .command]
        menu.addItem(
            withTitle: "Ask About This Song",
            action: #selector(DocumentWindowController.showAsk(_:)), keyEquivalent: "j")
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Show Staff Above Tab",
            action: #selector(DocumentWindowController.toggleStaff(_:)), keyEquivalent: "n"
        ).keyEquivalentModifierMask = [.shift, .command]
        menu.addItem(.separator())
        let rhythm = NSMenu(title: "Rhythm")
        for (index, style) in RhythmStyle.allCases.enumerated() {
            rhythm.addItem(
                withTitle: DocumentWindowController.title(of: style),
                action: #selector(DocumentWindowController.setRhythmStyle(_:)),
                keyEquivalent: "\(index + 1)"
            ).tag = index
        }
        menu.addItem(withTitle: "Rhythm", action: nil, keyEquivalent: "").submenu = rhythm
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "New Sections"))
        for (tag, title) in DocumentWindowController.newSectionTitles.enumerated() {
            menu.addItem(
                withTitle: title, action: #selector(DocumentWindowController.setNewSections(_:)),
                keyEquivalent: ""
            ).tag = tag
        }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Bar Lengths"))
        for (tag, style) in BarLengthStyle.allCases.enumerated() {
            menu.addItem(
                withTitle: style.title,
                action: #selector(DocumentWindowController.setBarLengthStyle(_:)),
                keyEquivalent: ""
            ).tag = tag
        }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Tap, Slap & Pop"))
        for (tag, title) in DocumentWindowController.hitTitles.enumerated() {
            menu.addItem(
                withTitle: title, action: #selector(DocumentWindowController.setHitStyle(_:)),
                keyEquivalent: ""
            ).tag = tag
        }
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Show Dynamics",
            action: #selector(DocumentWindowController.toggleDynamics(_:)), keyEquivalent: "")
        menu.addItem(
            withTitle: "Show Fingering on Tab",
            action: #selector(DocumentWindowController.toggleTabFingering(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        let appearance = NSMenu(title: "Appearance")
        for (tag, style) in AppearanceStyle.allCases.enumerated() {
            appearance.addItem(
                withTitle: style.title, action: #selector(AppDelegate.setAppearanceStyle(_:)),
                keyEquivalent: ""
            ).tag = tag
        }
        menu.addItem(withTitle: "Appearance", action: nil, keyEquivalent: "").submenu = appearance
        menu.addItem(.separator())
        let zoomIn = #selector(DocumentWindowController.zoomIn(_:))
        menu.addItem(withTitle: "Zoom In", action: zoomIn, keyEquivalent: "+")
        // ⌘= does the same, so ⌘+ works without Shift.
        let alternate = menu.addItem(withTitle: "Zoom In", action: zoomIn, keyEquivalent: "=")
        alternate.isHidden = true
        alternate.allowsKeyEquivalentWhenHidden = true
        menu.addItem(
            withTitle: "Zoom Out", action: #selector(DocumentWindowController.zoomOut(_:)),
            keyEquivalent: "-")
        menu.addItem(
            withTitle: "Actual Size", action: #selector(DocumentWindowController.actualSize(_:)),
            keyEquivalent: "0")
        return menu
    }

    private static func windowMenu() -> NSMenu {
        let menu = NSMenu(title: "Window")
        menu.addItem(
            withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)),
            keyEquivalent: "m")
        menu.addItem(
            withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)),
            keyEquivalent: "")
        return menu
    }
}

/// File › Open Recent, rebuilt from the system's recent-files list each time it opens.
@MainActor
final class RecentMenu: NSObject, NSMenuDelegate {
    private static let shared = RecentMenu()

    static func make() -> NSMenu {
        let menu = NSMenu(title: "Open Recent")
        menu.delegate = shared
        return menu
    }

    /// One item per file, then Clear Menu (greyed out when there's nothing to clear).
    static func fill(_ menu: NSMenu, with urls: [URL]) {
        menu.removeAllItems()
        for url in urls {
            let item = NSMenuItem(
                title: url.lastPathComponent, action: #selector(openRecent(_:)), keyEquivalent: "")
            item.target = shared
            item.representedObject = url
            menu.addItem(item)
        }
        if !urls.isEmpty { menu.addItem(.separator()) }
        let clear = NSMenuItem(
            title: "Clear Menu", action: urls.isEmpty ? nil : #selector(clearRecent(_:)),
            keyEquivalent: "")
        clear.target = shared
        menu.addItem(clear)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        Self.fill(menu, with: NSDocumentController.shared.recentDocumentURLs)
    }

    @objc private func openRecent(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        TabDocumentController.open(url)
    }

    @objc private func clearRecent(_ sender: Any?) {
        NSDocumentController.shared.clearRecentDocuments(sender)
    }
}
