import CoreGraphics

/// Bravura's symbols on the staff, with their size in staff spaces (from the positioning data of
/// Bravura 1.482; y up from the staff line or space the symbol belongs to).
public enum StaffGlyph: Sendable, Equatable {
    /// A treble clef with a small 8: the music sounds an octave lower.
    case clef
    case wholeHead, halfHead, blackHead, deadHead
    case sharp, flat, natural
    case openBracket, closeBracket
    /// By number of flags: 1 = quaver, 2 = semiquaver…
    case flagUp(Int)
    case flagDown(Int)
    /// By length as stored: -2 semibreve, -1 minim, 0 crotchet, 1 quaver…
    case rest(Int8)
    case dot
    /// Harmonics.
    case wholeDiamond, halfDiamond, blackDiamond
    /// A small quaver; with a line through its stem when it comes before the beat.
    case grace(isSlashed: Bool)
    case staccato(isAbove: Bool)
    case accent(isAbove: Bool)
    case heavyAccent(isAbove: Bool)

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
        case .flagUp(let count): 0xE240 + 2 * (min(max(count, 1), 4) - 1)
        case .flagDown(let count): 0xE241 + 2 * (min(max(count, 1), 4) - 1)
        case .rest(let duration): 0xE4E3 + min(max(Int(duration), -2), 4) + 2
        case .dot: 0xE1E7
        case .wholeDiamond: 0xE0D8
        case .halfDiamond: 0xE0D9
        case .blackDiamond: 0xE0DB
        case .grace(let isSlashed): isSlashed ? 0xE560 : 0xE562
        case .accent(let isAbove): isAbove ? 0xE4A0 : 0xE4A1
        case .staccato(let isAbove): isAbove ? 0xE4A2 : 0xE4A3
        case .heavyAccent(let isAbove): isAbove ? 0xE4AC : 0xE4AD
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
            case .flagUp(let count):
                switch count {
                case ...1: (1.056, -3.24, 0.036)
                case 2: (1.116, -3.252, 0.008)
                case 3: (1.044, -3.248, 0.596)
                default: (1.044, -3.248, 1.388)
                }
            case .flagDown(let count):
                switch count {
                case ...1: (1.224, -0.056, 3.232)
                case 2: (1.164, -0.036, 3.248)
                case 3: (1.092, -0.688, 3.248)
                default: (1.092, -1.504, 3.248)
                }
            case .rest(let duration):
                switch duration {
                case ...(-2): (1.128, -0.54, 0.036)
                case -1: (1.128, -0.008, 0.568)
                case 0: (1.08, -1.5, 1.492)
                case 1: (0.988, -1.004, 0.696)
                case 2: (1.28, -2, 0.716)
                case 3: (1.452, -2, 1.704)
                default: (1.692, -3.012, 1.72)
                }
            case .dot: (0.4, -0.2, 0.2)
            case .wholeDiamond: (1.666, -0.564, 0.564)
            case .halfDiamond, .blackDiamond: (0.98, -0.564, 0.564)
            case .grace(let isSlashed): (isSlashed ? 1.428 : 1.292, -0.332, 2.096)
            case .accent(let isAbove): isAbove ? (1.356, 0.004, 0.98) : (1.356, -0.976, 0)
            case .staccato(let isAbove): isAbove ? (0.336, 0, 0.336) : (0.336, -0.336, 0)
            case .heavyAccent(let isAbove): isAbove ? (0.944, 0, 1.016) : (0.944, -1.016, 0)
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
        public var rhythm = StaffRhythm()
        public var techniques = StaffTechniques()
        public var timeSignatures: [Marks.TimeSignature] = []
        /// A repeat sign's two dots.
        public var repeatDots: [CGPoint] = []
    }
}
