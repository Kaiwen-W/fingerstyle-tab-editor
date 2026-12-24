import AppKit
import TabKit
import TabRender
import Testing

@testable import TabEditor

/// Tab Editor › Settings… (S7.5, C): every remembered setting on one page, with a sample beside
/// it. Each test has its own settings store and folders, never the real ones.
@MainActor
@Suite final class SettingsWindowTests {
    private let suiteName = "TabEditorTests-\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let root: URL
    private let folders: [URL]
    private let appearance: AppearanceSetting
    private let techniques: TechniqueSetting
    private let rhythm: RhythmSetting
    private let barLengths: BarLengthSetting
    private let exports: ExportSetting
    private var chosen: URL?

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suiteName))
        root = try TestFiles.temporaryFolder()
        folders = ["Downloads", "Desktop", "Documents"].map { [root] in
            root.appendingPathComponent($0)
        }
        for folder in folders {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        appearance = AppearanceSetting(defaults: defaults)
        techniques = TechniqueSetting(defaults: defaults)
        rhythm = RhythmSetting(defaults: defaults)
        barLengths = BarLengthSetting(defaults: defaults)
        exports = ExportSetting(defaults: defaults)
    }

    private func tidy() {
        try? FileManager.default.removeItem(at: root)
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func settings() throws -> SettingsWindowController {
        let settings = SettingsWindowController(
            appearance: appearance, techniques: techniques, rhythm: rhythm, barLengths: barLengths,
            exports: exports,
            place: ExportPlace(
                folder: folders[0], reveal: { _ in }, open: { _ in }, common: folders,
                choose: { [weak self] _, _, done in done(self?.chosen) }))
        try #require(settings.window).layoutIfNeeded()
        return settings
    }

    private func buttons(
        _ row: SettingsWindowController.Row, _ settings: SettingsWindowController
    ) throws -> [NSButton] {
        try #require(settings.choices[row], "\(row)")
    }

    private func isOn(_ buttons: [NSButton]) -> [Bool] { buttons.map { $0.state == .on } }

    private func pick(_ title: String, in settings: SettingsWindowController) throws {
        let menu = try #require(settings.folderPopUp.menu)
        menu.performActionForItem(at: try #require(menu.items.firstIndex { $0.title == title }))
    }

    @Test func everySettingIsThereInTheWordsOfTheMenus() throws {
        defer { tidy() }
        let settings = try settings()
        #expect(settings.window?.title == "Settings")
        #expect(settings.appearanceTiles.map(\.title) == ["Match System", "Light", "Dark"])
        #expect(try buttons(.show, settings).map(\.title) == ["Tab", "Staff + Tab"])
        #expect(
            try buttons(.rhythm, settings).map(\.title)
                == RhythmStyle.allCases.map(DocumentWindowController.title(of:)))
        #expect(
            try buttons(.newSections, settings).map(\.title)
                == ["Start on a new line", "Run on in the same line"])
        #expect(try buttons(.barLengths, settings).map(\.title) == ["Quiet", "Beat Ruler"])
        #expect(try buttons(.hits, settings).map(\.title) == ["Full words", "Boxed initials"])
        #expect(
            try buttons(.guitarHits, settings).map(\.title)
                == ["Shapes", "Letters in a ring", "Words"])
        #expect(try isOn(buttons(.guitarHits, settings)) == [false, true, false])
        #expect(settings.fingeringBox.title == "Show fingering on tab")
        #expect(settings.dynamicsBox.title == "Show dynamics")
        #expect(
            settings.folderPopUp.itemTitles
                == ["Downloads", "Desktop", "Documents", "", "Other Folder…"])
        // As the app starts.
        #expect(isOn(settings.appearanceTiles) == [true, false, false])
        #expect(try isOn(buttons(.show, settings)) == [true, false])
        #expect(try isOn(buttons(.rhythm, settings)) == [false, true, false])
        #expect(try isOn(buttons(.newSections, settings)) == [true, false])
        #expect(try isOn(buttons(.barLengths, settings)) == [true, false])
        #expect(try isOn(buttons(.hits, settings)) == [true, false])
        #expect(settings.fingeringBox.state == .off)
        #expect(settings.dynamicsBox.state == .on)
        #expect(settings.folderPopUp.titleOfSelectedItem == "Downloads")
    }

    /// A click changes the setting at once, and the sample with it.
    @Test func everyControlChangesItsSettingAndTheSample() throws {
        defer { tidy() }
        let settings = try settings()
        let sample = settings.sample
        func click(_ button: NSButton, changesSample: Bool = true) {
            let before = sample.layout
            button.performClick(nil)
            #expect((sample.layout != before) == changesSample, "\(button.title)")
        }
        click(try buttons(.rhythm, settings)[0])
        #expect(rhythm.style == .underTab && sample.rhythm == .underTab)
        click(try buttons(.newSections, settings)[1])
        #expect(techniques.sectionsRunOn)
        click(try buttons(.barLengths, settings)[1])
        #expect(barLengths.style == .ruler && sample.barRuler != nil)
        click(try buttons(.barLengths, settings)[0])
        #expect(barLengths.style == .quiet && sample.barRuler == nil)
        #expect(sample.barFlags.count == 1)
        click(try buttons(.hits, settings)[1])
        #expect(techniques.boxedHits)
        for (index, look) in [(0, HitLook.shapes), (2, .words), (1, .letters)] {
            click(try buttons(.guitarHits, settings)[index])
            #expect(techniques.hitLook == look && sample.tabStyle.hitLook == look)
        }
        click(settings.fingeringBox)
        #expect(techniques.showTabFingering)
        click(settings.dynamicsBox)
        #expect(!techniques.showDynamics && settings.dynamicsBox.state == .off)
        #expect(sample.layout.lines.allSatisfy { $0.dynamics.isEmpty })
        click(settings.dynamicsBox)
        #expect(techniques.showDynamics)
        click(try buttons(.show, settings)[1])
        #expect(techniques.showStaff && sample.layout.lines.allSatisfy { $0.staff != nil })
        click(settings.appearanceTiles[2], changesSample: false)
        #expect(appearance.style == .dark)
        #expect(isOn(settings.appearanceTiles) == [false, false, true])
        #expect(try isOn(buttons(.show, settings)) == [false, true])
        #expect(try isOn(buttons(.newSections, settings)) == [false, true])
        // Clicking the one that is on leaves it on.
        settings.appearanceTiles[2].performClick(nil)
        #expect(
            isOn(settings.appearanceTiles) == [false, false, true] && appearance.style == .dark)
    }

    /// The menus and buttons stay, and this window always agrees with them.
    @Test func itFollowsChangesMadeElsewhere() throws {
        defer { tidy() }
        let settings = try settings()
        appearance.style = .light
        techniques.showTabFingering = true
        techniques.showDynamics = false
        techniques.boxedHits = true
        techniques.hitLook = .words
        techniques.sectionsRunOn = true
        rhythm.style = .onNumbers
        barLengths.style = .ruler
        exports.folder = folders[1]
        #expect(isOn(settings.appearanceTiles) == [false, true, false])
        #expect(settings.fingeringBox.state == .on)
        #expect(settings.dynamicsBox.state == .off)
        #expect(try isOn(buttons(.hits, settings)) == [false, true])
        #expect(try isOn(buttons(.guitarHits, settings)) == [false, false, true])
        #expect(try isOn(buttons(.newSections, settings)) == [false, true])
        #expect(try isOn(buttons(.rhythm, settings)) == [false, false, true])
        #expect(try isOn(buttons(.barLengths, settings)) == [false, true])
        #expect(settings.folderPopUp.titleOfSelectedItem == "Desktop")
        #expect(settings.sample.rhythm == .onNumbers)
        #expect(settings.sample.tabStyle == techniques.style)
    }

    @Test func anOpenSongFollowsAtOnce() throws {
        defer { tidy() }
        let document = try TabDocument(
            contentsOf: TestFiles.softSpot, ofType: TabDocument.typeIdentifier)
        let song = DocumentWindowController(
            song: try #require(document.song), overview: try #require(document.overview),
            fileName: "", rhythm: rhythm, techniques: techniques, barLengths: barLengths)
        document.addWindowController(song)
        defer { document.close() }
        let settings = try settings()
        try buttons(.show, settings)[1].performClick(nil)
        #expect(song.staffControl.selectedSegment == 1 && song.score.tabStyle.showNotation)
        try buttons(.barLengths, settings)[1].performClick(nil)
        #expect(song.score.barLengths == .ruler)
        #expect(!document.isDocumentEdited)
    }

    /// The staff shows the rhythm itself, as in the menu and the toolbar.
    @Test func rhythmRestsWhileTheStaffShows() throws {
        defer { tidy() }
        let settings = try settings()
        let rhythms = try buttons(.rhythm, settings)
        #expect(rhythms.allSatisfy(\.isEnabled) && settings.rhythmNote.isHidden)
        techniques.showStaff = true
        #expect(rhythms.allSatisfy { !$0.isEnabled } && !settings.rhythmNote.isHidden)
        #expect(settings.rhythmNote.stringValue == "The staff shows the rhythm itself.")
        #expect(isOn(rhythms) == [false, true, false])
        techniques.showStaff = false
        #expect(rhythms.allSatisfy(\.isEnabled) && settings.rhythmNote.isHidden)
    }

    @Test func theFolderForPDFsCanBeChosen() throws {
        defer { tidy() }
        let settings = try settings()
        try pick("Documents", in: settings)
        #expect(exports.folder?.path == folders[2].path)
        // Cancelled: as it was.
        try pick("Other Folder…", in: settings)
        #expect(exports.folder?.path == folders[2].path)
        #expect(settings.folderPopUp.titleOfSelectedItem == "Documents")
        let tabs = root.appendingPathComponent("Guitar tabs")
        try FileManager.default.createDirectory(at: tabs, withIntermediateDirectories: true)
        chosen = tabs
        try pick("Other Folder…", in: settings)
        #expect(exports.folder?.path == tabs.path)
        #expect(settings.folderPopUp.titleOfSelectedItem == "Guitar tabs")
        #expect(try self.settings().folderPopUp.titleOfSelectedItem == "Guitar tabs")
    }

    /// The whole sample can be seen whatever is chosen. Pictures for review (out/ isn't in git).
    @Test func theSampleFitsWhateverIsChosen() throws {
        defer { tidy() }
        let settings = try settings()
        let window = try #require(settings.window)
        let frame = try #require(settings.sample.superview)
        #expect(
            frame.hitTest(NSPoint(x: frame.frame.midX, y: frame.frame.midY)) !== settings.sample)
        window.layoutIfNeeded()
        let size = window.frame.size
        for staff in [false, true] {
            for (runOn, ruler) in [(false, false), (true, false), (false, true), (true, true)] {
                for style in RhythmStyle.allCases {
                    techniques.showStaff = staff
                    techniques.sectionsRunOn = runOn
                    techniques.showTabFingering = runOn
                    techniques.boxedHits = ruler
                    techniques.hitLook = runOn ? .words : .letters
                    barLengths.style = ruler ? .ruler : .quiet
                    rhythm.style = style
                    window.layoutIfNeeded()
                    #expect(window.frame.size == size, "the window never jumps")
                    let lines = settings.sample.layout.lines
                    let bottom = try #require(lines.last).top + (lines.last?.height ?? 0)
                    let place = frame.convert(
                        settings.sample.pageRect(CGRect(x: 0, y: bottom, width: 1, height: 0)),
                        from: settings.sample)
                    let room = frame.isFlipped ? frame.bounds.maxY - place.maxY : place.minY
                    #expect(
                        room >= 0, "staff \(staff), running on \(runOn), ruler \(ruler), \(style)")
                }
            }
            for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                window.appearance = NSAppearance(named: look)
                rhythm.style = .aboveAndBelow
                techniques.sectionsRunOn = false
                techniques.showTabFingering = staff
                barLengths.style = .quiet
                techniques.boxedHits = false
                techniques.hitLook = .letters
                try WindowSnapshot.write(
                    window,
                    to: TestFiles.url("out/s75/settings-\(staff ? "staff" : "tab")-\(name).png"))
            }
            // Every other choice.
            techniques.sectionsRunOn = true
            techniques.showTabFingering = true
            techniques.boxedHits = true
            techniques.hitLook = .words
            barLengths.style = .ruler
            rhythm.style = .underTab
            try WindowSnapshot.write(
                window, to: TestFiles.url("out/s75/settings-\(staff ? "staff" : "tab")-other.png"))
        }
    }

    /// The song's menus go on working beside it, and asking again brings back the same window.
    @Test func theAppOpensOneSettingsWindow() throws {
        defer { tidy() }
        let delegate = try #require(NSApp.delegate as? AppDelegate)
        delegate.showSettings(nil)
        let first = try #require(delegate.settingsWindow)
        defer { first.close() }
        #expect(first.window?.isVisible == true && first.window?.canBecomeMain == false)
        #expect(first.window?.canBecomeKey == true)
        first.close()
        delegate.showSettings(nil)
        #expect(delegate.settingsWindow === first && first.window?.isVisible == true)
    }
}
