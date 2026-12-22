import CoreGraphics
import TabKit

/// Wrist thumps (S4.1): rings in a row of their own, one for each moment. The row is right below the
/// stems of the melody and above every other mark, so all rings on a line are level.
extension LayoutBuilder {
    static let thumpRadius: CGFloat = 4.3

    func hasThumps(_ group: [MeasuredBar]) -> Bool {
        group.contains { bar in bar.voices.contains { $0.contains { $0.marks.thump } } }
    }

    func placeThumps(_ bars: [PlacedBar], top: CGFloat, into marks: inout TabLayout.Techniques) {
        let y = top + style.thumpRowHeight / 2
        for bar in bars {
            let beats = bar.measured.voices.joined().filter(\.marks.thump)
            for tick in Set(beats.map(\.tick)).sorted() {
                guard let x = bar.x(atTick: tick) else { continue }
                marks.thumps.append(.init(center: CGPoint(x: x, y: y), radius: Self.thumpRadius))
            }
        }
    }
}
