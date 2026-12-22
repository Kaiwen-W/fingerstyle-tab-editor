import CoreGraphics
import CoreText
import TabKit

extension TabLayout {
    /// The words under a line's notes (S4.4).
    public struct Lyrics: Sendable, Equatable {
        public struct Word: Sendable, Equatable {
            public var text: String
            /// The note it belongs to: 0-based bar, ticks from its start.
            public var bar: Int
            public var tick: Int
            /// As wide as the text and as tall as a capital letter; its bottom edge is the baseline.
            public var frame: CGRect
        }

        public var words: [Word] = []
        /// Midway between the parts of a split word.
        public var hyphens: [CGRect] = []
    }
}

extension LayoutBuilder {
    private static let hyphenWidth: CGFloat = 4

    /// Moves notes apart where their words would touch, further where a hyphen goes between.
    func reserveWords(in spacing: inout BarSpacing, ticks: [Int], bar: Int) {
        var widths: [Int: (width: CGFloat, after: CGFloat)] = [:]
        for word in words[bar] ?? [] {
            widths[word.note.tick] = (
                TabFonts.width(word.text, font: fonts.lyric),
                word.isJoined ? Self.hyphenWidth + 5 : 4
            )
        }
        reserve(widths, in: &spacing, ticks: ticks)
    }

    func lyrics(
        _ bars: [TabLayout.Bar], staffRight: CGFloat, bottom: CGFloat
    ) -> TabLayout.Lyrics {
        var lyrics = TabLayout.Lyrics()
        let height = CTFontGetCapHeight(fonts.lyric)
        let baseline = bottom - 6
        var joined: CGFloat?
        func addHyphen(before right: CGFloat) {
            guard let left = joined else { return }
            lyrics.hyphens.append(
                CGRect(
                    x: (left + right - Self.hyphenWidth) / 2, y: baseline - height * 0.36,
                    width: Self.hyphenWidth, height: 0.9))
        }
        for bar in bars {
            for word in words[bar.index] ?? [] {
                guard let x = bar.moments.first(where: { $0.tick == word.note.tick })?.x else {
                    continue
                }
                let width = TabFonts.width(word.text, font: fonts.lyric)
                let frame = CGRect(
                    x: x - width / 2, y: baseline - height, width: width, height: height)
                addHyphen(before: frame.minX)
                lyrics.words.append(
                    .init(text: word.text, bar: bar.index, tick: word.note.tick, frame: frame))
                joined = word.isJoined ? frame.maxX : nil
            }
        }
        // It goes on in the next line: a hyphen close behind it.
        if let last = joined { addHyphen(before: min(staffRight, last + Self.hyphenWidth + 5)) }
        return lyrics
    }
}
