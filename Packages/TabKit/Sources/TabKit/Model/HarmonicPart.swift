import Foundation

extension Harmonic {
    /// Touched where the string divides into 2 to 8 equal parts, each part sounds; nil when the
    /// fret isn't near such a point.
    static func stringPart(fretsAbove fret: Int) -> Int? {
        guard fret > 0 else { return nil }
        for parts in 2...8 {
            for point in 1..<parts {
                let place = -12 * log2(1 - Double(point) / Double(parts))
                if abs(place - Double(fret)) < 0.35 { return parts }
            }
        }
        return nil
    }

    /// Which overtone of its string a harmonic is: 2 an octave up, 1 the note itself. A natural
    /// one counts from the open string, the others from the fret held. `openPitch`: the string's.
    func overtone(fret: Int, openPitch: Int) -> Int {
        switch self {
        case .natural: Harmonic.stringPart(fretsAbove: fret) ?? 1
        case .artificial(let semitone, let accidental, let octave):
            Harmonic.stringPart(
                fretsAbove: Harmonic.artificialFretsAbove(
                    semitone: semitone, accidental: accidental, octave: octave,
                    playedPitch: openPitch + fret)) ?? 2
        case .tapped(let touched): Harmonic.stringPart(fretsAbove: Int(touched) - fret) ?? 2
        case .pinch: 2
        case .semi: 1
        }
    }
}
