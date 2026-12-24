/// When the notes of a swung bar are heard (S8.2). A bar is cut into pairs of quavers (or
/// semiquavers); the first half of each takes longer and the second is squeezed. Places are in
/// parts of a tick from the bar's start. The pairs' own ends never move, so bars, beats and the
/// metronome stay where they are.
struct Swing: Equatable, Sendable {
    /// As the sign says: the first of a pair is twice as long as the second.
    static let full = 100

    private var pair: Int
    /// Where a pair's second half is heard.
    private var late: Int
    /// A pair the bar cuts short, and anything after it, is straight.
    private var end: Int
    /// Pairs each voice plays straight because it has a triplet there.
    private var straight: [Set<Int>] = []

    /// Nil for a straight bar.
    init?(_ feel: Feel, voices: [Voice], length: Int, percent: Int) {
        guard feel != .straight else { return nil }
        pair = (feel == .swungQuavers ? 960 : 480) * BarCheck.parts
        late = pair * (300 + min(Self.full, max(0, percent))) / 600
        end = length / pair * pair
        var both: Set<Int> = []
        for voice in voices {
            var own: Set<Int> = []
            var places: Set<Int> = []
            var start = 0
            for beat in voice.beats where beat.status != 0 {
                let next = start + PlaybackEvents.units(beat)
                places.insert(next)
                if beat.tupletRatio.enters != beat.tupletRatio.times, next > start {
                    own.formUnion((start / pair)...((next - 1) / pair))
                }
                start = next
            }
            // One inside half a pair: both voices play that pair as written, to stay in step.
            both.formUnion(own.filter { places.contains($0 * pair + pair / 2) })
            straight.append(own)
        }
        straight = straight.map { $0.union(both) }
    }

    /// Where a place in a voice is heard. Without a voice, for a place on the tab: a pair with a
    /// triplet in any voice counts as straight.
    func heard(_ place: Int, voice: Int? = nil) -> Int {
        guard place < end, !isStraight(place / pair, voice) else { return place }
        let (start, inside, half) = (place / pair * pair, place % pair, pair / 2)
        return inside <= half
            ? start + inside * late / half
            : start + late + (inside - half) * (pair - late) / (pair - half)
    }

    /// The other way: the place on the tab of what is heard here.
    func written(_ place: Double) -> Double {
        guard place >= 0, place < Double(end), !isStraight(Int(place) / pair, nil) else {
            return place
        }
        let start = Double(Int(place) / pair * pair)
        let (inside, half, late) = (place - start, Double(pair) / 2, Double(late))
        return inside <= late
            ? start + inside * half / late
            : start + half + (inside - late) * half / (Double(pair) - late)
    }

    private func isStraight(_ pair: Int, _ voice: Int?) -> Bool {
        guard let voice else { return straight.contains { $0.contains(pair) } }
        return straight.indices.contains(voice) && straight[voice].contains(pair)
    }
}
