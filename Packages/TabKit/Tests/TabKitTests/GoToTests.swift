import Foundation
import Testing

@testable import TabKit

/// The Go to box (S3.1, ⌘F): a number goes to a bar, words find sections. Lyrics come in S4.4.
@Suite struct GoToTests {
    private func goTo() throws -> GoTo {
        let song = try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
        return GoTo(song: song, title: SongOverview(song, fileName: "soft-spot").title)
    }

    private func section(_ name: String, _ bar: Int) -> GoTo.Result {
        GoTo.Result(kind: .section, title: name, detail: nil, bar: bar)
    }

    @Test func aNumberGoesToThatBar() throws {
        let box = try goTo()
        #expect(
            box.search("5", in: .all)
                == GoTo.Outcome(results: [
                    .init(kind: .bar, title: "Bar 5", detail: "Intro", bar: 5)
                ]))
        #expect(
            box.search("bar 12", in: .all).results == [
                .init(kind: .bar, title: "Bar 12", detail: "Verse 1", bar: 12)
            ])
        #expect(box.search("89", in: .bars).results.map(\.bar) == [89])
    }

    @Test func aBarBeyondTheSongSaysHowManyThereAre() throws {
        let box = try goTo()
        let tooFar = GoTo.Outcome(
            results: [],
            message: .init(
                text: "Soft Spot has 89 bars. Try a number from 1 to 89.", isProblem: true))
        #expect(box.search("120", in: .all) == tooFar)
        #expect(box.search("0", in: .bars) == tooFar)
    }

    @Test func wordsFindSections() throws {
        let box = try goTo()
        #expect(
            box.search("ver", in: .all)
                == GoTo.Outcome(results: [section("Verse 1", 9), section("Verse 2", 41)]))
        #expect(box.search("  VERSE   2 ", in: .all).results == [section("Verse 2", 41)])
        // Names starting with the search come first, then the song's order.
        #expect(
            box.search("chorus 1", in: .all).results
                == [
                    section("Chorus 1", 25), section("Chorus 1 - reply", 33),
                    section("Pre-chorus 1", 17),
                ])
    }

    @Test func sectionsOnlyTreatsNumbersAsWords() throws {
        let box = try goTo()
        #expect(
            box.search("2", in: .sections).results
                == [
                    section("Verse 2", 41), section("Pre-chorus 2", 49), section("Chorus 2", 57),
                    section("Chorus 2 - reply", 65),
                ])
        // Nothing typed: every section.
        #expect(box.search("", in: .sections).results.count == 12)
        #expect(box.search("", in: .sections).results.first == section("Intro", 1))
    }

    @Test func barsOnlyWantsANumber() throws {
        let box = try goTo()
        #expect(
            box.search("ver", in: .bars)
                == GoTo.Outcome(
                    results: [],
                    message: .init(text: "Type a bar number from 1 to 89.", isProblem: true)))
    }

    @Test func noMatchSaysSo() throws {
        let box = try goTo()
        #expect(
            box.search("xyz", in: .all)
                == GoTo.Outcome(
                    results: [],
                    message: .init(
                        text: "Nothing matches “xyz”. Try a bar number or a section name.",
                        isProblem: true)))
        #expect(
            box.search("xyz", in: .sections).message
                == .init(text: "No sections match “xyz”.", isProblem: true))
    }

    @Test func emptySearchesAndLyricsGiveAHint() throws {
        let box = try goTo()
        #expect(
            box.search(" ", in: .all)
                == GoTo.Outcome(
                    results: [],
                    message: .init(text: "Type a bar number or a section name.", isProblem: false)))
        #expect(
            box.search("one", in: .lyrics)
                == GoTo.Outcome(
                    results: [],
                    message: .init(text: "Searching lyrics isn’t available yet.", isProblem: false))
        )
    }
}
