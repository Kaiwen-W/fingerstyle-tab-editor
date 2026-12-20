import CoreGraphics
import CoreText
import TabKit

extension LayoutBuilder {
    static let artificialHarmonicLabel = "AH"

    /// Style C can draw a rhythm circle 3 points outside the played fret.
    var harmonicTouchGap: CGFloat { rhythm == .onNumbers ? 3.5 : 2 }

    /// GP5 stores the sounding pitch class and octave of an artificial harmonic. GP4's three
    /// named variants map to an octave, an octave and a fifth, or two octaves (see PyGuitarPro's
    /// GP4 reader). The closest usual touch points for those intervals are 12, 7 and 5 frets up.
    /// Use the octave touch for other combinations, whose touch point we cannot infer from GP5.
    func artificialTouchText(_ note: Note, fret: Int) -> String? {
        guard case .artificial(let semitone, let accidental, let octave) = note.effects?.harmonic,
            note.value?.isDead != true
        else { return nil }
        let playedPitch = Int(track.tuning[note.string - 1]) + fret
        let soundingPitch = Int(semitone) + Int(accidental)
        let pitchDifference = ((soundingPitch - playedPitch) % 12 + 12) % 12
        let offset =
            switch (pitchDifference, octave) {
            case (7, 1): 7
            case (0, 2): 5
            default: 12
            }
        return "<\(fret + offset)>"
    }

    func hasArtificialHarmonics(_ bars: [MeasuredBar]) -> Bool {
        bars.contains { $0.played.contains(where: \.isArtificialHarmonic) }
    }

    private struct HarmonicPassage {
        var firstX: CGFloat
        var lastX: CGFloat
        var endTick: Int
    }

    private func artificialHarmonicPassages(_ bars: [PlacedBar]) -> [HarmonicPassage] {
        var passages: [HarmonicPassage] = []
        var barStart = 0
        for bar in bars {
            let harmonics = bar.measured.played.filter(\.isArtificialHarmonic)
            // A chord with several artificial harmonics still occupies only one time column.
            let columns = Dictionary(grouping: harmonics, by: \.tick).sorted { $0.key < $1.key }
            for (tick, notes) in columns {
                guard let x = bar.x(atTick: tick), let end = notes.map(\.end).max() else {
                    continue
                }
                if let last = passages.last, barStart + tick <= last.endTick {
                    passages[passages.count - 1] = .init(
                        firstX: last.firstX, lastX: x, endTick: max(last.endTick, barStart + end))
                } else {
                    passages.append(.init(firstX: x, lastX: x, endTick: barStart + end))
                }
            }
            barStart += bar.measured.length
        }
        return passages
    }

    /// Returns false when a passage needs more room above the regular technique row.
    func placeArtificialHarmonics(
        _ bars: [PlacedBar], row: ClosedRange<CGFloat>, harmonicRow: ClosedRange<CGFloat>?,
        sharesTechniqueRow: Bool, into marks: inout TabLayout.Techniques
    ) -> Bool {
        let passages = artificialHarmonicPassages(bars)
        let text = Self.artificialHarmonicLabel
        let width = TabFonts.width(text, font: fonts.technique)
        let height = CTFontGetCapHeight(fonts.technique)
        let capInset: CGFloat = 2.5
        let occupied = occupiedTechniqueIntervals(marks)
        let conflicts = passages.map { passage in
            let left = passage.firstX - width / 2
            let right = max(passage.firstX + width / 2, passage.lastX + capInset)
            return occupied.contains { $0.overlaps((left - 1)...(right + 1)) }
        }
        if harmonicRow == nil && conflicts.contains(true) { return false }
        if let harmonicRow { marks.row = harmonicRow.lowerBound...row.upperBound }
        let regularCenterY =
            sharesTechniqueRow
            ? row.upperBound - Self.techniqueTextBaselineOffset - height / 2
            : (row.lowerBound + row.upperBound) / 2
        for (passage, conflict) in zip(passages, conflicts) {
            let centerY: CGFloat
            if conflict, let harmonicRow {
                centerY = (harmonicRow.lowerBound + harmonicRow.upperBound) / 2
            } else {
                centerY = regularCenterY
            }
            let frame = CGRect(
                x: passage.firstX - width / 2, y: centerY - height / 2,
                width: width, height: height)
            if passage.firstX == passage.lastX {
                marks.texts.append(.init(kind: .harmonic, text: text, frame: frame))
            } else {
                marks.ranges.append(
                    .init(
                        text: text, frame: frame, hookOffset: 4, from: passage.firstX,
                        to: passage.lastX + capInset, kind: .artificialHarmonic))
            }
        }
        return true
    }

    private func occupiedTechniqueIntervals(_ marks: TabLayout.Techniques) -> [ClosedRange<CGFloat>]
    {
        let text = marks.texts.map {
            let frame = $0.box ?? $0.frame
            return frame.minX...frame.maxX
        }
        let vibratos = marks.vibratos.map { $0.from...$0.to }
        let articulations = marks.articulations.map { ($0.center.x - 3.5)...($0.center.x + 3.5) }
        let bendTips = marks.bends.map { ($0.tip.x - 3.5)...($0.tip.x + 3.5) }
        return text + vibratos + articulations + bendTips
    }
}
