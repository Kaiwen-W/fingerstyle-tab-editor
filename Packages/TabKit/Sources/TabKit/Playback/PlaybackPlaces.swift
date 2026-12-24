/// Between seconds and places in the song, for the cursor that follows the music (S5.4).
extension PlaybackEvents {
    public struct Place: Equatable, Sendable {
        /// Which of the played bars (`order`): a repeated bar is there each time.
        public var index: Int
        /// 0-based.
        public var bar: Int
        /// Ticks from the bar's start (a crotchet is 960), as written: swing is undone.
        public var tick: Double
    }

    /// What is played at a moment; nil for a song without bars.
    public func place(at seconds: Double) -> Place? {
        guard !order.isEmpty else { return nil }
        let place = min(length, max(0, crotchets(at: seconds)))
        // Times are sums, so a bar's own start may come out a hair before it.
        let index = max(0, barStarts.firstIndex { $0 > place + 1e-9 } ?? order.count) - 1
        let bar = order[max(0, index)]
        let tick = max(0, place - barStarts[max(0, index)]) * 960
        let parts = Double(BarCheck.parts)
        return Place(
            index: max(0, index), bar: bar,
            tick: swings[bar].map { $0.written(tick * parts) / parts } ?? tick)
    }

    /// When a place in a bar is played: of the times it is, the one nearest to `index`, and the
    /// later of two as near.
    public func seconds(ofBar bar: Int, tick: Int, near index: Int) -> Double? {
        seconds(ofBar: bar, tick: Double(tick), near: index)
    }

    public func seconds(ofBar bar: Int, tick: Double, near index: Int) -> Double? {
        let nearest = order.indices.filter { order[$0] == bar }.min {
            (abs($0 - index), -$0) < (abs($1 - index), -$1)
        }
        return nearest.map {
            let parts = Double(BarCheck.parts)
            let heard =
                swings[bar].map { Double($0.heard(Int((tick * parts).rounded()))) / parts } ?? tick
            return seconds(at: barStarts[$0] + heard / 960)
        }
    }

    /// How long a played bar lasts, in ticks.
    public func ticks(ofPlayedBar index: Int) -> Double {
        guard barStarts.indices.contains(index) else { return 0 }
        let end = index + 1 < barStarts.count ? barStarts[index + 1] : length
        return (end - barStarts[index]) * 960
    }
}
