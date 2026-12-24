import CoreGraphics
import CoreText
import TabKit

/// The hand hitting the guitar (S4.1, S8.3), in a row of its own, right below the stems of the
/// melody and above every other mark. Single ones on a line are level; several on one beat stand
/// above each other, and the row is as high as the fullest beat needs.
extension LayoutBuilder {
    static let thumpRadius: CGFloat = 4.3

    /// The letter or word for a hit in this look; nil for a shape.
    static func text(_ hit: GuitarHit, _ look: HitLook) -> String? {
        switch (hit, look) {
        case (_, .shapes): nil
        case (.thump, .letters): "W"  // its key, like the others; T is Tap
        case (.knock, .letters): "K"
        case (.golpe, .letters): "G"
        case (.nailSnare, .letters): "N"
        case (.thump, .words): "Thump"
        case (.knock, .words): "Knock"
        case (.golpe, .words): "Golpe"
        case (.nailSnare, .words): "Nail"
        }
    }

    static func size(_ hit: GuitarHit, _ look: HitLook, _ fonts: TabFonts) -> CGSize {
        guard look != .shapes else {
            return CGSize(width: thumpRadius * 2, height: thumpRadius * 2)
        }
        guard look == .words, let word = text(hit, look) else {
            return CGSize(width: 11, height: 11)
        }
        return CGSize(
            width: TabFonts.width(word, font: fonts.technique),
            height: CTFontGetCapHeight(fonts.technique))
    }

    /// The most hits any moment of these bars has.
    func mostHits(_ group: [MeasuredBar]) -> Int {
        group.flatMap { hits(in: $0).values }.map(\.count).max() ?? 0
    }

    /// By tick, from the strings up: one of each kind, whichever voices store it.
    private func hits(in bar: MeasuredBar) -> [Int: [GuitarHit]] {
        Dictionary(grouping: bar.voices.joined().filter { !$0.marks.hits.isEmpty }, by: \.tick)
            .mapValues { beats in
                GuitarHit.allCases.filter { hit in beats.contains { $0.marks.hits.contains(hit) } }
            }
    }

    /// `y`: the middle of the lowest.
    func placeHits(_ bars: [PlacedBar], y: CGFloat, into marks: inout TabLayout.Techniques) {
        for bar in bars {
            for (tick, hits) in hits(in: bar.measured).sorted(by: { $0.key < $1.key }) {
                guard let x = bar.x(atTick: tick) else { continue }
                for (level, hit) in hits.enumerated() {
                    marks.hits.append(
                        .init(
                            kind: hit, text: Self.text(hit, style.hitLook),
                            center: CGPoint(x: x, y: y - CGFloat(level) * style.hitSpacing),
                            size: Self.size(hit, style.hitLook, fonts)))
                }
            }
        }
    }
}
