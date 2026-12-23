import CoreGraphics

/// The rhythm on the staff (S6.2, look A): stems, slanted beams, flags, rests, dots, tuplet
/// numbers and ties.
public struct StaffRhythm: Sendable, Equatable {
    /// A beat of one voice: 0-based bar number, ticks from its start, 0 or 1.
    public struct Beat: Sendable, Hashable {
        public var bar: Int
        public var tick: Int
        public var voice: Int
    }

    public struct Stem: Sendable, Equatable {
        public var beat: Beat
        public var isUp: Bool
        public var frame: CGRect
    }

    /// A beam from its first note's stem to its last one's.
    public struct Beam: Sendable, Equatable {
        public var first: Beat
        public var last: Beat
        /// 1 joins quavers, 2 semiquavers, and so on.
        public var level: Int
        /// The edge away from the heads, and how far the other edge is below it (above it when
        /// negative).
        public var start: CGPoint
        public var end: CGPoint
        public var depth: CGFloat

        public var corners: [CGPoint] {
            [
                start, end, CGPoint(x: end.x, y: end.y + depth),
                CGPoint(x: start.x, y: start.y + depth),
            ]
        }
    }

    /// A flag, rest or dot.
    public struct Symbol: Sendable, Equatable {
        public var beat: Beat
        public var glyph: StaffGlyph
        public var frame: CGRect
    }

    public struct Tuplet: Sendable, Equatable {
        /// Its first beat.
        public var beat: Beat
        public var number: Int
        /// The number's outline.
        public var frame: CGRect
        /// The bracket's two halves, when no beam joins the notes.
        public var bracket: [[CGPoint]]
    }

    /// An arc from a note to the same note held. Over a line break it has a half on each line:
    /// one with no `to`, one with no `from`.
    public struct Tie: Sendable, Equatable {
        public var string: Int
        public var from: Beat?
        public var to: Beat?
        public var start: CGPoint
        public var end: CGPoint
        /// How far it curves, upwards when negative.
        public var bend: CGFloat

        /// How far along the arc its full height is held, from either end.
        static let shoulder: CGFloat = 0.22

        var frame: CGRect {
            CGRect(
                x: start.x, y: min(start.y, start.y + bend), width: end.x - start.x,
                height: abs(bend))
        }
    }

    public var stems: [Stem] = []
    public var beams: [Beam] = []
    public var flags: [Symbol] = []
    public var rests: [Symbol] = []
    public var dots: [Symbol] = []
    public var tuplets: [Tuplet] = []
    public var ties: [Tie] = []
    /// Short lines for minim and semibreve rests outside the staff.
    public var restLines: [CGRect] = []

    public init() {}
}
