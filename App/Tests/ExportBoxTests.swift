import AppKit
import PDFKit
import TabKit
import TabRender
import Testing

@testable import TabEditor

/// File › Export as PDF… (S7.2: A, 1a 2a 3b; where it is saved: A, 1b). Each test has its own settings store and its own
/// folder in place of Downloads, never the real ones.
@MainActor
@Suite final class ExportBoxTests {
    private let suiteName = "TabEditorTests-\(UUID().uuidString)"
    private let root: URL
    private let downloads: URL
    private let desktop: URL
    private let documentsFolder: URL
    private let defaults: UserDefaults
    private var documents: [TabDocument] = []
    private var revealed: [URL] = []
    private var opened: [URL] = []
    /// What the Mac's folder chooser answers in this test.
    private var chosen: URL?
    private var askedFrom: [URL] = []

    init() throws {
        root = try TestFiles.temporaryFolder()
        downloads = root.appendingPathComponent("Downloads")
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: false)
        desktop = try Self.folder("Desktop", in: root)
        documentsFolder = try Self.folder("Documents", in: root)
        defaults = try #require(UserDefaults(suiteName: suiteName))
    }

    /// At the end of every test, before the next one starts.
    private func tidy() {
        for document in documents { document.close() }
        try? FileManager.default.removeItem(at: root)
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func open(
        _ url: URL = TestFiles.noPunctuation, staff: Bool = false
    ) throws -> DocumentWindowController {
        let document = try TabDocument(contentsOf: url, ofType: TabDocument.typeIdentifier)
        documents.append(document)
        let techniques = TechniqueSetting(defaults: defaults)
        techniques.showStaff = staff
        let controller = DocumentWindowController(
            song: try #require(document.song), overview: try #require(document.overview),
            fileName: url.lastPathComponent, rhythm: RhythmSetting(defaults: defaults),
            techniques: techniques, exports: ExportSetting(defaults: defaults))
        controller.score.onSongChange = { [weak document] in document?.songChanged(to: $0) }
        controller.exportPlace = ExportPlace(
            folder: downloads, reveal: { [weak self] in self?.revealed.append($0) },
            open: { [weak self] in self?.opened.append($0) },
            common: [downloads, desktop, documentsFolder],
            choose: { [weak self] _, folder, done in
                self?.askedFrom.append(folder)
                done(self?.chosen)
            })
        document.addWindowController(controller)
        controller.window?.layoutIfNeeded()
        return controller
    }

    private func box(_ controller: DocumentWindowController) throws -> ExportBox {
        controller.exportPDF(nil)
        let box = try #require(controller.exportBox, "the box is open")
        // The Mac gives a sheet its Return key only while it is the front window, which a test's
        // window never is.
        box.window.becomeKey()
        box.window.layoutIfNeeded()
        return box
    }

    private static func folder(_ name: String, in root: URL) throws -> URL {
        let folder = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func pick(_ title: String, in box: ExportBox) throws {
        let menu = try #require(box.folderPopUp.menu)
        menu.performActionForItem(at: try #require(menu.items.firstIndex { $0.title == title }))
    }

    private func names(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    private func files() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: downloads.path).sorted()
    }

    private func pdf(_ name: String) throws -> PDFDocument {
        try #require(PDFDocument(url: downloads.appendingPathComponent(name)))
    }

    private func messageButtons(_ controller: DocumentWindowController) -> [NSButton] {
        controller.score.messageButtons.arrangedSubviews.compactMap { $0 as? NSButton }
    }

    // MARK: The box

    @Test func theBoxShowsTheFirstPageAndWhereTheFileGoes() throws {
        defer { tidy() }
        let controller = try open(staff: true)
        let box = try box(controller)
        #expect(controller.window?.attachedSheet === box.window)
        #expect(box.pageLabel.stringValue == "Page 1 of 8")
        #expect(box.fileLabel.stringValue == "No Punctuation.pdf")
        #expect(box.newLineButton.title == "Start on a new line")
        #expect(box.runOnButton.title == "Run on in the same line")
        #expect(box.newLineButton.state == .on && box.runOnButton.state == .off)
        #expect(box.staffSwitch.selectedSegment == 1)
        #expect(box.errorLabel.isHidden)
        #expect(box.preview.image != nil)
        #expect(box.exportButton.keyEquivalent == "\r")
        #expect(box.cancelButton.keyEquivalent == "\u{1b}")
        #expect(try files().isEmpty)
    }

    @Test func theArrowsTurnThePages() throws {
        defer { tidy() }
        let box = try box(try open(staff: true))
        #expect(!box.previousButton.isEnabled && box.nextButton.isEnabled)
        let first = box.preview.image?.tiffRepresentation
        box.nextButton.performClick(nil)
        #expect(box.pageLabel.stringValue == "Page 2 of 8")
        #expect(box.previousButton.isEnabled)
        #expect(box.preview.image?.tiffRepresentation != first)
        for _ in 3...8 { box.nextButton.performClick(nil) }
        #expect(box.pageLabel.stringValue == "Page 8 of 8")
        #expect(!box.nextButton.isEnabled)
        // Six pages with the sections running on, so there is no page 8 to stay on.
        box.runOnButton.performClick(nil)
        #expect(box.pageLabel.stringValue == "Page 6 of 6")
        box.previousButton.performClick(nil)
        #expect(box.pageLabel.stringValue == "Page 5 of 6")
    }

    /// 3b: for this PDF only.
    @Test func theStaffChoiceStartsAsTheWindowIsAndLeavesItAlone() throws {
        defer { tidy() }
        let controller = try open(staff: false)
        let box = try box(controller)
        #expect(box.staffSwitch.selectedSegment == 0)
        #expect(box.pageLabel.stringValue == "Page 1 of 5")
        let layout = controller.score.scoreView.layout
        box.staffSwitch.selectedSegment = 1
        box.staffSwitch.sendAction(box.staffSwitch.action, to: box.staffSwitch.target)
        #expect(box.pageLabel.stringValue == "Page 1 of 8")
        box.exportButton.performClick(nil)
        #expect(try pdf("No Punctuation.pdf").pageCount == 8)
        #expect(controller.score.scoreView.layout == layout)
        #expect(controller.staffControl.selectedSegment == 0)
        #expect(!TechniqueSetting(defaults: defaults).showStaff)
        // The next one starts as the window is again.
        #expect(try self.box(controller).staffSwitch.selectedSegment == 0)
    }

    /// S7.3, 1a: it starts as the window is, and a change is for this PDF only.
    @Test func theSectionChoiceStartsAsTheWindowIsAndLeavesItAlone() throws {
        defer { tidy() }
        let controller = try open(staff: true)
        var box = try box(controller)
        #expect(box.newLineButton.state == .on)
        box.runOnButton.performClick(nil)
        #expect(box.newLineButton.state == .off && box.runOnButton.state == .on)
        box.exportButton.performClick(nil)
        #expect(try pdf("No Punctuation.pdf").pageCount == 6)
        #expect(!TechniqueSetting(defaults: defaults).sectionsRunOn)
        #expect(controller.score.tabStyle.sectionsStartLines)
        box = try self.box(controller)
        #expect(box.newLineButton.state == .on)
        #expect(box.pageLabel.stringValue == "Page 1 of 8")
        box.cancelButton.performClick(nil)
        // The window running on, the box starts so too.
        controller.score.tabStyle.sectionsStartLines = false
        box = try self.box(controller)
        #expect(box.newLineButton.state == .off && box.runOnButton.state == .on)
        #expect(box.pageLabel.stringValue == "Page 1 of 6")
        box.newLineButton.performClick(nil)
        box.exportButton.performClick(nil)
        #expect(try pdf("No Punctuation 2.pdf").pageCount == 8)
        #expect(!controller.score.tabStyle.sectionsStartLines)
    }

    @Test func cancelAndEscSaveNothing() throws {
        defer { tidy() }
        let controller = try open()
        try box(controller).cancelButton.performClick(nil)
        #expect(controller.exportBox == nil && controller.window?.attachedSheet == nil)
        let box = try box(controller)
        KeyReplay.press([try #require(KeyStroke(name: "esc"))], in: box.window)
        #expect(controller.exportBox == nil)
        #expect(try files().isEmpty)
        #expect(controller.score.statusBar.stringValue.hasPrefix("Bar 1 of 83"))
    }

    @Test func theMenuItemRestsWhileTheBoxIsOpen() throws {
        defer { tidy() }
        let controller = try open()
        let item = NSMenuItem(
            title: "", action: #selector(DocumentWindowController.exportPDF(_:)), keyEquivalent: "")
        #expect(controller.validateMenuItem(item))
        let first = try box(controller)
        #expect(!controller.validateMenuItem(item))
        controller.exportPDF(nil)
        #expect(controller.exportBox === first)
    }

    /// A box left behind would keep the keyboard from the other songs.
    @Test func theBoxGoesWhenItsSongIsClosed() throws {
        defer { tidy() }
        let controller = try open()
        let box = try box(controller)
        #expect(box.window.isVisible)
        try #require(controller.document as? TabDocument).close()
        #expect(!box.window.isVisible)
        #expect(controller.exportBox == nil)
    }

    // MARK: Exporting

    @Test func returnExportsAndTheMessageOffersTheFile() throws {
        defer { tidy() }
        let controller = try open(staff: true)
        #expect(controller.score.messageButtons.isHidden)
        let box = try box(controller)
        KeyReplay.press([try #require(KeyStroke(name: "return"))], in: box.window)
        #expect(controller.exportBox == nil && controller.window?.attachedSheet == nil)
        #expect(try files() == ["No Punctuation.pdf"])
        #expect(try pdf("No Punctuation.pdf").pageCount == 8)
        #expect(
            controller.score.statusBar.stringValue == "Saved No Punctuation.pdf to Downloads")
        let buttons = messageButtons(controller)
        #expect(!controller.score.messageButtons.isHidden)
        #expect(buttons.map(\.title) == ["Show in Finder", "Open"])
        // Pictures of the message for review (out/ is not in git).
        let window = try #require(controller.window)
        for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            window.appearance = NSAppearance(named: look)
            controller.score.scoreView.isActive = true
            try WindowSnapshot.write(window, to: TestFiles.url("out/s72/message-\(name).png"))
        }
        for button in buttons { button.performClick(nil) }
        let file = downloads.appendingPathComponent("No Punctuation.pdf").path
        #expect(revealed.map(\.path) == [file] && opened.map(\.path) == [file])
        // Moving on takes the message away, buttons and all.
        controller.score.cursor = controller.score.cursorMap.moved(
            controller.score.cursor, .nextMoment)
        #expect(controller.score.messageButtons.isHidden)
        #expect(controller.score.statusBar.stringValue.hasPrefix("Bar 1 of 83"))
    }

    @Test func theMessageGoesAwayByItself() async throws {
        defer { tidy() }
        let controller = try open()
        controller.score.showMessage(
            "Saved", seconds: 0.05, buttons: [.init(title: "Open", action: {})])
        #expect(!controller.score.messageButtons.isHidden)
        for _ in 0..<100 where !controller.score.messageButtons.isHidden {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(controller.score.messageButtons.isHidden)
        #expect(controller.score.statusBar.stringValue.hasPrefix("Bar 1 of 83"))
    }

    @Test func aFileThatIsGoneIsNotOpened() throws {
        defer { tidy() }
        let controller = try open()
        try box(controller).exportButton.performClick(nil)
        let buttons = messageButtons(controller)
        try FileManager.default.removeItem(
            at: downloads.appendingPathComponent("No Punctuation.pdf"))
        try #require(buttons.last).performClick(nil)
        #expect(opened.isEmpty)
        #expect(
            controller.score.statusBar.stringValue
                == "No Punctuation.pdf isn’t in Downloads any more")
        #expect(controller.score.messageButtons.isHidden)
    }

    @Test func aSecondPDFGetsItsOwnName() throws {
        defer { tidy() }
        let controller = try open()
        try box(controller).exportButton.performClick(nil)
        let first = try TestFiles.sha256(downloads.appendingPathComponent("No Punctuation.pdf"))
        let box = try box(controller)
        #expect(box.fileLabel.stringValue == "No Punctuation 2.pdf")
        box.exportButton.performClick(nil)
        #expect(try files() == ["No Punctuation 2.pdf", "No Punctuation.pdf"])
        #expect(
            try TestFiles.sha256(downloads.appendingPathComponent("No Punctuation.pdf")) == first)
        #expect(
            controller.score.statusBar.stringValue == "Saved No Punctuation 2.pdf to Downloads")
    }

    /// Changes not saved yet are in the PDF; the song, its file and its undo list stay as they are.
    @Test func thePDFHasTheUnsavedChangesAndTheSongStaysAsItIs() throws {
        defer { tidy() }
        let hash = try TestFiles.sha256(TestFiles.noPunctuation)
        let controller = try open()
        let window = try #require(controller.window)
        KeyReplay.press(
            [try #require(KeyStroke(name: "1")), try #require(KeyStroke(name: "7"))], in: window)
        let song = controller.score.song
        let document = try #require(controller.document as? TabDocument)
        #expect(document.isDocumentEdited)
        try box(controller).exportButton.performClick(nil)
        let text = try #require(pdf("No Punctuation.pdf").page(at: 0)?.string)
        #expect(text.contains("17"))
        #expect(controller.score.song == song && document.isDocumentEdited)
        #expect(try TestFiles.sha256(TestFiles.noPunctuation) == hash)
        controller.score.undoEdit(nil)
        #expect(!document.isDocumentEdited)
    }

    @Test func aNewSongIsUntitled() throws {
        defer { tidy() }
        let document = try TabDocument(type: TabDocument.typeIdentifier)
        documents.append(document)
        let controller = DocumentWindowController(
            song: try #require(document.song), overview: try #require(document.overview),
            fileName: "", rhythm: RhythmSetting(defaults: defaults),
            techniques: TechniqueSetting(defaults: defaults),
            exports: ExportSetting(defaults: defaults))
        controller.exportPlace.folder = downloads
        document.addWindowController(controller)
        let box = try box(controller)
        #expect(box.fileLabel.stringValue == "Untitled.pdf")
        #expect(box.pageLabel.stringValue == "Page 1 of 1")
        #expect(!box.previousButton.isEnabled && !box.nextButton.isEnabled)
    }

    /// The box stays open with the reason, so nothing has to be chosen again.
    @Test func whenItCannotBeSavedTheBoxSaysWhy() throws {
        defer { tidy() }
        let controller = try open(staff: true)
        let box = try box(controller)
        box.runOnButton.performClick(nil)
        try FileManager.default.removeItem(at: downloads)
        box.exportButton.performClick(nil)
        #expect(controller.exportBox === box)
        #expect(!box.errorLabel.isHidden)
        #expect(
            box.errorLabel.stringValue
                == "The PDF wasn’t saved: the Downloads folder can’t be found.")
        #expect(ExportSetting(defaults: defaults).folder == nil)
        for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            box.window.appearance = NSAppearance(named: look)
            try WindowSnapshot.write(box.window, to: TestFiles.url("out/s72/error-\(name).png"))
        }
        // Once it can be saved, Export works from the same box.
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: false)
        box.exportButton.performClick(nil)
        #expect(controller.exportBox == nil)
        #expect(try files() == ["No Punctuation.pdf"])
    }

    @Test func aFolderItMayNotUseIsExplainedByTheAppsName() throws {
        let files = FileManager.default
        try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: downloads.path)
        defer {
            try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: downloads.path)
            tidy()
        }
        let box = try box(try open())
        box.exportButton.performClick(nil)
        #expect(
            box.errorLabel.stringValue
                == "The PDF wasn’t saved: Tirando isn’t allowed to save in Downloads.")
    }

    // MARK: Where it is saved

    private let usual = ["Downloads", "Desktop", "Documents", "", "Other Folder…"]

    @Test func theMenuOffersTheUsualFoldersAndStartsOnDownloads() throws {
        defer { tidy() }
        let box = try box(try open())
        #expect(box.folderPopUp.itemTitles == usual)
        #expect(box.folderPopUp.titleOfSelectedItem == "Downloads")
        #expect(box.fileLabel.stringValue == "No Punctuation.pdf")
    }

    @Test func anotherFolderIsUsedAndRememberedForAllSongs() throws {
        defer { tidy() }
        try Data("mine".utf8).write(to: desktop.appendingPathComponent("No Punctuation.pdf"))
        let controller = try open()
        let box = try box(controller)
        try pick("Desktop", in: box)
        #expect(box.folderPopUp.titleOfSelectedItem == "Desktop")
        #expect(box.fileLabel.stringValue == "No Punctuation 2.pdf")
        box.exportButton.performClick(nil)
        #expect(try names(in: desktop) == ["No Punctuation 2.pdf", "No Punctuation.pdf"])
        #expect(
            try Data(contentsOf: desktop.appendingPathComponent("No Punctuation.pdf"))
                == Data("mine".utf8))
        #expect(try files().isEmpty)
        #expect(
            controller.score.statusBar.stringValue == "Saved No Punctuation 2.pdf to Desktop")
        try #require(messageButtons(controller).last).performClick(nil)
        #expect(opened.map(\.lastPathComponent) == ["No Punctuation 2.pdf"])
        let other = try self.box(try open(TestFiles.softSpot))
        #expect(other.folderPopUp.titleOfSelectedItem == "Desktop")
    }

    @Test func cancellingForgetsTheFolder() throws {
        defer { tidy() }
        let controller = try open()
        let first = try box(controller)
        try pick("Documents", in: first)
        first.cancelButton.performClick(nil)
        #expect(try box(controller).folderPopUp.titleOfSelectedItem == "Downloads")
    }

    /// Other Folder… opens the Mac's chooser; the folder joins the menu, also next time.
    @Test func otherFolderAsksAndJoinsTheMenu() throws {
        defer { tidy() }
        let tabs = try Self.folder("Guitar tabs", in: root)
        let controller = try open()
        var box = try box(controller)
        try pick("Desktop", in: box)
        // Cancelled: as it was.
        try pick("Other Folder…", in: box)
        #expect(askedFrom.map(\.path) == [desktop.path])
        #expect(box.folderPopUp.titleOfSelectedItem == "Desktop")
        #expect(box.folderPopUp.itemTitles == usual)
        chosen = tabs
        try pick("Other Folder…", in: box)
        let withTabs = ["Downloads", "Desktop", "Documents", "Guitar tabs", "", "Other Folder…"]
        #expect(box.folderPopUp.itemTitles == withTabs)
        #expect(box.folderPopUp.titleOfSelectedItem == "Guitar tabs")
        // Pictures for review (out/ is not in git).
        for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            box.window.appearance = NSAppearance(named: look)
            try WindowSnapshot.write(box.window, to: TestFiles.url("out/s72b/folder-\(name).png"))
        }
        // Still offered after looking at another one.
        try pick("Downloads", in: box)
        try pick("Guitar tabs", in: box)
        box.exportButton.performClick(nil)
        #expect(try names(in: tabs) == ["No Punctuation.pdf"])
        #expect(
            controller.score.statusBar.stringValue == "Saved No Punctuation.pdf to Guitar tabs")
        box = try self.box(controller)
        #expect(box.folderPopUp.itemTitles == withTabs)
        #expect(box.folderPopUp.titleOfSelectedItem == "Guitar tabs")
        #expect(box.fileLabel.stringValue == "No Punctuation 2.pdf")
    }

    /// A folder of your own that is also called Desktop isn't taken for the Mac's.
    @Test func foldersWithTheSameNameStayApart() throws {
        defer { tidy() }
        let mine = try Self.folder("Mine/Desktop", in: root)
        let box = try box(try open())
        chosen = mine
        try pick("Other Folder…", in: box)
        #expect(box.folderPopUp.indexOfSelectedItem == 3)
        box.exportButton.performClick(nil)
        #expect(try names(in: mine) == ["No Punctuation.pdf"])
        #expect(try names(in: desktop).isEmpty)
    }

    @Test func aRememberedFolderThatIsGoneMeansDownloads() throws {
        defer { tidy() }
        let tabs = try Self.folder("Guitar tabs", in: root)
        ExportSetting(defaults: defaults).folder = tabs
        #expect(ExportSetting(defaults: defaults).folder?.path == tabs.path)
        let controller = try open()
        try FileManager.default.removeItem(at: tabs)
        var box = try box(controller)
        #expect(box.folderPopUp.titleOfSelectedItem == "Downloads")
        #expect(box.folderPopUp.itemTitles == usual)
        box.cancelButton.performClick(nil)
        // A file in its place is no folder either.
        try Data().write(to: tabs)
        box = try self.box(controller)
        #expect(box.folderPopUp.titleOfSelectedItem == "Downloads")
    }

    /// The reason names the folder, and picking another takes the reason away.
    @Test func aFolderThatGoesWhileTheBoxIsOpenIsNamed() throws {
        defer { tidy() }
        let controller = try open()
        let box = try box(controller)
        try pick("Desktop", in: box)
        try FileManager.default.removeItem(at: desktop)
        box.exportButton.performClick(nil)
        #expect(
            box.errorLabel.stringValue == "The PDF wasn’t saved: the Desktop folder can’t be found."
        )
        #expect(ExportSetting(defaults: defaults).folder == nil)
        try pick("Documents", in: box)
        #expect(box.errorLabel.isHidden)
        box.exportButton.performClick(nil)
        #expect(try names(in: documentsFolder) == ["No Punctuation.pdf"])
    }
}
