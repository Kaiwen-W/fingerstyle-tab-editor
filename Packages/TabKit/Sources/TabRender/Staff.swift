import CoreGraphics

/// Bravura's symbols on the staff, with their size in staff spaces (from the positioning data of
/// Bravura 1.482; y up from the staff line or space the symbol belongs to).
public enum StaffGlyph: Sendable, Equatable {
    /// A treble clef with a small 8: the music sounds an octave lower.
    case clef
    case wholeHead, halfHead, blackHead, deadHead
    case sharp, flat, natural
    case openBracket, closeBracket

    var code: Int {
        switch self {
        case .clef: 0xE052
        case .wholeHead: 0xE0A2
        case .halfHead: 0xE0A3
        case .blackHead: 0xE0A4
        case .deadHead: 0xE0A9
        case .flat: 0xE260
        case .natural: 0xE261
        case .sharp: 0xE262
        case .openBracket: 0xE26A
        case .closeBracket: 0xE26B
        }
    }

    var box: CGRect {
        let (width, bottom, top): (CGFloat, CGFloat, CGFloat) =
            switch self {
            case .clef: (2.684, -3.512, 4.392)
            case .wholeHead: (1.688, -0.5, 0.5)
            case .halfHead, .blackHead: (1.18, -0.5, 0.5)
            case .deadHead: (1.16, -0.5, 0.5)
            case .flat: (0.904, -0.7, 1.756)
            case .natural: (0.672, -1.34, 1.364)
            case .sharp: (0.996, -1.392, 1.4)
            case .openBracket, .closeBracket: (0.564, -0.992, 0.988)
            }
        return CGRect(x: 0, y: bottom, width: width, height: top - bottom)
    }

    init(alteration: Int) {
        self = alteration > 0 ? .sharp : (alteration < 0 ? .flat : .natural)
    }
}

extension TabLayout {
    /// The staff above one line of tab (S6.1, look B): its own bar lines, joined to the tab only
    /// by the line at the left edge.
    public struct Staff: Sendable, Equatable {
        public struct Head: Sendable, Equatable {
            /// 0-based bar number, ticks from its start, 0 or 1, and 1 = highest string.
            public var bar: Int
            public var tick: Int
            public var voice: Int
            public var string: Int
            /// Lines and spaces above the bottom line.
            public var place: Int
            public var glyph: StaffGlyph
            public var frame: CGRect
        }

        /// A sharp, flat or natural.
        public struct Sign: Sendable, Equatable {
            public var place: Int
            public var glyph: StaffGlyph
            /// Drawn smaller, in brackets.
            public var isReminder = false
            /// Everything it covers, with its brackets.
            public var frame: CGRect
        }

        /// The room the staff has on its line.
        public var frame: CGRect
        /// Top line first.
        public var lineYs: [CGFloat] = []
        public var clef: CGRect = .zero
        /// Key signatures: at the line's start, and where the key changes.
        public var keySigns: [Sign] = []
        public var signs: [Sign] = []
        public var heads: [Head] = []
        public var ledgerLines: [CGRect] = []
        public var timeSignatures: [Marks.TimeSignature] = []
        /// A repeat sign's two dots.
        public var repeatDots: [CGPoint] = []
    }
}
