import Foundation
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

    @Test func openWithoutPathIsAnError() {
        #expect(throws: LaunchOptions.ParseError.missingValue("--open")) {
            try LaunchOptions.parse(["TabEditor", "--open"])
        }
    }
}
