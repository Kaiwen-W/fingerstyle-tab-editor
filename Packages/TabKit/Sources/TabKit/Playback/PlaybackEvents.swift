/// What to play and when, for one track, with the bars in the order they are played.
public struct PlaybackEvents: Equatable, Sendable {
    public struct Note: Equatable, Sendable {
        /// 0-based.
        public var bar: Int
        /// 0 = voice 1 (melody), 1 = voice 2 (thumb).
        public var voice: Int
        /// 1 = highest.
        public var string: Int
        public var fret: Int
        /// The sounding MIDI note: tuning + capo + fret.
        public var pitch: Int
        /// 1–127, from the note's dynamic.
        public var velocity: Int
        public var isDead: Bool
        /// In crotchets from the start of the song.
        public var start: Double
        /// In crotchets, held notes included.
        public var length: Double
        /// The note as stored, then each held note that makes it longer.
        var parts: [Part] = []
        /// The stored note that joins to this one: a hammer-on, pull-off or slide.
        var joinedFrom: Source?
    }

    struct Signature: Equatable, Sendable {
        /// In ticks.
        var beat: Int
        var bar: Int
    }

    /// Where a note is stored in the track.
    struct Source: Hashable, Sendable {
        var bar: Int
        var voice: Int
        var beat: Int
        /// Its place in the beat's notes.
        var note: Int
    }

    struct Part: Equatable, Sendable {
        var source: Source
        /// In crotchets from the start of the song.
        var start: Double
        var end: Double
    }

    public struct Tempo: Equatable, Sendable {
        /// In crotchets from the start of the song.
        public var start: Double
        /// Crotchets per minute.
        public var bpm: Int

        fileprivate func seconds(to place: Double) -> Double { (place - start) * 60 / Double(bpm) }
    }

    public private(set) var notes: [Note] = []
    public private(set) var tempos: [Tempo] = []
    /// The bars as played, 0-based: a repeated bar is there each time.
    public private(set) var order: [Int] = []
    /// Where each played bar starts, in crotchets.
    public private(set) var barStarts: [Double] = []
    /// The song's length in crotchets.
    public private(set) var length: Double = 0
    /// Each played bar's time signature.
    private(set) var signatures: [Signature] = []
    /// How each bar of the song swings; nil for a straight one, and one that isn't played.
    private(set) var swings: [Swing?] = []
    /// When each tempo starts, in seconds.
    private var tempoTimes: [Double] = []

    /// Positions are counted in whole parts of a tick, so tuplets never drift.
    private static let crotchet = 960 * BarCheck.parts

    /// Nothing to play.
    public init() {}

    /// The whole song, or only `bars` as they stand on the page, without the repeats and jumps in
    /// them (a loop). `swing`: how strongly swung bars swing, 50 (light) to 100 (as the sign says).
    public init(song: Song, track: Int, bars: ClosedRange<Int>? = nil, swing: Int = 100) {
        self.init(
            song: song, track: track,
            playing: bars.map { bars in Array(song.measureHeaders.indices).filter(bars.contains) }
                ?? PlaybackOrder.bars(of: song), swing: swing)
    }

    /// Exactly these bars, one after the other; those the song doesn't have are left out.
    public init(song: Song, track: Int, playing bars: [Int], swing: Int = 100) {
        guard song.tracks.indices.contains(track) else { return }
        order = bars.filter(song.measureHeaders.indices.contains)
        signatures = order.map {
            let signature = song.timeSignature(ofBar: $0)
            return Signature(beat: signature.beatTicks, bar: signature.ticks)
        }
        let lengths = song.measureHeaders.indices.map { Self.barLength($0, in: song) }
        let played = Set(order)
        swings = song.measureHeaders.indices.map { bar in
            guard played.contains(bar), song.tracks[track].measures.indices.contains(bar) else {
                return nil
            }
            return Swing(
                song.feel(ofBar: bar), voices: song.tracks[track].measures[bar].voices,
                length: lengths[bar], percent: swing)
        }
        var starts: [Int] = []
        var end = 0
        for bar in order {
            starts.append(end)
            end += lengths[bar]
        }
        barStarts = starts.map(Self.crotchets)
        length = Self.crotchets(end)
        notes = Self.notes(
            of: song.tracks[track], order: order, barStarts: starts, lengths: lengths,
            swings: swings)
        tempos = Self.tempos(of: song, order: order, barStarts: starts, swings: swings)
        var seconds = 0.0
        for (index, tempo) in tempos.enumerated() {
            if index > 0 { seconds += tempos[index - 1].seconds(to: tempo.start) }
            tempoTimes.append(seconds)
        }
    }

    /// Seconds from the start of the song to a place in it (in crotchets).
    public func seconds(at place: Double) -> Double {
        let last = tempos.partition { $0.start > place } - 1
        return last < 0 ? 0 : tempoTimes[last] + tempos[last].seconds(to: place)
    }

    /// The place in the song at a moment, in crotchets.
    func crotchets(at seconds: Double) -> Double {
        let last = tempoTimes.partition { $0 > seconds } - 1
        guard last >= 0 else { return 0 }
        return tempos[last].start + (seconds - tempoTimes[last]) * Double(tempos[last].bpm) / 60
    }

    // MARK: Building the list

    static func crotchets(_ units: Int) -> Double { Double(units) / Double(crotchet) }

    /// A bar lasts as its time signature says, or as long as its longest voice when that is more.
    static func barLength(_ bar: Int, in song: Song) -> Int {
        let voices = song.tracks.flatMap { track in
            track.measures.indices.contains(bar) ? track.measures[bar].voices : []
        }
        let longest = voices.map { $0.beats.reduce(0) { $0 + units($1) } }.max() ?? 0
        return max(0, song.timeSignature(ofBar: bar).ticks * BarCheck.parts, longest)
    }

    /// Empty beats take no time.
    static func units(_ beat: Beat) -> Int { beat.status == 0 ? 0 : BarCheck.units(beat) }

    /// A note as written in its bar.
    private struct Written {
        var start: Int
        var end: Int
        var source: Source
        var note: Note
        /// Continues an earlier note; `note` then says which fret that was.
        var isHeld = false
    }

    private struct VoiceString: Hashable {
        var voice: Int
        var string: Int
    }

    private static func notes(
        of track: Track, order: [Int], barStarts: [Int], lengths: [Int], swings: [Swing?]
    ) -> [Note] {
        let written = writtenNotes(of: track, lengths: lengths)
        var notes: [(start: Int, note: Note)] = []
        var ringing: [VoiceString: (index: Int, end: Int)] = [:]
        for (bar, barStart) in zip(order, barStarts) {
            for item in written[bar] {
                let place = VoiceString(voice: item.note.voice, string: item.note.string)
                func heard(_ place: Int) -> Int {
                    barStart + (swings[bar]?.heard(place, voice: item.note.voice) ?? place)
                }
                let (start, end) = (heard(item.start), heard(item.end))
                let part = Part(
                    source: item.source, start: crotchets(start), end: crotchets(end))
                // Coming from another bar than the one written before, what rings may be a
                // different note, or nothing: then the held note is plucked.
                if item.isHeld, let held = ringing[place], held.end == start,
                    notes[held.index].note.pitch == item.note.pitch
                {
                    notes[held.index].note.length = crotchets(end - notes[held.index].start)
                    notes[held.index].note.parts.append(part)
                    ringing[place]?.end = end
                    continue
                }
                var note = item.note
                note.start = crotchets(start)
                note.length = crotchets(end - start)
                note.parts = [part]
                ringing[place] = (notes.count, end)
                notes.append((start, note))
            }
        }
        return notes.sorted {
            ($0.start, $0.note.voice, $0.note.string) < ($1.start, $1.note.voice, $1.note.string)
        }
        .map(\.note)
    }

    /// Every bar's notes, timed from its start. A held note with nothing before it to hold, or on
    /// a string the guitar doesn't have, is left out.
    private static func writtenNotes(of track: Track, lengths: [Int]) -> [[Written]] {
        var ringing: [VoiceString: Written] = [:]
        var joins: [VoiceString: Source] = [:]
        return lengths.enumerated().map { bar, length in
            guard track.measures.indices.contains(bar) else {
                ringing = [:]
                return []
            }
            var found: [Written] = []
            for (voice, content) in track.measures[bar].voices.enumerated() {
                var start = 0
                for (index, beat) in content.beats.enumerated() where beat.status != 0 {
                    let end = start + units(beat)
                    // Nothing joins across a rest.
                    if beat.status == 2 { joins = joins.filter { $0.key.voice != voice } }
                    let played = beat.status == 2 || end == start ? [] : beat.notes
                    for (position, stored) in played.enumerated() {
                        guard let value = stored.value else { continue }
                        let place = VoiceString(voice: voice, string: stored.string)
                        let source = Source(bar: bar, voice: voice, beat: index, note: position)
                        // As drawn: to the next note on its string, in the same bar or the next.
                        var joinedFrom = joins.removeValue(forKey: place)
                        if let from = joinedFrom, bar > from.bar + 1 { joinedFrom = nil }
                        if stored.joinsToNext { joins[place] = source }
                        if value.isTie {
                            guard var held = ringing[place], held.end == start else { continue }
                            (held.start, held.end, held.isHeld) = (start, end, true)
                            held.note.bar = bar
                            held.note.joinedFrom = nil
                            held.source = source
                            ringing[place] = held
                            found.append(held)
                            continue
                        }
                        ringing[place] = nil
                        guard let pitch = track.pitch(string: stored.string, fret: Int(value.fret))
                        else { continue }
                        let new = Written(
                            start: start, end: end, source: source,
                            note: Note(
                                bar: bar, voice: voice, string: stored.string,
                                fret: Int(value.fret), pitch: pitch,
                                velocity: velocity(stored.dynamic), isDead: value.isDead,
                                start: 0, length: 0, joinedFrom: joinedFrom))
                        ringing[place] = new
                        found.append(new)
                    }
                    start = end
                }
            }
            // What rings on is timed from the next bar's start.
            for place in ringing.keys { ringing[place]?.end -= length }
            return found
        }
    }

    /// Guitar Pro's eight dynamics, ppp to fff; a note that stores none is f.
    static func velocity(_ dynamic: Int8?) -> Int {
        min(127, max(1, 15 + 16 * (Int(dynamic ?? 6) - 1)))
    }

    /// Any track's beat can change the tempo, for the whole song. At one moment the first counts.
    /// Going back returns to the tempo written there; going on past an ending or to the Coda
    /// keeps the one being played.
    private static func tempos(
        of song: Song, order: [Int], barStarts: [Int], swings: [Swing?]
    ) -> [Tempo] {
        let isPossible = 1...1000
        var written = song.measureHeaders.indices.map { _ in [Int: Int]() }
        for track in song.tracks {
            for (bar, measure) in track.measures.enumerated() where written.indices.contains(bar) {
                for voice in measure.voices {
                    var start = 0
                    for beat in voice.beats where beat.status != 0 {
                        if let tempo = beat.mixTableChange.map({ Int($0.tempo) }),
                            isPossible.contains(tempo), written[bar][start] == nil
                        {
                            written[bar][start] = tempo
                        }
                        start += units(beat)
                    }
                }
            }
        }
        let changes = written.map { $0.sorted { $0.key < $1.key } }
        let opening = Int(song.header.tempo)
        var before = isPossible.contains(opening) ? opening : 120
        let atStart = changes.map { bar in
            defer { before = bar.last?.value ?? before }
            return before
        }

        var tempos: [Tempo] = []
        var previous = Int.max
        for (bar, barStart) in zip(order, barStarts) {
            var all = changes[bar]
            if bar <= previous, all.first?.key != 0 { all.insert((0, atStart[bar]), at: 0) }
            for (start, tempo) in all where tempo != tempos.last?.bpm {
                let heard = swings[bar]?.heard(start) ?? start
                tempos.append(Tempo(start: crotchets(barStart + heard), bpm: tempo))
            }
            previous = bar
        }
        return tempos
    }
}

extension Note {
    /// A hammer-on, pull-off, legato slide (0x02) or shift slide (0x01).
    var joinsToNext: Bool {
        effects?.isHammer == true || (effects?.slide ?? 0) & 0x03 != 0
    }
}

extension Track {
    /// The MIDI note a fret sounds, or nil when the track has no such string or it is out of range.
    fileprivate func pitch(string: Int, fret: Int) -> Int? {
        guard string >= 1, string <= Int(stringCount), tuning.indices.contains(string - 1),
            (0..<100).contains(fret)
        else { return nil }
        let pitch = Int(tuning[string - 1]) + Int(capo) + fret
        return (0...127).contains(pitch) ? pitch : nil
    }
}

extension Array {
    /// How many come before the first that `isAfter`, when all of those come last.
    fileprivate func partition(_ isAfter: (Element) -> Bool) -> Int {
        var (low, high) = (0, count)
        while low < high {
            let middle = (low + high) / 2
            if isAfter(self[middle]) { high = middle } else { low = middle + 1 }
        }
        return low
    }
}
