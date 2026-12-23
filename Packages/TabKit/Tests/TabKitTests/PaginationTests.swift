import CoreGraphics
import Foundation
import Testing

@testable import TabKit
@testable import TabRender

/// A song on pages (S7.1, look A with 1a 2a 3a, and sections on new lines or running on).
@Suite struct PaginationTests {
    private static let softSpot = "gp5-examples/soft-spot.gp5"
    private static let noPunctuation = "gp5-examples/no-punctuation.gp5"
    private static let songs = [softSpot, noPunctuation]
    /// Points in a millimetre.
    private let mm: CGFloat = 72 / 25.4

    private func file(_ path: String) throws -> Song {
        try GP5.read(Array(RepoFiles.data(path)))
    }

    private func pages(
        _ song: Song, staff: Bool = true, newLines: Bool = true
    ) -> PageLayout {
        var style = TabStyle.standard
        style.showNotation = staff
        style.sectionsStartLines = newLines
        return PageLayout(
            song: song, track: 0, fileName: "File name", style: style, rhythm: .aboveAndBelow)
    }

    private func words(_ page: PageLayout.Page?, _ role: PageLayout.Words.Role) -> [String] {
        (page?.words ?? []).filter { $0.role == role }.map(\.text)
    }

    // MARK: Paper

    @Test func thePaperIsTheSongsOwn() throws {
        var song = try file(Self.softSpot)
        let a4 = pages(song)
        #expect(abs(a4.size.width - 210 * mm) < 0.01 && abs(a4.size.height - 297 * mm) < 0.01)
        #expect(abs(a4.content.minX - 10 * mm) < 0.01 && abs(a4.content.minY - 12 * mm) < 0.01)
        #expect(abs(a4.content.maxX - 200 * mm) < 0.01 && abs(a4.content.maxY - 285 * mm) < 0.01)
        song.header.pageSetup.width = 216
        song.header.pageSetup.height = 279
        song.header.pageSetup.marginLeft = 20
        let letter = pages(song)
        #expect(abs(letter.size.width - 216 * mm) < 0.01)
        #expect(abs(letter.size.height - 279 * mm) < 0.01)
        #expect(abs(letter.content.minX - 20 * mm) < 0.01)
    }

    /// A damaged file can hold any numbers.
    private static let impossible: [(Int32, Int32, Int32)] = [
        (0, 0, 10), (-210, 297, 10), (.max, .max, 10), (210, 297, 150),
    ]

    @Test(arguments: impossible)
    func impossiblePaperBecomesA4(width: Int32, height: Int32, margin: Int32) throws {
        var song = try file("Fixtures/generated/structure.gp5")
        song.header.pageSetup.width = width
        song.header.pageSetup.height = height
        song.header.pageSetup.marginLeft = margin
        song.header.pageSetup.marginRight = margin
        let layout = pages(song)
        #expect(abs(layout.size.width - 210 * mm) < 0.01)
        #expect(abs(layout.size.height - 297 * mm) < 0.01)
        #expect(abs(layout.content.minX - 10 * mm) < 0.01)
        #expect(!layout.pages.isEmpty)
    }

    // MARK: Lines on pages

    @Test(arguments: songs, [true, false])
    func everyLineIsWholeAndInOrder(path: String, staff: Bool) throws {
        let song = try file(path)
        for newLines in [true, false] {
            let layout = pages(song, staff: staff, newLines: newLines)
            #expect(layout.scale == 0.65)
            #expect(abs(layout.music.width * layout.scale - layout.content.width) < 0.01)
            #expect(
                layout.pages.flatMap(\.lines).map(\.index) == Array(layout.music.lines.indices))
            #expect(
                layout.music.lines.flatMap(\.bars).map(\.index)
                    == Array(song.measureHeaders.indices))
            for page in layout.pages {
                let number = try #require(page.words.first { $0.role == .pageNumber })
                let above = page.words.filter { $0.role != .pageNumber }.map(\.frame.maxY).max()
                var bottom = above ?? layout.content.minY
                for line in page.lines {
                    let height = layout.music.lines[line.index].height * layout.scale
                    #expect(abs(line.frame.height - height) < 0.01)
                    #expect(line.frame.minY >= bottom - 0.01)
                    bottom = line.frame.maxY
                }
                #expect(bottom <= number.frame.minY + 0.01)
                #expect(number.frame.maxY <= layout.content.maxY + 0.01)
            }
        }
    }

    @Test(arguments: [
        (softSpot, true, 6), (softSpot, false, 5), (noPunctuation, true, 8),
        (noPunctuation, false, 5), ("Fixtures/generated/new-song.gp5", true, 1),
    ])
    func numberOfPages(path: String, staff: Bool, count: Int) throws {
        #expect(pages(try file(path), staff: staff).pages.count == count)
    }

    @Test(arguments: songs)
    func linesAreSpreadDownEveryPageButTheLast(path: String) throws {
        let layout = pages(try file(path))
        try #require(layout.pages.count > 2)
        let bottom = try #require(layout.pages[0].lines.last).frame.maxY
        for (number, page) in layout.pages.enumerated() {
            let gaps = zip(page.lines, page.lines.dropFirst()).map {
                $1.frame.minY - $0.frame.maxY
            }
            let first = try #require(gaps.first)
            #expect(gaps.allSatisfy { abs($0 - first) < 0.01 })
            if number == layout.pages.count - 1 {
                #expect(abs(first) < 0.01)
            } else {
                #expect(abs(try #require(page.lines.last).frame.maxY - bottom) < 0.01)
            }
        }
    }

    /// On very small paper the music shrinks rather than being cut.
    @Test func aLineTallerThanThePageShrinks() throws {
        var song = try file("Fixtures/generated/structure.gp5")
        song.header.pageSetup.width = 200
        song.header.pageSetup.height = 62
        let layout = pages(song)
        #expect(layout.scale < 0.65 && layout.scale > 0.1)
        #expect(layout.pages.flatMap(\.lines).count == layout.music.lines.count)
        for line in layout.pages.flatMap(\.lines) {
            #expect(line.frame.maxY <= layout.content.maxY)
        }
    }

    // MARK: Words

    @Test func theTitleBlockIsOnPageOne() throws {
        let layout = pages(try file(Self.softSpot))
        let first = layout.pages.first
        #expect(words(first, .title) == ["Soft Spot"])
        #expect(words(first, .subtitle) == ["Fingerstyle  /  capo 4"])
        #expect(words(first, .artist) == ["keshi"])
        #expect(words(first, .tuning) == ["Standard tuning · Capo 4"])
        #expect(words(first, .credit) == ["Music by keshi"])
        for (number, page) in layout.pages.enumerated() {
            #expect(words(page, .pageNumber) == ["Page \(number + 1)/6"])
            if number > 0 { #expect(page.words.count == 1) }
        }
        for item in first?.words ?? [] {
            let (left, right) = (layout.content.minX, layout.content.maxX)
            switch item.role {
            case .tuning: #expect(abs(item.frame.minX - left) < 0.01)
            case .credit: #expect(abs(item.frame.maxX - right) < 0.01)
            default: #expect(abs(item.frame.midX - layout.size.width / 2) < 0.01)
            }
        }
    }

    @Test func wordsTheSongDoesNotHaveLeaveNoGap() throws {
        var song = try file(Self.softSpot)
        let full = pages(song)
        song.header.title = " "
        song.header.subtitle = ""
        song.header.artist = ""
        song.header.music = ""
        let bare = pages(song)
        #expect(words(bare.pages.first, .title) == ["File name"])
        #expect(bare.pages.first?.words.map(\.role) == [.title, .tuning, .pageNumber])
        let (before, after) = (full.pages.first?.lines.first, bare.pages.first?.lines.first)
        #expect(try #require(after).frame.minY < (try #require(before)).frame.minY - 20)
    }

    @Test func creditsNameWhoWroteWhat() throws {
        var song = try file(Self.softSpot)
        song.header.words = "Ann"
        #expect(words(pages(song).pages.first, .credit) == ["Words by Ann", "Music by keshi"])
        song.header.words = "keshi"
        #expect(words(pages(song).pages.first, .credit) == ["Words & Music by keshi"])
        song.header.music = ""
        #expect(words(pages(song).pages.first, .credit) == ["Words by keshi"])
    }

    @Test func longWordsAreMadeSmallerToFit() throws {
        var song = try file(Self.softSpot)
        song.header.title = String(repeating: "A very long title ", count: 8)
        song.header.music = String(repeating: "Somebody & ", count: 12) + "keshi"
        let layout = pages(song)
        let all = try #require(layout.pages.first).words
        #expect(all.count == 6)
        for item in all {
            #expect(item.frame.minX >= layout.content.minX - 0.01, "\(item.role)")
            #expect(item.frame.maxX <= layout.content.maxX + 0.01, "\(item.role)")
        }
        for (index, item) in all.enumerated() {
            #expect(!all[(index + 1)...].contains { $0.frame.intersects(item.frame) })
        }
    }

    // MARK: Sections

    private func sectionBars(_ song: Song) -> Set<Int> {
        Set(song.measureHeaders.indices.filter { song.measureHeaders[$0].marker != nil })
    }

    @Test(arguments: songs)
    func sectionsStartLinesUnlessTheyRunOn(path: String) throws {
        let song = try file(path)
        let sections = sectionBars(song)
        #expect(TabStyle.standard.sectionsStartLines)
        let separate = pages(song).music.lines
        #expect(sections.isSubset(of: separate.compactMap(\.bars.first?.index)))
        let running = pages(song, newLines: false).music.lines
        #expect(!sections.isSubset(of: running.compactMap(\.bars.first?.index)))
        #expect(running.count <= separate.count)
    }

    /// Running on, a line is as full as its bars allow: no two neighbours would fit in one, and
    /// no short line is left in the middle.
    @Test(arguments: songs, [true, false])
    func runningOnFillsEveryLine(path: String, staff: Bool) throws {
        let layout = pages(try file(path), staff: staff, newLines: false).music
        for line in layout.lines.dropLast() {
            #expect(abs(line.staffRight - layout.width) < 0.6, "bar \(line.bars[0].index + 1)")
        }
    }

    /// In the middle of a line a section's name has room: nothing in its row touches it, and it
    /// ends before the edge of the page.
    @Test(arguments: songs, [true, false])
    func sectionNamesHaveRoom(path: String, staff: Bool) throws {
        var song = try file(path)
        for index in song.measureHeaders.indices.dropFirst(5) where index % 3 == 0 {
            song.measureHeaders[index].marker = song.measureHeaders[0].marker
            song.measureHeaders[index].marker?.title = "A section with quite a long name"
        }
        let layout = pages(song, staff: staff, newLines: false).music
        var names = 0
        for line in layout.lines {
            let row = line.labels.filter { $0.kind != .stringName }
            for (index, label) in row.enumerated() {
                #expect(!row[(index + 1)...].contains { $0.frame.intersects(label.frame) })
                #expect(label.frame.maxX <= layout.width)
                if label.kind == .sectionName { names += 1 }
            }
        }
        #expect(names == sectionBars(song).count)
    }

    // MARK: PDF

    @Test func thePDFHasEveryPageAtItsSize() throws {
        let layout = pages(try file(Self.softSpot))
        let data = try #require(PageDrawing.pdf(layout, title: "Soft Spot"))
        let provider = try #require(CGDataProvider(data: data as CFData))
        let document = try #require(CGPDFDocument(provider))
        #expect(document.numberOfPages == 6)
        for number in 1...6 {
            let box = try #require(document.page(at: number)).getBoxRect(.mediaBox)
            #expect(abs(box.width - layout.size.width) < 0.01)
            #expect(abs(box.height - layout.size.height) < 0.01)
        }
        var title: CGPDFStringRef?
        let info = try #require(document.info)
        #expect(CGPDFDictionaryGetString(info, "Title", &title))
        let text = title.flatMap { CGPDFStringCopyTextString($0) }
        #expect(text as String? == "Soft Spot")
    }

    // MARK: Pictures

    @Test(arguments: [
        ("pdf-page", softSpot, true, true, 0), ("pdf-page-tab", softSpot, false, true, 0),
        ("pdf-page-running-on", noPunctuation, true, false, 1),
    ])
    func pageSnapshot(
        name: String, path: String, staff: Bool, newLines: Bool, page: Int
    ) throws {
        let layout = pages(try file(path), staff: staff, newLines: newLines)
        try Snapshot.check(try #require(PageDrawing.image(layout, page: page)), named: name)
    }
}
