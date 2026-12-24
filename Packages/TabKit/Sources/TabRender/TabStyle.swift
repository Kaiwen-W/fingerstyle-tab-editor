import CoreGraphics

/// How the tab looks, in points at 100% zoom: the layout of option B from the S2.2 mockups, in
/// the style of the user's reference (S2.5a, look A).
public struct TabStyle: Sendable, Equatable {
    /// Distance between two strings.
    public var stringSpacing: CGFloat = 12.5
    /// Fret numbers (Arial).
    public var fretFontSize: CGFloat = 11.5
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
    /// Bar numbers and section names (Times New Roman), string names (Arial).
    public var labelFontSize: CGFloat = 10.5
    public var sectionFontSize: CGFloat = 13.5
    public var stringNameFontSize: CGFloat = 9
    /// Line widths: the strings, and the bar lines.
    public var stringLineWidth: CGFloat = 0.5
    public var barLineWidth: CGFloat = 1
    /// Strings stop this far either side of a number.
    public var lineClearance: CGFloat = 1.5
    /// A line is stretched to the full width only when its bars already fill this much of it;
    /// shorter lines (a lone short section, the song's end) keep their natural spacing.
    public var stretchThreshold: CGFloat = 0.6

    // Rhythm (S2.3).
    /// Gap between the strings and rhythm drawn beside them.
    public var rhythmOffset: CGFloat = 7
    public var stemLength: CGFloat = 22
    public var stemWidth: CGFloat = 0.8
    public var beamThickness: CGFloat = 2.4
    /// Space between two beams.
    public var beamGap: CGFloat = 2.1
    /// A lone sixteenth's short beam.
    public var beamletLength: CGFloat = 6
    /// Room beyond the beams for tuplet numbers.
    public var tupletRoom: CGFloat = 11
    /// Style C: how far past the outermost string the beams sit.
    public var numbersStemReach: CGFloat = 24
    /// Bravura's size: SMuFL fonts are 4 staff spaces per em, so 20 points gives a 5-point space.
    public var symbolSize: CGFloat = 20

    // Bar-level marks (S2.5).
    /// Above the first line: tuning and capo.
    public var startRowHeight: CGFloat = 18
    /// Above the bar numbers, on lines that need it: tempo, Segno, Fine, key changes…
    public var marksRowHeight: CGFloat = 20
    /// Between the marks and the bar numbers, on lines with 1st/2nd endings.
    public var endingsRowHeight: CGFloat = 18
    /// Tuning, capo, ×3, "1." (Times New Roman); the tempo in bold.
    public var markFontSize: CGFloat = 12.5
    public var tempoFontSize: CGFloat = 13
    /// "rit.", "Key: D major" in italics; Fine, D.S. al Fine in bold italics.
    public var expressionFontSize: CGFloat = 13
    /// Bravura's size for time signatures, as a share of the tab's height: each number is half
    /// of that size tall, a third of the tab.
    public var timeSignatureScale: CGFloat = 0.67
    /// A repeat sign's thick line, and the room a repeat sign takes in its bar.
    public var thickLineWidth: CGFloat = 3
    public var repeatSignRoom: CGFloat = 12

    // Techniques (S2.6).
    /// Just above the tab, on lines that need it: H, P, sl., vibrato, bend amounts, accents,
    /// staccato and T.H.
    public var techniqueRowHeight: CGFloat = 20
    /// H, P, sl., "full", AH (Times New Roman); grace notes (Arial).
    public var techniqueFontSize: CGFloat = 9.5
    public var graceFontSize: CGFloat = 8.5
    /// Line widths: hammer-on arcs; slides and bend arrows; vibrato (wide vibrato is bolder).
    public var arcWidth: CGFloat = 0.8
    public var slideWidth: CGFloat = 0.9
    public var vibratoWidth: CGFloat = 1
    /// The ring of a wrist thump (S4.1).
    public var thumpWidth: CGFloat = 1.2

    // S2.7: chord names, let ring, palm mute and artificial harmonic ranges.
    public var chordRowHeight: CGFloat = 20
    public var diagramHeight: CGFloat = 44
    public var rangeRowHeight: CGFloat = 15
    public var harmonicRowHeight: CGFloat = 14
    /// S4.1: wrist thumps, above the technique row.
    public var thumpRowHeight: CGFloat = 12
    /// From one hit to the next above it on the same beat (S8.3).
    public var hitSpacing: CGFloat = 13
    /// S4.4: words under the rhythm, on lines that have some (Times New Roman).
    public var lyricRowHeight: CGFloat = 18
    public var lyricFontSize: CGFloat = 12
    public var boxedHits = false
    /// How the hits on the guitar are drawn (S8.3). As a shape, a wrist thump is S4.1's ring.
    public var hitLook = HitLook.shapes
    /// A tab-only preference. Staff fingering is independent of this setting.
    public var showTabFingering = false
    public var fingerFontSize: CGFloat = 8

    // S8.1: dynamics, on lines where the letter changes: under the thumb's rhythm, or between the
    // staff and the tab.
    public var showDynamics = false
    public var dynamicsRowHeight: CGFloat = 20

    // S6.1: the staff above the tab.
    public var showNotation = false
    /// Every section starts a new line; when off, sections run on in the same line (PDF only).
    public var sectionsStartLines = true
    /// Distance between two staff lines.
    public var staffSpace: CGFloat = 7
    /// Room below the tab when the staff is shown and the tab has no rhythm of its own.
    public var notationTail: CGFloat = 12

    public init() {}

    public static let standard = TabStyle()
}

/// How the wrist thump, knock, golpe and nail snare look on the tab (S8.3).
public enum HitLook: String, CaseIterable, Sendable {
    case shapes, letters, words
}
