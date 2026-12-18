import CoreGraphics

/// How rhythm is drawn with the tab (S2.3). The app lets you switch between them.
public enum RhythmStyle: String, CaseIterable, Sendable {
    /// A: one line of stems under the tab, for every moment something is plucked (either voice).
    case underTab = "under"
    /// B: voice 1's rhythm above the tab, voice 2's below.
    case aboveAndBelow = "split"
    /// C: stems start at the numbers; voice 1's go up from its highest, voice 2's down from its
    /// lowest. Half and whole notes are circled.
    case onNumbers = "numbers"
}

extension TabLayout {
    /// A line's rhythm marks. `voice` is 1 or 2, or 0 for style A's merged rhythm.
    public struct Rhythm: Sendable, Equatable {
        public struct Stem: Sendable, Equatable {
            public var voice: Int
            public var x: CGFloat
            public var top: CGFloat
            public var bottom: CGFloat
            public var width: CGFloat = 1
            public var frame: CGRect {
                CGRect(x: x - width / 2, y: top, width: width, height: bottom - top)
            }
        }

        public struct Beam: Sendable, Equatable {
            public var voice: Int
            public var frame: CGRect
        }

        /// The flag(s) of a lone eighth or shorter note, at the end of its stem.
        public struct Flag: Sendable, Equatable {
            public var voice: Int
            public var x: CGFloat
            public var y: CGFloat
            public var stemUp: Bool
            /// 1 for an eighth, 2 for a sixteenth…
            public var count: Int
        }

        public struct Dot: Sendable, Equatable {
            public var voice: Int
            public var center: CGPoint
        }

        public struct Rest: Sendable, Equatable {
            public var voice: Int
            public var center: CGPoint
            /// As stored in GP5: -2 whole, -1 half, 0 quarter, 1 eighth, 2 sixteenth…
            public var duration: Int8
        }

        public struct Tuplet: Sendable, Equatable {
            public var voice: Int
            public var number: Int
            public var center: CGPoint
            /// Drawn when the tuplet's notes aren't joined by one beam.
            public var bracket: ClosedRange<CGFloat>?
            public var stemUp: Bool
        }

        /// An arc showing a held note: from the number it holds to the beat that holds it.
        public struct Tie: Sendable, Equatable {
            public var voice: Int
            public var string: Int
            public var from: CGFloat
            public var to: CGFloat
            /// The arc's ends; it bulges upwards from here.
            public var y: CGFloat
        }

        /// Style C: a ring round a half or whole note's number.
        public struct Circle: Sendable, Equatable {
            public var voice: Int
            public var frame: CGRect
        }

        public var stems: [Stem] = []
        public var beams: [Beam] = []
        public var flags: [Flag] = []
        public var dots: [Dot] = []
        public var rests: [Rest] = []
        public var tuplets: [Tuplet] = []
        public var ties: [Tie] = []
        public var circles: [Circle] = []

        public init() {}
    }
}
