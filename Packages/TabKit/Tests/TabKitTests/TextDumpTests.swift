import Testing

@testable import TabKit

@Suite struct TextDumpTests {
    @Test func headerDumpShowsTheBasicsInPlainWords() throws {
        let read = try GP5.readHeader(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
        let text = TextDump.header(read)
        #expect(text.contains("Soft Spot — keshi"))
        #expect(text.contains("Guitar Pro 5.00"))
        #expect(text.contains("106 bpm"))
        #expect(text.contains("1 sharp"))
        #expect(text.contains("bars        89"))
        #expect(text.contains("lyrics      none"))
    }

    @Test func lyricsAreSummarised() throws {
        let read = try GP5.readHeader(Array(RepoFiles.data("Fixtures/generated/lyrics-thump.gp5")))
        #expect(TextDump.header(read).contains(#"lyrics      from bar 1: "one two three four"#))
    }
}
