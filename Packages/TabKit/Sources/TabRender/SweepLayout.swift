import CoreGraphics

extension TabLayout {
    /// Where the playing line stands `tick` ticks into a bar that is played for `length`: on each
    /// beat's numbers exactly when it sounds, moving evenly in between. After the last beat it
    /// runs on to the first one of `next` (the bar played after this one) when that stands right
    /// beside it, otherwise to the bar line.
    public func sweepX(bar: Int, tick: Double, length: Double, next: Int?) -> CGFloat? {
        guard let line = lineIndex(ofBar: bar).map({ lines[$0] }),
            let place = line.bars.firstIndex(where: { $0.index == bar })
        else { return nil }
        let here = line.bars[place]
        var (from, to) = ((tick: 0.0, x: here.left), (tick: length, x: here.right))
        if let next, next == bar + 1, line.bars.indices.contains(place + 1),
            let first = line.bars[place + 1].moments.first
        {
            to.x = first.x
        }
        for moment in here.moments {
            let time = Double(moment.tick)
            guard time <= tick else {
                to = (time, moment.x)
                break
            }
            from = (time, moment.x)
        }
        guard to.tick > from.tick else { return from.x }
        let share = min(1, max(0, (tick - from.tick) / (to.tick - from.tick)))
        return from.x + (to.x - from.x) * CGFloat(share)
    }
}
