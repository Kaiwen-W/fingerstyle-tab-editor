import CoreGraphics

/// How the tab looks, in points at 100% zoom: option B from the S2.2 mockups.
public struct TabStyle: Sendable, Equatable {
    /// Distance between two strings.
    public var stringSpacing: CGFloat = 12.5
    public var fretFontSize: CGFloat = 12.5
    /// Room after a sixteenth note. Longer notes get this × √(their length in sixteenths), so a
    /// quarter note gets twice a sixteenth's room and √2 × an eighth's.
    public var sixteenthRoom: CGFloat = 12.5
    /// Least space between two numbers side by side on a string.
    public var numberGap: CGFloat = 4
    /// Least space from a bar line to the first number, and from the last number to the next bar line.
    public var barLead: CGFloat = 9
    public var barTail: CGFloat = 7
    /// Room at the start of each line for the string names.
    public var stringNamesWidth: CGFloat = 16
    /// Above the strings: bar numbers and section names.
    public var labelRowHeight: CGFloat = 20
    /// Below the strings, kept free for rhythm (S2.3).
    public var rhythmSpace: CGFloat = 34
    /// Bar numbers and string names.
    public var labelFontSize: CGFloat = 9.5
    public var sectionFontSize: CGFloat = 10.5
    /// Strings stop this far either side of a number.
    public var lineClearance: CGFloat = 1.5
    /// A line is stretched to the full width only when its bars already fill this much of it;
    /// shorter lines (a lone short section, the song's end) keep their natural spacing.
    public var stretchThreshold: CGFloat = 0.6

    // Rhythm (S2.3).
    /// Gap between the strings and rhythm drawn beside them.
    public var rhythmOffset: CGFloat = 7
    public var stemLength: CGFloat = 22
    public var stemWidth: CGFloat = 1
    public var beamThickness: CGFloat = 3
    /// Space between two beams.
    public var beamGap: CGFloat = 2
    /// A lone sixteenth's short beam.
    public var beamletLength: CGFloat = 6
    /// Room beyond the beams for tuplet numbers.
    public var tupletRoom: CGFloat = 11
    /// Style C: how far past the outermost string the beams sit.
    public var numbersStemReach: CGFloat = 24
    /// Bravura's size: SMuFL fonts are 4 staff spaces per em, so 20 points gives a 5-point space.
    public var symbolSize: CGFloat = 20

    public init() {}

    public static let standard = TabStyle()
}
