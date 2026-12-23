import CoreGraphics
import CoreText
import TabKit

/// A song on sheets of paper (S7.1), as plain data: which lines of music are on which page, where,
/// and the words around them. In points from the page's top left corner, y down.
public struct PageLayout: Sendable, Equatable {
    public struct Words: Sendable, Equatable {
        public enum Role: Sendable, Equatable {
            case title, subtitle, artist, tuning, credit, pageNumber
        }

        public var role: Role
        public var text: String
        public var fontSize: CGFloat
        /// Its bottom edge is the baseline.
        public var frame: CGRect
    }

    public struct PlacedLine: Sendable, Equatable {
        /// Position in `music.lines`.
        public var index: Int
        public var frame: CGRect
    }

    public struct Page: Sendable, Equatable {
        public var words: [Words] = []
        public var lines: [PlacedLine] = []
    }

    public var size: CGSize = .zero
    /// The page without its margins.
    public var content: CGRect = .zero
    /// The music's size compared with the window's at 100%.
    public var scale: CGFloat = 1
    public var music: TabLayout
    public var pages: [Page] = []

    /// Room kept at the bottom of every page for its number.
    private static let numberRoom: CGFloat = 16

    public init(
        song: Song, track: Int, fileName: String, style: TabStyle = .standard,
        rhythm: RhythmStyle? = nil
    ) {
        let paper = Self.paper(song.header.pageSetup)
        (size, content) = (paper.size, paper.content)
        let full = content.height - Self.numberRoom
        var scale: CGFloat = 0.65
        func layout(at scale: CGFloat) -> TabLayout {
            TabLayout(
                song: song, track: track, width: paper.content.width / scale, style: style,
                rhythm: rhythm)
        }
        var music = layout(at: scale)
        // On very small paper, smaller music rather than a line that is cut off.
        while let tallest = music.lines.map(\.height).max(), tallest * scale > full, scale > 0.1 {
            scale *= 0.9
            music = layout(at: scale)
        }
        (self.scale, self.music) = (scale, music)

        let overview = SongOverview(song, fileName: fileName)
        let tuning = overview.guitarTracks.first { $0.trackIndex == track }?.tuningLine ?? ""
        let block = Self.titleBlock(
            song.header, title: overview.title, tuning: tuning, in: content)
        pages = [Page(words: block.words)]
        var room = content.maxY - Self.numberRoom - block.bottom
        var top = block.bottom
        for (index, line) in music.lines.enumerated() {
            let height = line.height * scale
            if height > room {
                spread(page: pages.count - 1)
                pages.append(Page())
                (top, room) = (content.minY, full)
            }
            pages[pages.count - 1].lines.append(
                .init(
                    index: index,
                    frame: CGRect(x: content.minX, y: top, width: content.width, height: height)))
            top += height
            room -= height
        }
        for number in pages.indices {
            pages[number].words.append(
                Self.words(
                    .pageNumber, "Page \(number + 1)/\(pages.count)", size: 9.5,
                    baseline: content.maxY, align: 0.5, in: content))
        }
    }

    /// Shares the room left at the bottom of a page between its lines.
    private mutating func spread(page: Int) {
        guard pages[page].lines.count > 1, let last = pages[page].lines.last else { return }
        let left = content.maxY - Self.numberRoom - last.frame.maxY
        let gap = left / CGFloat(pages[page].lines.count - 1)
        for position in pages[page].lines.indices {
            pages[page].lines[position].frame.origin.y += CGFloat(position) * gap
        }
    }

    // MARK: Paper

    /// The song's own paper and margins, stored in millimetres; A4 with margins of 10 where they
    /// make no sense (a damaged file can hold any numbers).
    private static func paper(_ setup: PageSetup) -> (size: CGSize, content: CGRect) {
        let mm: CGFloat = 72 / 25.4
        func paper(
            _ width: Int32, _ height: Int32, left: Int32, right: Int32, top: Int32, bottom: Int32
        ) -> (size: CGSize, content: CGRect) {
            let size = CGSize(width: CGFloat(width) * mm, height: CGFloat(height) * mm)
            let content = CGRect(
                x: CGFloat(left) * mm, y: CGFloat(top) * mm,
                width: size.width - (CGFloat(left) + CGFloat(right)) * mm,
                height: size.height - (CGFloat(top) + CGFloat(bottom)) * mm)
            return (size, content)
        }
        let margins = [setup.marginLeft, setup.marginRight, setup.marginTop, setup.marginBottom]
        let sizes: ClosedRange<Int32> = 50...1200
        if sizes.contains(setup.width), sizes.contains(setup.height),
            margins.allSatisfy({ (0...1200).contains($0) })
        {
            let own = paper(
                setup.width, setup.height, left: setup.marginLeft, right: setup.marginRight,
                top: setup.marginTop, bottom: setup.marginBottom)
            // The width and height of a CGRect are never negative: check the sums themselves.
            let isWide = own.size.width - (own.content.minX + CGFloat(setup.marginRight) * mm) > 100
            let isHigh =
                own.size.height - (own.content.minY + CGFloat(setup.marginBottom) * mm) > 100
            if isWide && isHigh { return own }
        }
        return paper(210, 297, left: 10, right: 10, top: 10, bottom: 10)
    }

    // MARK: Words

    /// The title, subtitle and artist in the middle, then the tuning on the left with the credits
    /// on the right. What the song doesn't have takes no room.
    private static func titleBlock(
        _ header: SongHeader, title: String, tuning: String, in content: CGRect
    ) -> (words: [Words], bottom: CGFloat) {
        var baseline = content.minY
        var words: [Words] = []
        let middle: [(Words.Role, String, CGFloat, CGFloat)] = [
            (.title, title, 26, 22), (.subtitle, header.subtitle.trimmed, 13, 18),
            (.artist, header.artist.trimmed, 12, 17),
        ]
        for (role, text, size, step) in middle where !text.isEmpty {
            baseline += step
            words.append(
                Self.words(role, text, size: size, baseline: baseline, align: 0.5, in: content))
        }
        // Side by side, neither longer than half the page.
        let half = content.width / 2 - 8
        if !tuning.isEmpty {
            words.append(
                Self.words(
                    .tuning, tuning, size: 10.5, baseline: baseline + 21, align: 0, in: content,
                    widest: half))
        }
        let credits = Self.credits(header)
        for (row, credit) in credits.enumerated() {
            words.append(
                Self.words(
                    .credit, credit, size: 10.5, baseline: baseline + 21 + CGFloat(row) * 12.5,
                    align: 1, in: content, widest: half))
        }
        let rows = max(tuning.isEmpty ? 0 : 1, credits.count)
        if rows > 0 { baseline += 21 + CGFloat(rows - 1) * 12.5 }
        return (words, baseline + 14)
    }

    private static func credits(_ header: SongHeader) -> [String] {
        let (words, music) = (header.words.trimmed, header.music.trimmed)
        if !words.isEmpty && words == music { return ["Words & Music by \(words)"] }
        return (words.isEmpty ? [] : ["Words by \(words)"])
            + (music.isEmpty ? [] : ["Music by \(music)"])
    }

    /// `align` 0 is the left edge of the content, 0.5 its middle, 1 the right edge. Text wider
    /// than `widest` (the content when nil) is made smaller.
    private static func words(
        _ role: Words.Role, _ text: String, size: CGFloat, baseline: CGFloat, align: CGFloat,
        in content: CGRect, widest: CGFloat? = nil
    ) -> Words {
        let widest = widest ?? content.width
        var size = size
        var width = TabFonts.width(text, font: Words.font(role, size: size))
        if width > widest {
            size *= widest / width * 0.99
            width = TabFonts.width(text, font: Words.font(role, size: size))
        }
        let height = CTFontGetAscent(Words.font(role, size: size))
        return Words(
            role: role, text: text, fontSize: size,
            frame: CGRect(
                x: content.minX + (content.width - width) * align, y: baseline - height,
                width: width, height: height))
    }
}

extension PageLayout.Words {
    static func font(_ role: Role, size: CGFloat) -> CTFont {
        TabFonts.page(size: size, isBold: role == .title || role == .artist)
    }
}
