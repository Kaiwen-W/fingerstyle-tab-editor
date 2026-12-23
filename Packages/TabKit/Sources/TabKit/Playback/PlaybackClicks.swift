/// The metronome and the count-in (S5.5).
extension PlaybackEvents {
    public struct Click: Equatable, Sendable {
        /// Seconds from the start of the song.
        public var start: Double
        /// The first beat of a bar sounds higher.
        public var isFirst: Bool
    }

    /// One for each beat of the time signature, in every bar as played; a bar that is too long
    /// goes on in the same beats.
    public var clicks: [Click] {
        order.indices.flatMap { index in
            let beat = signatures[index].beat
            guard beat > 0 else { return [Click]() }
            return stride(from: 0, to: ticks(ofPlayedBar: index) - 0.5, by: Double(beat)).map {
                Click(start: self.seconds(at: barStarts[index] + $0 / 960), isFirst: $0 == 0)
            }
        }
    }

    /// One bar of beats that leads up to a moment, in the time signature and tempo there.
    public func countIn(before seconds: Double) -> [Click] {
        guard let place = place(at: seconds), let bpm = bpm(at: seconds) else { return [] }
        let signature = signatures[place.index]
        guard signature.beat > 0 else { return [] }
        let count = max(1, signature.bar / signature.beat)
        let beat = Double(signature.beat) / 960 * 60 / Double(bpm)
        return (0..<count).map {
            Click(start: seconds - Double(count - $0) * beat, isFirst: $0 == 0)
        }
    }

    /// Crotchets per minute at a moment, as written.
    public func bpm(at seconds: Double) -> Int? {
        let place = crotchets(at: seconds) + 1e-9
        return (tempos.last { $0.start <= place } ?? tempos.first)?.bpm
    }
}
