import AppKit
import TabRender

extension ScoreView {
    /// The place being played: a thin line that sweeps through the bar behind the numbers, and the
    /// frets that are sounding (S5.4, 1c).
    struct Playing: Equatable {
        struct Fret: Hashable {
            var bar: Int
            var tick: Int
            var string: Int
        }

        var bar: Int
        /// In the tab's own measure.
        var x: CGFloat
        var sounding: Set<Fret>
    }

    private static let markerWidth: CGFloat = 1.8
    /// How far the line stands out above and below the strings.
    private static let markerReach: CGFloat = 9

    private func markerFrame(_ playing: Playing) -> CGRect? {
        layout.lineIndex(ofBar: playing.bar).map { layout.lines[$0] }.map { line in
            CGRect(
                x: playing.x - Self.markerWidth / 2, y: line.staffTop - Self.markerReach,
                width: Self.markerWidth,
                height: line.staffBottom - line.staffTop + 2 * Self.markerReach)
        }
    }

    /// Behind the numbers, in the tab's own measure.
    func drawMarker(in context: CGContext) {
        guard let playing, let frame = markerFrame(playing) else { return }
        context.setFillColor(NSColor.controlAccentColor.cgColor)
        context.fill(frame)
    }

    /// Only what has changed is drawn again, 60 times a second or more: the line where it was and
    /// where it is, and the frets that started or stopped.
    func redrawPlaying(from old: Playing?) {
        for place in [old, playing] {
            if let frame = place.flatMap(markerFrame) {
                setNeedsDisplay(pageRect(frame.insetBy(dx: -1, dy: -1)))
            }
        }
        for fret in (old?.sounding ?? []).symmetricDifference(playing?.sounding ?? []) {
            guard let line = layout.lineIndex(ofBar: fret.bar).map({ layout.lines[$0] }),
                let bar = line.bars.first(where: { $0.index == fret.bar })
            else { continue }
            let x = bar.x(atTick: fret.tick)
            for note in bar.notes where note.string == fret.string {
                guard note.kind == .fret, abs(note.frame.midX - x) < 0.5 else { continue }
                setNeedsDisplay(pageRect(note.frame.insetBy(dx: -4, dy: -4)))
            }
        }
    }

    /// The sounding frets in the accent colour.
    var soundingNumbers: TabDrawing.Highlight? {
        guard let playing, !playing.sounding.isEmpty else { return nil }
        let places = Dictionary(grouping: playing.sounding, by: \.bar)
        return TabDrawing.Highlight(color: accentTextColor) { bar, note in
            places[bar.index]?.contains {
                $0.string == note.string && abs(bar.x(atTick: $0.tick) - note.frame.midX) < 0.5
            } == true
        }
    }
}
