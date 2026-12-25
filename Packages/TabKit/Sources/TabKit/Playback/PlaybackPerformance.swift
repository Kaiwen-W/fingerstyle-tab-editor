import Foundation

/// How the written notes are played on the guitar: when each string is struck and stopped, how,
/// and how its pitch moves, with the hits on the guitar. Times are in seconds from the start.
public struct PlaybackPerformance: Equatable, Sendable {
    public enum Attack: Equatable, Sendable {
        case plucked
        /// Not plucked: the fretting hand hammers on, pulls off or slides to it.
        case joined
        case tapped
        case popped
    }

    public enum Tone: Equatable, Sendable {
        case normal, palmMuted, dead, harmonic
    }

    public struct PitchPoint: Equatable, Sendable {
        public var time: Double
        /// Above (or below) the sound's own pitch.
        public var semitones: Double
    }

    public struct Vibrato: Equatable, Sendable {
        public var start: Double
        public var isWide: Bool
    }

    /// One string sounding, from its attack until it is stopped.
    public struct Sound: Equatable, Sendable {
        /// 0-based.
        public var bar: Int
        /// The beat it is written in, in ticks from its bar's start.
        public var tick = 0
        public var voice: Int
        /// 1 = highest.
        public var string: Int
        public var fret: Int
        /// The MIDI note heard; not a whole number for some harmonics.
        public var pitch: Double
        /// A harmonic is this overtone of its string (2 = an octave up); 1 for any other note.
        public var overtone = 1
        /// 1–127, accents and ghost notes included.
        public var velocity: Int
        public var attack: Attack
        public var tone: Tone
        public var isGrace: Bool
        public var start: Double
        public var stop: Double
        /// It stops because its string is played again or slapped, not because it is let go.
        public var isCutOff: Bool
        /// How the pitch moves: straight lines between the points. Empty when it doesn't.
        public var bend: [PitchPoint]
        public var vibrato: Vibrato?

        /// How far from its own pitch it is at a moment.
        public func semitones(at time: Double) -> Double {
            guard let after = bend.firstIndex(where: { $0.time > time }) else {
                return bend.last?.semitones ?? 0
            }
            guard after > 0 else { return bend[0].semitones }
            let (from, to) = (bend[after - 1], bend[after])
            let share = (time - from.time) / (to.time - from.time)
            return from.semitones + (to.semitones - from.semitones) * share
        }
    }

    /// The picking hand hitting the guitar.
    public struct Hit: Equatable, Sendable {
        public enum Kind: CaseIterable, Equatable, Sendable {
            case thump, slap, knock, golpe, nailSnare

            init(_ hit: GuitarHit) {
                self =
                    switch hit {
                    case .thump: .thump
                    case .knock: .knock
                    case .golpe: .golpe
                    case .nailSnare: .nailSnare
                    }
            }
        }

        public var kind: Kind
        public var bar: Int
        public var velocity: Int
        public var start: Double
    }

    public private(set) var sounds: [Sound] = []
    public private(set) var hits: [Hit] = []
    /// The notes as written, which this was made from.
    public private(set) var events = PlaybackEvents()

    /// Nothing to play.
    public init() {}

    /// For tests.
    init(sounds: [Sound], hits: [Hit]) { (self.sounds, self.hits) = (sounds, hits) }

    /// The whole song, or only `bars` (a loop). `swing`: 50 (light) to 100 (full).
    public init(song: Song, track: Int, bars: ClosedRange<Int>? = nil, swing: Int = 100) {
        self.init(
            of: song, track: track,
            events: PlaybackEvents(song: song, track: track, bars: bars, swing: swing))
    }

    /// Exactly these bars, one after the other: the ones an edit changed.
    public init(song: Song, track: Int, playing bars: [Int], swing: Int = 100) {
        self.init(
            of: song, track: track,
            events: PlaybackEvents(song: song, track: track, playing: bars, swing: swing))
    }

    private init(of song: Song, track: Int, events: PlaybackEvents) {
        guard song.tracks.indices.contains(track) else { return }
        self.events = events
        let guitar = song.tracks[track]
        hits = Self.hits(in: guitar, events: events)
        let strings = Dictionary(
            grouping: events.notes.compactMap { Played($0, on: guitar, events: events) },
            by: \.note.string)
        for played in strings.values { sounds += Self.sounds(of: played, on: guitar) }
        silenceSlappedStrings(of: guitar)
        sounds.sort { ($0.start, $0.voice, $0.string) < ($1.start, $1.voice, $1.string) }
    }

    // MARK: The hands' timing, in seconds

    /// How long an open or let-ring string goes on after its written end.
    private static let ringOn = 1.2
    private static let deadLength = 0.1
    private static let longestGrace = 0.1
    /// Between neighbouring strings.
    private static let brush = 0.013
    private static let roll = 0.04
    /// A slide leaves late, and is there just before the next note.
    private static let glide = 0.09
    private static let glideRest = 0.05
    private static let slideOut = 0.15

    // MARK: One string

    /// A written note with what is stored about it.
    private struct Played {
        struct Part {
            var stored: Note
            var isWideVibrato: Bool
            var start: Double
            var end: Double
        }

        var note: PlaybackEvents.Note
        var beat: Beat
        /// Where the beat starts in its bar.
        var tick: Int
        var parts: [Part]
        /// When its string is struck: later than written in a strum.
        var start: Double
        var end: Double
        var last: Part { parts[parts.count - 1] }

        /// Nil for a dead note in a slapped beat: that is the slap itself.
        init?(_ note: PlaybackEvents.Note, on track: Track, events: PlaybackEvents) {
            func beat(_ source: PlaybackEvents.Source) -> Beat {
                track.measures[source.bar].voices[source.voice].beats[source.beat]
            }
            guard let first = note.parts.first else { return nil }
            self.note = note
            self.beat = beat(first.source)
            tick = track.measures[first.source.bar].voices[first.source.voice]
                .beats[..<first.source.beat].reduce(0) { $0 + $1.ticks }
            if note.isDead, self.beat.effects?.slap == 2 { return nil }
            parts = note.parts.map { part in
                let beat = beat(part.source)
                return Part(
                    stored: beat.notes[part.source.note],
                    isWideVibrato: beat.effects?.isVibrato == true,
                    start: events.seconds(at: part.start), end: events.seconds(at: part.end))
            }
            start = parts[0].start
            end = parts[parts.count - 1].end
        }

        func has(_ effect: (NoteEffects) -> Bool) -> Bool {
            parts.contains { $0.stored.effects.map(effect) == true }
        }

        /// How late the strum reaches its string, within the first half of the beat.
        var strumDelay: Double {
            guard let strum = beat.strum else { return 0 }
            let strings = beat.notes.filter { $0.value?.isTie != true }.map(\.string)
            guard let highest = strings.min(), let lowest = strings.max() else { return 0 }
            let step = beat.isRolled ? PlaybackPerformance.roll : PlaybackPerformance.brush
            let most = (parts[0].end - parts[0].start) / 2 / Double(max(1, lowest - highest))
            return Double(strum == .down ? lowest - note.string : note.string - highest)
                * min(step, most)
        }
    }

    private static func sounds(of all: [Played], on track: Track) -> [Sound] {
        var sounds: [Sound] = []
        var previous: Played?
        for var played in oneAtATime(all) {
            let isJoined = joins(previous, to: played)
            if !isJoined { played.start += played.strumDelay }
            // The string stops for this note, or for its grace note.
            let last = sounds.last
            let own = grace(of: played, after: last)
            if let own { played.start = own.stop }
            if let previous, let last {
                sounds[sounds.count - 1] = stopped(
                    last, previous, before: own?.start ?? played.start,
                    fret: own?.fret ?? played.note.fret, at: played.parts[0].start,
                    isJoined: isJoined)
            }
            var sound = sound(of: played, on: track)
            if var own {
                if isJoined, own.tone != .dead { own.attack = .joined }
                sounds.append(own)
                let transition = played.parts[0].stored.effects?.grace?.transition ?? 0
                if transition != 0, own.tone != .dead, sound.tone != .dead {
                    sound.attack = .joined
                }
            } else if isJoined, isLegato(previous), sound.attack == .plucked {
                sound.attack = .joined
            }
            sounds.append(sound)
            previous = played
        }
        if let previous, let last = sounds.last {
            sounds[sounds.count - 1] = stopped(last, previous)
        }
        return sounds
    }

    /// Both voices can write the same moment on one string, but it is plucked once: for the
    /// melody's fret, as loud and as long as the two when they agree.
    private static func oneAtATime(_ all: [Played]) -> [Played] {
        var kept: [Played] = []
        for played in all {
            guard let last = kept.last, played.start <= last.start else {
                kept.append(played)
                continue
            }
            guard played.note.fret == last.note.fret, played.note.isDead == last.note.isDead else {
                continue
            }
            kept[kept.count - 1].end = max(last.end, played.end)
            kept[kept.count - 1].note.velocity = max(last.note.velocity, played.note.velocity)
        }
        return kept
    }

    private static func joins(_ previous: Played?, to next: Played) -> Bool {
        guard let previous, let from = next.note.joinedFrom else { return false }
        return previous.note.parts.last?.source == from && !previous.note.isDead
            && !next.note.isDead && next.parts[0].stored.effects?.harmonic == nil
    }

    /// A shift slide arrives at a note that is plucked.
    private static func isLegato(_ previous: Played?) -> Bool {
        let effects = previous?.last.stored.effects
        return effects?.isHammer == true || (effects?.slide ?? 0) & 0x02 != 0
    }

    // MARK: One sound

    /// Still without its end, which the next note on the string decides.
    private static func sound(of played: Played, on track: Track) -> Sound {
        let stored = played.parts[0].stored
        let effects = stored.effects
        let slide = effects?.slide ?? 0
        var tone = Tone.normal
        if played.note.isDead {
            tone = .dead
        } else if effects?.harmonic != nil {
            tone = .harmonic
        } else if effects?.isPalmMute == true {
            tone = .palmMuted
        }
        let attack: Attack =
            switch played.beat.effects?.slap {
            case 1: .tapped
            case 3: .popped
            default: .plucked
            }
        let (pitch, overtone) = pitch(of: played.note, effects?.harmonic, on: track)
        var sound = Sound(
            bar: played.note.bar, tick: played.tick, voice: played.note.voice,
            string: played.note.string,
            fret: played.note.fret, pitch: pitch, overtone: overtone,
            velocity: loudness(played.note.velocity, stored), attack: attack, tone: tone,
            isGrace: false, start: played.start, stop: played.end, isCutOff: false, bend: [])
        guard tone != .dead else { return sound }

        for part in played.parts where sound.vibrato == nil {
            if part.isWideVibrato || part.stored.effects?.isVibrato == true {
                sound.vibrato = Vibrato(
                    start: max(part.start, played.start), isWide: part.isWideVibrato)
            }
        }
        // From two frets away, where there are two.
        if slide & 0x30 != 0 {
            let from = slide & 0x10 != 0 ? -min(2, played.note.fret) : 2
            let lasts = min(glide, (played.end - played.start) / 2)
            sound.move(at: played.start, to: Double(from))
            sound.move(at: played.start + lasts, to: 0)
        }
        for part in played.parts {
            let start = max(part.start, played.start)
            for point in part.stored.effects?.bend?.points ?? [] {
                let share = min(1, max(0, Double(point.position) / 60))
                // Stored as 100 for a tone.
                sound.move(
                    at: start + (part.end - start) * share, to: Double(point.value) / 50)
            }
        }
        if sound.bend.allSatisfy({ $0.semitones == 0 }) { sound.bend = [] }
        return sound
    }

    /// The sound with its end, and the slide it leaves with. `next`: when the string is struck
    /// again, at which fret, and when that is written.
    private static func stopped(
        _ sound: Sound, _ played: Played, before next: Double? = nil, fret: Int = 0,
        at written: Double = 0, isJoined: Bool = false
    ) -> Sound {
        var sound = sound
        let slide = played.last.stored.effects?.slide ?? 0
        let slidesOut = slide & 0x0C != 0
        if sound.tone == .dead {
            sound.stop = min(played.end, sound.start + deadLength)
        } else if isJoined, let next {
            sound.stop = next
        } else if played.has(\.isStaccato) {
            sound.stop = sound.start + (played.end - sound.start) / 2
        } else if slidesOut || played.has(\.isPalmMute) {
            sound.stop = played.end
        } else if played.note.fret == 0 || sound.tone == .harmonic || played.has(\.isLetRing) {
            sound.stop = played.end + ringOn
        } else if let next, written <= played.end + 1e-6 {
            // Held until the hand gets there.
            sound.stop = max(next, played.end)
        } else {
            sound.stop = played.end
        }
        if let next, sound.stop >= next {
            sound.stop = next
            sound.isCutOff = true
        }
        guard sound.tone != .dead else { return sound }

        let length = sound.stop - sound.start
        if isJoined, slide & 0x03 != 0 {
            let arrives = sound.stop - min(glideRest, length / 4)
            sound.glide(
                from: arrives - min(glide, length / 2), until: arrives,
                to: Double(fret - played.note.fret))
        } else if slidesOut {
            let frets = slide & 0x08 != 0 ? 5 : -min(5, played.note.fret)
            sound.glide(
                from: sound.stop - min(slideOut, length / 2), until: sound.stop,
                to: Double(frets))
        }
        return sound
    }

    /// The quick note before a note, on its string: before the beat, or on it when marked so or
    /// when there is no time before. It never takes more than half of the note it shortens.
    private static func grace(of played: Played, after previous: Sound?) -> Sound? {
        let stored = played.parts[0].stored
        guard stored.value?.isTie != true, let grace = stored.effects?.grace else { return nil }
        let crotchet =
            (played.parts[0].end - played.parts[0].start)
            / (played.note.parts[0].end - played.note.parts[0].start)
        let written = crotchet * 4 / Double(1 << max(0, 7 - Int(min(grace.duration, 7))))
        var length = min(written, longestGrace)
        var start = played.start - length
        if grace.flags & 0x02 != 0 || start < 0 {
            length = min(length, (played.end - played.start) / 2)
            start = played.start
        } else if let previous {
            length = min(length, (played.start - previous.start) / 2)
            start = played.start - length
        }
        let isDead = grace.flags & 0x01 != 0
        let fret = min(99, Int(grace.fret))
        var sound = Sound(
            bar: played.note.bar, tick: played.tick, voice: played.note.voice,
            string: played.note.string,
            fret: fret, pitch: Double(played.note.pitch + fret - played.note.fret),
            velocity: PlaybackEvents.velocity(Int8(clamping: grace.dynamic)), attack: .plucked,
            tone: isDead ? .dead : .normal, isGrace: true, start: start, stop: start + length,
            isCutOff: true, bend: [])
        if grace.transition == GraceJoin.slide.rawValue, !isDead {
            sound.glide(
                from: start + length / 4, until: start + length * 3 / 4,
                to: Double(played.note.fret - fret))
        }
        return sound
    }

    /// Each dynamic is 16 apart: an accent is one louder, a heavy one two, a ghost note two softer.
    private static func loudness(_ velocity: Int, _ note: Note) -> Int {
        var steps = 0
        if note.isAccent { steps = 1 }
        if note.isHeavyAccent { steps = 2 }
        if note.isGhost { steps -= 2 }
        return min(127, max(min(velocity, 15), velocity + 16 * steps))
    }

    // MARK: Harmonics

    /// What is heard, and which overtone of its string that is.
    private static func pitch(
        of note: PlaybackEvents.Note, _ harmonic: Harmonic?, on track: Track
    ) -> (pitch: Double, overtone: Int) {
        var base = Double(note.pitch)
        let open =
            track.tuning.indices.contains(note.string - 1) ? track.tuning[note.string - 1] : 0
        let overtone = harmonic?.overtone(fret: note.fret, openPitch: Int(open)) ?? 1
        // A natural one counts from the open string, or the capo.
        if harmonic == .natural, overtone > 1 { base -= Double(note.fret) }
        return (base + 12 * log2(Double(overtone)), overtone)
    }

    // MARK: Hits on the guitar

    /// A slap lands on the two lowest strings (low E and A) and stops what rings on them. Notes
    /// played together with it sound.
    private mutating func silenceSlappedStrings(of track: Track) {
        let slaps = hits.filter { $0.kind == .slap }.map(\.start)
        guard !slaps.isEmpty else { return }
        for index in sounds.indices where sounds[index].string > Int(track.stringCount) - 2 {
            let sound = sounds[index]
            guard
                let slap = slaps.first(where: { $0 > sound.start + 1e-6 }),
                slap < sound.stop
            else { continue }
            sounds[index].stop = slap
            sounds[index].isCutOff = true
        }
    }

    /// One of each for a moment, whichever voices store it.
    private static func hits(in track: Track, events: PlaybackEvents) -> [Hit] {
        var written: [Int: [(units: Int, kind: Hit.Kind, velocity: Int)]] = [:]
        // Units are where it is heard: later than written in a swung pair.
        for (bar, measure) in track.measures.enumerated() {
            var found: [(units: Int, kind: Hit.Kind, velocity: Int)] = []
            for (number, voice) in measure.voices.enumerated() {
                var start = 0
                for beat in voice.beats where beat.status != 0 {
                    let swing = events.swings.indices.contains(bar) ? events.swings[bar] : nil
                    let heard = swing?.heard(start, voice: number) ?? start
                    let kinds =
                        beat.hits.map(Hit.Kind.init) + (beat.effects?.slap == 2 ? [.slap] : [])
                    // As loud as what is played with it.
                    let struck =
                        beat.status == 2 ? [] : beat.notes.filter { $0.value?.isTie != true }
                    let velocity =
                        struck.map { loudness(PlaybackEvents.velocity($0.dynamic), $0) }.max()
                        ?? PlaybackEvents.velocity(nil)
                    for kind in kinds {
                        if let same = found.firstIndex(where: {
                            $0.units == heard && $0.kind == kind
                        }) {
                            found[same].velocity = max(found[same].velocity, velocity)
                        } else {
                            found.append((heard, kind, velocity))
                        }
                    }
                    start += PlaybackEvents.units(beat)
                }
            }
            if !found.isEmpty { written[bar] = found.sorted { $0.units < $1.units } }
        }
        return zip(events.order, events.barStarts).flatMap { bar, barStart in
            (written[bar] ?? []).map { hit in
                Hit(
                    kind: hit.kind, bar: bar, velocity: hit.velocity,
                    start: events.seconds(at: barStart + PlaybackEvents.crotchets(hit.units)))
            }
        }
    }
}

extension PlaybackPerformance.Sound {
    /// Adds a point; one that would go back in time replaces the last instead.
    fileprivate mutating func move(at time: Double, to semitones: Double) {
        if let last = bend.last, last.time >= time { bend.removeLast() }
        bend.append(.init(time: max(time, bend.last?.time ?? time), semitones: semitones))
    }

    /// Moves to another pitch between two moments, from wherever a bend has it by then.
    fileprivate mutating func glide(from: Double, until: Double, to semitones: Double) {
        let now = self.semitones(at: from)
        bend.removeAll { $0.time >= from }
        bend += [.init(time: from, semitones: now), .init(time: until, semitones: semitones)]
    }
}
