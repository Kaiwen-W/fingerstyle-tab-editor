import AppKit
import TabRender

/// The looped bars on the tab: a very faint tint, and a bracket at each end that can be dragged
/// (S5.5, 1a + 1b).
extension ScoreView {
    enum LoopEnd {
        case first, last
    }

    /// How far the brackets stand out above and below the strings, and their hooks reach in.
    private static let bracketReach: CGFloat = 14
    private static let hook: CGFloat = 6

    /// The looped part of each line of tab, in the tab's own measure.
    private var loopBlocks: [CGRect] {
        guard let loop else { return [] }
        return layout.lines.compactMap { line in
            let bars = line.bars.filter { loop.contains($0.index) }
            guard let first = bars.first, let last = bars.last else { return nil }
            return CGRect(
                x: first.left, y: line.staffTop - 6, width: last.right - first.left,
                height: line.staffBottom - line.staffTop + 12)
        }
    }

    /// The bracket's upright: where it is, and how tall.
    private func upright(_ end: LoopEnd) -> CGRect? {
        guard let loop else { return nil }
        let index = end == .first ? loop.lowerBound : loop.upperBound
        guard let line = layout.lineIndex(ofBar: index).map({ layout.lines[$0] }),
            let bar = line.bars.first(where: { $0.index == index })
        else { return nil }
        return CGRect(
            x: end == .first ? bar.left : bar.right, y: line.staffTop - Self.bracketReach,
            width: 0, height: line.staffBottom - line.staffTop + 2 * Self.bracketReach)
    }

    /// Where it can be taken hold of, on the page.
    func loopBracketFrame(_ end: LoopEnd) -> CGRect? {
        upright(end).map { pageRect($0).insetBy(dx: -6, dy: -6) }
    }

    /// Behind the tab.
    func drawLoopTint(in context: CGContext) {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        context.setFillColor(
            NSColor.controlAccentColor.withAlphaComponent(isDark ? 0.08 : 0.045).cgColor)
        for block in loopBlocks { context.fill(block) }
    }

    /// In front of it.
    func drawLoopBrackets(in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        let color = NSColor.controlAccentColor.cgColor
        context.setStrokeColor(color)
        context.setFillColor(color)
        context.setLineWidth(2)
        for end in [LoopEnd.first, .last] {
            guard let upright = upright(end) else { continue }
            let hook = end == .first ? Self.hook : -Self.hook
            context.move(to: CGPoint(x: upright.minX + hook, y: upright.minY))
            context.addLine(to: CGPoint(x: upright.minX, y: upright.minY))
            context.addLine(to: CGPoint(x: upright.minX, y: upright.maxY))
            context.addLine(to: CGPoint(x: upright.minX + hook, y: upright.maxY))
            context.strokePath()
            context.fillEllipse(
                in: CGRect(x: upright.minX - 3.5, y: upright.minY - 3.5, width: 7, height: 7))
        }
    }

    func loopEnd(at point: CGPoint) -> LoopEnd? {
        [LoopEnd.first, .last].first { loopBracketFrame($0)?.contains(point) == true }
    }

    /// The loop with this end at the bar line nearest to a point, never past its other end.
    func loop(movingEnd end: LoopEnd, to point: CGPoint) -> ClosedRange<Int>? {
        guard let loop else { return nil }
        let place = CGPoint(
            x: (point.x - tabOrigin.x) / zoom, y: (point.y - tabOrigin.y) / zoom)
        guard let line = layout.lineIndex(atY: place.y).map({ layout.lines[$0] }) else {
            return nil
        }
        func distance(_ bar: TabLayout.Bar) -> CGFloat {
            abs((end == .first ? bar.left : bar.right) - place.x)
        }
        guard let bar = line.bars.min(by: { distance($0) < distance($1) })?.index else {
            return nil
        }
        return end == .first
            ? min(bar, loop.upperBound)...loop.upperBound
            : loop.lowerBound...max(bar, loop.lowerBound)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        for end in [LoopEnd.first, .last] {
            if let frame = loopBracketFrame(end) { addCursorRect(frame, cursor: .resizeLeftRight) }
        }
    }
}
