import CoreGraphics
import TabKit

extension TabLayout {
    /// A line's playing techniques (S2.6, option A of the mockups, as in the user's reference):
    /// arcs over hammer-ons and pull-offs, slide lines, bend arrows, and a row just above the tab
    /// for H, P, sl., vibrato, bend amounts, accents, staccato and harmonic names. Dead notes,
    /// ghost notes, harmonics and grace notes are written in the numbers themselves.
    public struct Techniques: Sendable, Equatable {
        /// An arc over a run of hammer-ons and pull-offs on one string, or from a grace note to its
        /// note. It bulges upwards from its ends.
        public struct Arc: Sendable, Equatable {
            public var string: Int
            public var from: CGPoint
            public var to: CGPoint
            /// How far the middle of the arc rises above its ends.
            public var lift: CGFloat
        }

        /// A straight slanted line.
        public struct Slide: Sendable, Equatable {
            public enum Kind: Sendable, Equatable {
                /// From one note to the next on its string.
                case between
                /// Sliding into a note (before it) or out of it (after it).
                case into, outOf
                /// From a grace note to its note.
                case grace
            }

            public var kind: Kind
            public var string: Int
            public var from: CGPoint
            public var to: CGPoint
        }

        /// Words in the row above the tab.
        public struct Text: Sendable, Equatable {
            public enum Kind: Sendable, Equatable {
                /// H, P and sl.
                case hammer, pull, slide, hit, rasgueado
                /// "full", "½" over a bend arrow.
                case bend
                /// AH, T.H. 12
                case harmonic
            }

            public var kind: Kind
            public var text: String
            /// The text's box (as tall as a capital letter); its bottom edge is the baseline.
            public var frame: CGRect
            /// The rounded outline for a single-letter hit.
            public var box: CGRect?
        }

        /// A wavy line in the row, over a note's length.
        public struct Vibrato: Sendable, Equatable {
            public var from: CGFloat
            public var to: CGFloat
            /// The middle of the wave.
            public var y: CGFloat
            /// Wide (beat) vibrato: a bigger, bolder wave.
            public var isWide: Bool
        }

        /// An arrow from a number up into the row; a release is a second arrow back down.
        public struct Bend: Sendable, Equatable {
            public var string: Int
            public var start: CGPoint
            /// The arrow's point. Straight above `start` for a bend made before the note is played.
            public var tip: CGPoint
            /// Where the release arrow points to, near the string.
            public var release: CGPoint?
        }

        /// A mark above a beat, in the row.
        public struct Articulation: Sendable, Equatable {
            public enum Kind: Sendable, Equatable {
                case accent, heavyAccent, staccato
            }

            public var kind: Kind
            public var center: CGPoint
        }

        /// The hand hitting the guitar, above its beat: a shape (a ring for a
        /// wrist thump, S4.1), a letter in a ring or a word (S8.3).
        public struct Hit: Sendable, Equatable {
            public var kind: GuitarHit
            /// The letter or word; nil for a shape.
            public var text: String?
            public var center: CGPoint
            public var size: CGSize

            public var radius: CGFloat { size.height / 2 }
            public var frame: CGRect {
                CGRect(
                    x: center.x - size.width / 2, y: center.y - size.height / 2,
                    width: size.width, height: size.height)
            }
        }

        public struct Finger: Sendable, Equatable {
            public var text: String
            public var picking: Bool
            public var string: Int
            public var frame: CGRect
        }

        public struct Strum: Sendable, Equatable {
            public var from: CGPoint
            public var to: CGPoint
            public var rolled: Bool
        }

        public struct Sustain: Sendable, Equatable {
            public enum Kind: Sendable, Equatable {
                case sustain, artificialHarmonic
            }

            public var text: String
            public var frame: CGRect
            /// Offset from the dashed line to the end of the hook, in page coordinates.
            public var hookOffset: CGFloat
            /// First and last marked beats. A single beat has no dashed extension.
            public var from: CGFloat
            public var to: CGFloat
            public var kind = Kind.sustain
        }

        public struct Diagram: Sendable, Equatable {
            public var frame: CGRect
            public var firstFret: Int
            /// Bass to treble, left to right. -1 means muted, 0 open.
            public var frets: [Int]
            public var barres: [CGRect]
        }

        public struct ChordMark: Sendable, Equatable {
            public var name: String
            public var frame: CGRect
            public var diagram: Diagram?
        }

        public var fingers: [Finger] = []
        public var strums: [Strum] = []
        public var ranges: [Sustain] = []
        public var chords: [ChordMark] = []

        /// The row above the tab (top to bottom); nil on lines that don't need it.
        public var row: ClosedRange<CGFloat>?
        public var arcs: [Arc] = []
        public var slides: [Slide] = []
        public var texts: [Text] = []
        public var vibratos: [Vibrato] = []
        public var bends: [Bend] = []
        public var articulations: [Articulation] = []
        public var hits: [Hit] = []
        public var thumps: [Hit] { hits.filter { $0.kind == .thump } }

        public init() {}
    }
}
