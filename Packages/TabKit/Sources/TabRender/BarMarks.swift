import CoreGraphics

extension TabLayout {
    /// Bar-level marks (S2.5, option A, the printed-music look): time signatures, tempo, repeats,
    /// endings, Segno/Coda/Fine/D.S., key changes, triplet feel, tuning and capo.
    public struct Marks: Sendable, Equatable {
        /// Big numbers inside the tab where the time signature is set or changes.
        public struct TimeSignature: Sendable, Equatable {
            /// 0-based bar number.
            public var bar: Int
            public var numerator: Int
            public var denominator: Int
            /// Each number's outline; the strings stop around them.
            public var upper: CGRect
            public var lower: CGRect
        }

        public struct Text: Sendable, Equatable {
            public enum Kind: Sendable, Equatable {
                /// Tuning and capo, above the first line ("⑥ = D", "Capo 2").
                case tuning
                /// The song's tempo name, in bold ("Relaxed").
                case tempoName
                /// A tempo change's word, in italics ("rit.").
                case tempoWord
                /// After a quarter-note sign ("= 106").
                case tempoValue
                /// "Key: D major", in italics.
                case key
                /// Fine, D.C., D.S. al Fine, To Coda…, in bold italics.
                case direction
                /// "×3" by a closing repeat sign.
                case repeatCount
                /// "1." at the start of an ending bracket.
                case ending
            }

            public var kind: Kind
            /// 0-based bar number.
            public var bar: Int
            public var text: String
            /// The text's box (as tall as a capital letter); its bottom edge is the baseline.
            public var frame: CGRect
        }

        public struct Symbol: Sendable, Equatable {
            public enum Kind: Sendable, Equatable {
                /// Before a tempo's "= 106".
                case quarterNote
                case segno, segnoSegno, coda, doubleCoda
                /// Triplet feel: two eighths (or sixteenths) played as a triplet's long and short
                /// notes, and "straight" where that stops.
                case swingEighths, swingSixteenths, straight
            }

            public var kind: Kind
            /// 0-based bar number.
            public var bar: Int
            /// The symbol's outline.
            public var frame: CGRect
        }

        /// A 1st/2nd ending's bracket over its bars (one piece per line).
        public struct Ending: Sendable, Equatable {
            /// The bracket's horizontal line, and the hooks down from its ends.
            public var left: CGFloat
            public var right: CGFloat
            public var y: CGFloat
            public var hookLeft: Bool
            public var hookRight: Bool
        }

        /// A line drawn over the staff besides the plain bar lines: repeat signs, double and
        /// final bars.
        public struct BarLine: Sendable, Equatable {
            public enum Kind: Sendable, Equatable {
                case thin, thick
            }

            public var kind: Kind
            /// The line's middle.
            public var x: CGFloat
        }

        public var timeSignatures: [TimeSignature] = []
        public var texts: [Text] = []
        public var symbols: [Symbol] = []
        public var endings: [Ending] = []
        public var barLines: [BarLine] = []
        /// A repeat sign's two dots.
        public var repeatDots: [CGPoint] = []

        public init() {}
    }
}
