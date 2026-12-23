import CoreGraphics

/// The playing techniques on the staff (S6.3, look A): slurs, slides, grace notes, accents,
/// staccato and fingering. Harmonics are diamond heads among the staff's own heads.
public struct StaffTechniques: Sendable, Equatable {
    public typealias Beat = StaffRhythm.Beat

    /// One curve over a run of hammer-ons and pull-offs. Over a line break it has a part on each
    /// line: one with no `to`, one with no `from`.
    public struct Slur: Sendable, Equatable {
        public var from: Beat?
        public var to: Beat?
        public var isAbove: Bool
        /// Start, two points that pull the curve, end.
        public var points: [CGPoint]
    }

    public struct Slide: Sendable, Equatable {
        public enum Kind: Sendable, Equatable {
            /// To the next note on the string.
            case between
            case intoFromBelow, intoFromAbove, outDown, outUp
        }

        public var kind: Kind
        public var string: Int
        /// Its notes; only one for a slide in or out, or for half of one over a line break.
        public var from: Beat?
        public var to: Beat?
        public var start: CGPoint
        public var end: CGPoint
    }

    /// A small note before a note.
    public struct Grace: Sendable, Equatable {
        /// The note it leads to.
        public var beat: Beat
        public var string: Int
        public var place: Int
        public var glyph: StaffGlyph
        public var frame: CGRect
        public var sign: StaffGlyph?
        public var signFrame: CGRect = .zero
        public var ledgerLines: [CGRect] = []
        /// Joined to its note by a curve (four points, as a slur's) or a slide line (two).
        public var join: [CGPoint] = []
    }

    /// An accent or a staccato dot.
    public struct Articulation: Sendable, Equatable {
        public var beat: Beat
        public var glyph: StaffGlyph
        public var frame: CGRect
    }

    /// 1–4 (T for the thumb) or p i m a.
    public struct Finger: Sendable, Equatable {
        public var beat: Beat
        public var string: Int
        public var text: String
        public var isPicking: Bool
        public var frame: CGRect
    }

    public var slurs: [Slur] = []
    public var slides: [Slide] = []
    public var graces: [Grace] = []
    public var articulations: [Articulation] = []
    public var fingers: [Finger] = []

    public init() {}
}
