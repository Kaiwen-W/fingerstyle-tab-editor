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
}
