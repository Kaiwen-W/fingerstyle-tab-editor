import Foundation
import TabRender
import Testing

@testable import TabEditor

@Suite struct LaunchOptionsTests {
    @Test func noFlagsMeansNormalLaunch() throws {
        let options = try LaunchOptions.parse(["/Applications/TabEditor"])
        #expect(options == LaunchOptions())
    }

    @Test func screenshotFlagTakesAPath() throws {
        let options = try LaunchOptions.parse(["TabEditor", "--screenshot", "/tmp/shot.png"])
        #expect(options.screenshotURL == URL(fileURLWithPath: "/tmp/shot.png"))
        #expect(options.appearance == nil)
    }

    @Test func appearanceCanBeForced() throws {
        let options = try LaunchOptions.parse([
            "TabEditor", "--screenshot", "/tmp/shot.png", "--appearance", "dark",
        ])
        #expect(options.appearance == .dark)
    }

    @Test func unrelatedArgumentsAreIgnored() throws {
        // Xcode and macOS add their own launch arguments; they must not break parsing.
        let options = try LaunchOptions.parse([
            "TabEditor", "-NSDocumentRevisionsDebugMode", "YES", "-ApplePersistenceIgnoreState",
            "YES",
        ])
        #expect(options == LaunchOptions())
    }

    @Test func screenshotWithoutPathIsAnError() {
        #expect(throws: LaunchOptions.ParseError.missingValue("--screenshot")) {
            try LaunchOptions.parse(["TabEditor", "--screenshot"])
        }
    }

    @Test func screenshotFollowedByAnotherFlagIsAnError() {
        #expect(throws: LaunchOptions.ParseError.missingValue("--screenshot")) {
            try LaunchOptions.parse(["TabEditor", "--screenshot", "--appearance", "dark"])
        }
    }

    @Test func unknownAppearanceIsAnError() {
        #expect(throws: LaunchOptions.ParseError.badAppearance("purple")) {
            try LaunchOptions.parse(["TabEditor", "--appearance", "purple"])
        }
    }

    @Test func openFlagTakesAFile() throws {
        let options = try LaunchOptions.parse([
            "TabEditor", "--screenshot", "/tmp/shot.png", "--open", "/tmp/song.gp5",
        ])
        #expect(options.openURL == URL(fileURLWithPath: "/tmp/song.gp5"))
    }

    @Test func recentFlagCanRepeat() throws {
        let options = try LaunchOptions.parse([
            "TabEditor", "--recent", "/tmp/a.gp5", "--recent", "/tmp/b.gp5",
        ])
        #expect(
            options.recentURLs == [
                URL(fileURLWithPath: "/tmp/a.gp5"), URL(fileURLWithPath: "/tmp/b.gp5"),
            ])
    }

    @Test func zoomAndJumpForScreenshots() throws {
        let options = try LaunchOptions.parse([
            "TabEditor", "--open", "/tmp/song.gp5", "--zoom", "150", "--jump", "25",
        ])
        #expect(options.zoomPercent == 150)
        #expect(options.jumpBar == 25)
    }

    @Test func zoomMustBeANumber() {
        #expect(throws: LaunchOptions.ParseError.badNumber("--zoom", "big")) {
            try LaunchOptions.parse(["TabEditor", "--zoom", "big"])
        }
        #expect(throws: LaunchOptions.ParseError.badNumber("--jump", "0")) {
            try LaunchOptions.parse(["TabEditor", "--jump", "0"])
        }
    }

    @Test func playingForScreenshots() throws {
        #expect(try LaunchOptions.parse(["--play", "12.5"]).playSeconds == 12.5)
        #expect(throws: LaunchOptions.ParseError.badTime("soon")) {
            try LaunchOptions.parse(["--play", "soon"])
        }
        #expect(try LaunchOptions.parse(["--practice"]).showsPracticeStrip)
        #expect(try !LaunchOptions.parse([]).showsPracticeStrip)
        #expect(KeyStroke(name: "shift+space") == KeyStroke(.character(" "), .shift))
    }

    @Test func exportBoxForScreenshots() throws {
        #expect(try LaunchOptions.parse(["TabEditor", "--export"]).showsExportBox)
        #expect(try !LaunchOptions.parse(["TabEditor"]).showsExportBox)
    }

    @Test func sectionsForScreenshots() throws {
        #expect(try LaunchOptions.parse(["--sections", "flow"]).sectionsRunOn)
        #expect(try !LaunchOptions.parse(["--sections", "newline"]).sectionsRunOn)
        #expect(try !LaunchOptions.parse([]).sectionsRunOn)
        #expect(throws: LaunchOptions.ParseError.badSections("both")) {
            try LaunchOptions.parse(["--sections", "both"])
        }
    }

    @Test func staffForScreenshots() throws {
        #expect(try LaunchOptions.parse(["TabEditor", "--staff"]).showsStaff)
        #expect(try !LaunchOptions.parse(["TabEditor"]).showsStaff)
    }

    @Test func rhythmStyleForScreenshots() throws {
        let options = try LaunchOptions.parse(["TabEditor", "--rhythm", "numbers"])
        #expect(options.rhythm == .onNumbers)
        #expect(throws: LaunchOptions.ParseError.badRhythm("loud")) {
            try LaunchOptions.parse(["TabEditor", "--rhythm", "loud"])
        }
    }

    @Test func barLengthStyleForScreenshots() throws {
        let options = try LaunchOptions.parse(["TabEditor", "--bar-lengths", "ruler"])
        #expect(options.barLengths == .ruler)
        #expect(throws: LaunchOptions.ParseError.badBarLengths("loud")) {
            try LaunchOptions.parse(["TabEditor", "--bar-lengths", "loud"])
        }
    }

    @Test func keysAreReadInOrderWithTheirModifiers() throws {
        let options = try LaunchOptions.parse([
            "TabEditor", "--open", "/tmp/song.gp5", "--keys", "right right opt+right",
        ])
        #expect(
            options.keys == [
                KeyStroke(.right), KeyStroke(.right), KeyStroke(.right, [.option]),
            ])
    }

    @Test func everyMoveAndGoToKeyHasAName() throws {
        let options = try LaunchOptions.parse([
            "TabEditor", "--keys",
            "left up down opt+left cmd+left cmd+right cmd+up cmd+down home end tab opt+up "
                + "opt+down opt+cmd+left cmd+opt+right pageup pagedown cmd+f cmd+b cmd+s cmd+l "
                + "return esc 5 v shift+right",
        ])
        #expect(
            options.keys == [
                KeyStroke(.left), KeyStroke(.up), KeyStroke(.down),
                KeyStroke(.left, [.option]), KeyStroke(.left, [.command]),
                KeyStroke(.right, [.command]), KeyStroke(.up, [.command]),
                KeyStroke(.down, [.command]), KeyStroke(.home), KeyStroke(.end),
                KeyStroke(.tab), KeyStroke(.up, [.option]), KeyStroke(.down, [.option]),
                KeyStroke(.left, [.option, .command]), KeyStroke(.right, [.option, .command]),
                KeyStroke(.pageUp), KeyStroke(.pageDown), KeyStroke(.character("f"), [.command]),
                KeyStroke(.character("b"), [.command]), KeyStroke(.character("s"), [.command]),
                KeyStroke(.character("l"), [.command]), KeyStroke(.returnKey),
                KeyStroke(.escape), KeyStroke(.character("5")), KeyStroke(.character("v")),
                KeyStroke(.right, [.shift]),
            ])
    }

    @Test func newShowsANewSongsWindow() throws {
        let options = try LaunchOptions.parse([
            "TabEditor", "--screenshot", "/tmp/shot.png", "--new", "--keys", "5",
        ])
        #expect(options.newSong)
        #expect(options.openURL == nil)
        #expect(options.keys == [KeyStroke(.character("5"))])
        #expect(try LaunchOptions.parse(["TabEditor"]).newSong == false)
    }

    @Test func bothDeleteKeysHaveNames() throws {
        let options = try LaunchOptions.parse(["TabEditor", "--keys", "delete forwarddelete"])
        #expect(options.keys == [KeyStroke(.delete), KeyStroke(.forwardDelete)])
    }

    @Test func unknownKeyNamesAreRefused() {
        #expect(throws: LaunchOptions.ParseError.badKey("sideways")) {
            try LaunchOptions.parse(["TabEditor", "--keys", "right sideways"])
        }
        #expect(throws: LaunchOptions.ParseError.badKey("hyper+left")) {
            try LaunchOptions.parse(["TabEditor", "--keys", "hyper+left"])
        }
        #expect(
            LaunchOptions.ParseError.badKey("sideways").description
                == "unknown key 'sideways' (use names like right, opt+left, cmd+down, tab or a "
                + "single character)")
    }

    @Test func keysWithoutNamesIsAnError() {
        #expect(throws: LaunchOptions.ParseError.missingValue("--keys")) {
            try LaunchOptions.parse(["TabEditor", "--keys"])
        }
        #expect(throws: LaunchOptions.ParseError.missingValue("--keys")) {
            try LaunchOptions.parse(["TabEditor", "--keys", "  "])
        }
    }

    @Test func openWithoutPathIsAnError() {
        #expect(throws: LaunchOptions.ParseError.missingValue("--open")) {
            try LaunchOptions.parse(["TabEditor", "--open"])
        }
    }

    @Test func askTakesAFileOfSavedAnswers() throws {
        let options = try LaunchOptions.parse(["TabEditor", "--new", "--ask", "/tmp/a.json"])
        #expect(options.askURL?.path == "/tmp/a.json")
        #expect(try LaunchOptions.parse(["TabEditor", "--new"]).askURL == nil)
        #expect(throws: LaunchOptions.ParseError.missingValue("--ask")) {
            try LaunchOptions.parse(["TabEditor", "--ask"])
        }
    }
}
