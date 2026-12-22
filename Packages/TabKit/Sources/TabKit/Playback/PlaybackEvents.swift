/// What to play and when, for one track, with the bars in written order (S5.1).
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
    }

    public struct Tempo: Equatable, Sendable {
        /// In crotchets from the start of the song.
        public var start: Double
        /// Crotchets per minute.
        public var bpm: Int
    }

    public private(set) var notes: [Note] = []
    public private(set) var tempos: [Tempo] = []
    /// Where each bar starts, in crotchets.
    public private(set) var barStarts: [Double] = []
    /// The song's length in crotchets.
    public private(set) var length: Double = 0

    /// Positions are counted in whole parts of a tick, so tuplets never drift.
    private static let crotchet = 960 * BarCheck.parts

    public init(song: Song, track: Int) {
        guard song.tracks.indices.contains(track) else { return }
        var starts: [Int] = []
        var end = 0
        for bar in song.measureHeaders.indices {
            starts.append(end)
            end += Self.barLength(bar, in: song)
        }
        barStarts = starts.map(Self.crotchets)
        length = Self.crotchets(end)
        notes = Self.notes(of: song.tracks[track], barStarts: starts)
        tempos = Self.tempos(of: song, barStarts: starts)
    }

    /// Seconds from the start of the song to a place in it (in crotchets).
    public func seconds(at place: Double) -> Double {
        var seconds = 0.0
        for (index, tempo) in tempos.enumerated() where tempo.start < place {
            let next = index + 1 < tempos.count ? tempos[index + 1].start : .infinity
            seconds += (min(place, next) - tempo.start) * 60 / Double(tempo.bpm)
        }
        return seconds
    }

    // MARK: Building the list

    private static func crotchets(_ units: Int) -> Double { Double(units) / Double(crotchet) }

    /// A bar lasts as its time signature says, or as long as its longest voice when that is more.
    private static func barLength(_ bar: Int, in song: Song) -> Int {
        let voices = song.tracks.flatMap { track in
            track.measures.indices.contains(bar) ? track.measures[bar].voices : []
        }
        let longest = voices.map { $0.beats.reduce(0) { $0 + units($1) } }.max() ?? 0
        return max(0, song.timeSignature(ofBar: bar).ticks * BarCheck.parts, longest)
    }

    /// Empty beats take no time.
    private static func units(_ beat: Beat) -> Int { beat.status == 0 ? 0 : BarCheck.units(beat) }

    private static func notes(of track: Track, barStarts: [Int]) -> [Note] {
        struct Ringing {
            var index: Int
            var end: Int
        }
        var notes: [(start: Int, note: Note)] = []
        // By voice, then string: the note a held one would continue.
        var ringing: [Int: [Int: Ringing]] = [:]
        for (bar, barStart) in barStarts.enumerated() where track.measures.indices.contains(bar) {
            for (voice, content) in track.measures[bar].voices.enumerated() {
                var start = barStart
                for beat in content.beats where beat.status != 0 {
                    let end = start + units(beat)
                    for stored in beat.status == 2 ? [] : beat.notes {
                        guard let value = stored.value else { continue }
                        if value.isTie {
                            guard let held = ringing[voice]?[stored.string], held.end == start
                            else { continue }
                            let first = notes[held.index].start
                            notes[held.index].note.length = crotchets(end - first)
                            ringing[voice]?[stored.string]?.end = end
                            continue
                        }
                        ringing[voice]?[stored.string] = nil
                        guard end > start,
                            let pitch = track.pitch(string: stored.string, fret: Int(value.fret))
                        else { continue }
                        ringing[voice, default: [:]][stored.string] = Ringing(
                            index: notes.count, end: end)
                        notes.append(
                            (
                                start,
                                Note(
                                    bar: bar, voice: voice, string: stored.string,
                                    fret: Int(value.fret), pitch: pitch,
                                    velocity: velocity(stored.dynamic), isDead: value.isDead,
                                    start: crotchets(start), length: crotchets(end - start))
                            ))
                    }
                    start = end
                }
            }
        }
        return notes.sorted {
            ($0.start, $0.note.voice, $0.note.string) < ($1.start, $1.note.voice, $1.note.string)
        }
        .map(\.note)
    }

    /// Guitar Pro's eight dynamics, ppp to fff; a note that stores none is f.
    private static func velocity(_ dynamic: Int8?) -> Int {
        min(127, max(1, 15 + 16 * (Int(dynamic ?? 6) - 1)))
    }

    /// Any track's beat can change the tempo, for the whole song. At one moment the first counts.
    private static func tempos(of song: Song, barStarts: [Int]) -> [Tempo] {
        let isPossible = 1...1000
        let opening = Int(song.header.tempo)
        var changes = [0: isPossible.contains(opening) ? opening : 120]
        var found: Set<Int> = []
        for track in song.tracks {
            for (bar, measure) in track.measures.enumerated() where barStarts.indices.contains(bar)
            {
                for voice in measure.voices {
                    var start = barStarts[bar]
                    for beat in voice.beats where beat.status != 0 {
                        if let tempo = beat.mixTableChange.map({ Int($0.tempo) }),
                            isPossible.contains(tempo), found.insert(start).inserted
                        {
                            changes[start] = tempo
                        }
                        start += units(beat)
                    }
                }
            }
        }
        return changes.sorted { $0.key < $1.key }
            .map { Tempo(start: crotchets($0.key), bpm: $0.value) }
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
