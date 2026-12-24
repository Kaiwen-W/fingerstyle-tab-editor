import CoreGraphics
import TabKit

extension TabLayout {
    /// A dynamic letter at the start of a passage (S8.1).
    public struct Dynamics: Sendable, Equatable {
        /// 0-based.
        public var bar: Int
        public var level: Dynamic
        /// The letters' outline.
        public var frame: CGRect
    }
}

extension LayoutBuilder {
    /// Where the row of letters lies: `top` is its upper edge.
    func dynamics(_ bars: [TabLayout.Bar], left: CGFloat, top: CGFloat) -> [TabLayout.Dynamics] {
        bars.compactMap { bar in
            guard let mark = dynamicMarks[bar.index] else { return nil }
            let outline = TabFonts.outline(mark.level.symbol, font: fonts.symbols)
            let x = bar.moments.first { $0.tick == mark.tick }?.x ?? bar.left
            // The letters stand on one baseline, whichever they are.
            let baseline = top + style.dynamicsRowHeight * 0.55
            return .init(
                bar: bar.index, level: mark.level,
                frame: CGRect(
                    x: max(left, x - outline.width / 2), y: baseline - outline.maxY,
                    width: outline.width, height: outline.height))
        }
    }
}

extension Dynamic {
    /// Bravura's ready-made letters (SMuFL).
    var symbol: String {
        switch self {
        case .ppp: "\u{E52A}"
        case .pp: "\u{E52B}"
        case .p: "\u{E520}"
        case .mp: "\u{E52C}"
        case .mf: "\u{E52D}"
        case .f: "\u{E522}"
        case .ff: "\u{E52F}"
        case .fff: "\u{E530}"
        }
    }
}
