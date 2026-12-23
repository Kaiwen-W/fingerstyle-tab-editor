import Foundation
import Testing

@testable import TabKit

/// How the written notes are played on the guitar (S5.3). At 120, a crotchet is half a second.
@Suite struct PlaybackTechniqueTests {
    typealias Performance = PlaybackPerformance

    private func song(_ bars: [([Beat], [Beat])], tempo: Int32 = 120) throws -> Song {
        var song = try GP5.read(Array(RepoFiles.data("Fixtures/generated/new-song.gp5")))
        song.header.tempo = tempo
        var header = song.measureHeaders[0]
        (header.numerator, header.denominator) = (4, 4)
        song.measureHeaders = bars.indices.map { index in
            var next = header
            if index > 0 { (next.numerator, next.denominator, next.keyChange) = (nil, nil, nil) }
            return next
        }
        song.tracks[0].measures = bars.map {
            Measure(voices: [Voice(beats: $0.0), Voice(beats: $0.1)], lineBreak: 0)
        }
        return song
    }

    private func play(_ melody: [Beat], _ thumb: [Beat] = []) throws -> Performance {
        Performance(song: try song([(melody, thumb)]), track: 0)
    }

    private func note(
        _ string: Int, _ fret: Int8, kind: UInt8 = 1, dynamic: Int8 = 6,
        _ change: (inout Note) -> Void = { _ in }
    ) -> Note {
        var note = Note(
            string: string, value: NoteValue(kind: kind, fret: fret), dynamic: dynamic)
        change(&note)
        return note
    }

    private func with(_ change: @escaping (inout NoteEffects) -> Void) -> (inout Note) -> Void {
        { note in
            var effects = note.effects ?? NoteEffects()
            change(&effects)
            note.effects = effects
        }
    }

    private var hammer: (inout Note) -> Void { with { $0.flags1 |= 0x02 } }
    private var letRing: (inout Note) -> Void { with { $0.flags1 |= 0x08 } }
    private var palmMute: (inout Note) -> Void { with { $0.flags2 |= 0x02 } }
    private func slide(_ bits: UInt8) -> (inout Note) -> Void { with { $0.slide = bits } }
    private func harmonic(_ harmonic: Harmonic) -> (inout Note) -> Void {
        with { $0.harmonic = harmonic }
    }
    private func grace(
        _ fret: UInt8, join: GraceJoin = .plain, flags: UInt8 = 0
    ) -> (inout Note) -> Void {
        with {
            $0.grace = Grace(
                fret: fret, dynamic: 6, transition: join.rawValue, duration: 2, flags: flags)
        }
    }

    /// -2 semibreve, -1 minim, 0 crotchet, 1 quaver.
    private func beat(
        _ duration: Int8, _ notes: Note..., change: (inout Beat) -> Void = { _ in }
    ) -> Beat {
        var beat = Beat(duration: duration, notes: notes)
        change(&beat)
        return beat
    }

    private func rest(_ duration: Int8, text: String? = nil) -> Beat {
        var beat = Beat(status: 2, duration: duration)
        beat.text = text
        return beat
    }

    private func effects(_ change: @escaping (inout BeatEffects) -> Void) -> (inout Beat) -> Void {
        { beat in
            var effects = beat.effects ?? BeatEffects()
            change(&effects)
            beat.effects = effects
        }
    }

    private func isClose(_ a: Double?, _ b: Double) -> Bool { abs((a ?? .infinity) - b) < 1e-6 }

    // MARK: How long a string sounds

    @Test func aFrettedNoteStopsAsWritten() throws {
        let list = try play([beat(0, note(2, 3)), rest(0), beat(-1, note(2, 5))])
        try #require(list.sounds.count == 2)
        #expect(isClose(list.sounds[0].start, 0) && isClose(list.sounds[0].stop, 0.5))
        #expect(!list.sounds[0].isCutOff)
        #expect(list.sounds[0].attack == .plucked && list.sounds[0].tone == .normal)
        #expect(list.sounds[0].bend.isEmpty && list.sounds[0].vibrato == nil)
    }

    /// Rings past its written end until its string is played again, or 1.2 seconds.
    @Test func letRingAndOpenStringsRingOn() throws {
        for ringing in [note(2, 3, letRing), note(2, 0)] {
            let replayed = try play([beat(0, ringing), rest(0), beat(-1, note(2, 5))])
            #expect(isClose(replayed.sounds.first?.stop, 1))
            #expect(replayed.sounds.first?.isCutOff == true)
            let alone = try play([beat(0, ringing), rest(0), rest(-1)])
            #expect(isClose(alone.sounds.first?.stop, 1.7))
            #expect(alone.sounds.first?.isCutOff == false)
        }
    }

    /// There is one string for both voices: the thumb's long note ends when the melody plays it.
    @Test func eitherVoiceStopsTheString() throws {
        let list = try play([rest(-1), beat(-1, note(4, 2))], [beat(-2, note(4, 0))])
        #expect(list.sounds.map(\.voice) == [1, 0])
        #expect(isClose(list.sounds.first?.stop, 1))
    }

    @Test func oneStringPlayedByBothVoicesAtOnceIsOnePluck() throws {
        let list = try play(
            [beat(0, note(4, 2, dynamic: 7)), rest(0), rest(-1)], [beat(-1, note(4, 2)), rest(-1)])
        try #require(list.sounds.count == 1)
        #expect(isClose(list.sounds[0].stop, 1))
        #expect(list.sounds[0].velocity == 111)
        // Two different frets can't both sound: the melody's does.
        let two = try play([beat(-2, note(4, 5))], [beat(-2, note(4, 2))])
        #expect(two.sounds.map(\.fret) == [5])
    }

    @Test func palmMutedNotesDoNotRingOn() throws {
        let list = try play([
            beat(0, note(6, 0, palmMute)),
            beat(
                0,
                note(5, 0) {
                    palmMute(&$0)
                    letRing(&$0)
                }), rest(-1),
        ])
        #expect(list.sounds.map(\.tone) == [.palmMuted, .palmMuted])
        #expect(isClose(list.sounds.first?.stop, 0.5) && isClose(list.sounds.last?.stop, 1))
    }

    @Test func staccatoIsHalfAsLong() throws {
        let list = try play([beat(0, note(1, 0, with { $0.flags2 |= 0x01 })), rest(0), rest(-1)])
        #expect(isClose(list.sounds.first?.stop, 0.25))
    }

    @Test func deadNotesAreShort() throws {
        let list = try play([beat(-2, note(3, 0, kind: 3))])
        #expect(list.sounds.map(\.tone) == [.dead])
        #expect(isClose(list.sounds.first?.stop, 0.1))
    }

    // MARK: Pitch

    /// A harmonic divides the string into equal parts, counted from the capo.
    @Test(arguments: [
        (Int8(12), 2.0), (7, 3), (19, 3), (5, 4), (24, 4), (4, 5), (9, 5), (16, 5), (3, 6),
    ])
    func naturalHarmonicsSoundAStringPart(fret: Int8, part: Double) throws {
        var input = try song([
            ([beat(0, note(6, fret, harmonic(.natural))), rest(0), rest(-1)], [])
        ])
        input.tracks[0].capo = 2
        let list = Performance(song: input, track: 0)
        #expect(isClose(list.sounds.first?.pitch, 42 + 12 * log2(part)))
        #expect(list.sounds.first?.tone == .harmonic)
        // The finger lifts off, so the string rings on.
        #expect(isClose(list.sounds.first?.stop, 1.7))
    }

    @Test func artificialAndTappedHarmonicsSoundAboveTheirFret() throws {
        // String 3 (G, 55) at fret 2 = 57.
        for (above, part) in [(12, 2.0), (7, 3), (5, 4)] {
            let kinds: [Harmonic] = [
                .artificial(fretsAbove: above, playedPitch: 57), .tapped(fret: UInt8(2 + above)),
            ]
            for kind in kinds {
                let list = try play([beat(-2, note(3, 2, harmonic(kind)))])
                #expect(isClose(list.sounds.first?.pitch, 57 + 12 * log2(part)))
                #expect(list.sounds.first?.tone == .harmonic)
            }
        }
    }

    @Test func aBendMovesThePitchOverTheNote() throws {
        let bend = with { $0.bend = Bend(quarterTones: 4, isReleased: true) }
        let list = try play([beat(-1, note(2, 5, bend)), rest(-1)])
        let sound = try #require(list.sounds.first)
        for (time, semitones) in [(0.0, 0.0), (1.0 / 6, 1), (1.0 / 3, 2), (0.5, 2), (1, 0)] {
            #expect(isClose(sound.semitones(at: time), semitones))
        }
    }

    /// The bend is over the first of the two tied notes, then stays up.
    @Test func aBendStaysUpInAHeldNote() throws {
        let bend = with { $0.bend = Bend(quarterTones: 2) }
        let list = try play([beat(-1, note(2, 5, bend)), beat(-1, note(2, 5, kind: 2))])
        let sound = try #require(list.sounds.first)
        #expect(list.sounds.count == 1 && isClose(sound.stop, 2))
        #expect(isClose(sound.semitones(at: 0.25), 0.5))
        #expect(isClose(sound.semitones(at: 0.5), 1) && isClose(sound.semitones(at: 1.9), 1))
    }

    @Test func vibratoStartsWhereItIsMarked() throws {
        let slight = with { $0.flags2 |= 0x40 }
        let own = try play([beat(-1, note(2, 5)), beat(-1, note(2, 5, kind: 2, slight))])
        #expect(own.sounds.map(\.vibrato) == [.init(start: 1, isWide: false)])
        let wide = try play([
            beat(-2, note(2, 5), note(3, 5, kind: 3), change: effects { $0.flags1 |= 0x02 })
        ])
        #expect(wide.sounds.first { $0.string == 2 }?.vibrato == .init(start: 0, isWide: true))
        let dead = try #require(wide.sounds.first { $0.string == 3 })
        #expect(dead.vibrato == nil)
    }

    // MARK: Joined notes

    @Test func hammerOnsAndPullOffsAreNotPlucked() throws {
        let list = try play([
            beat(0, note(2, 5, hammer)), beat(0, note(2, 7, hammer)), beat(-1, note(2, 5)),
        ])
        #expect(list.sounds.map(\.attack) == [.plucked, .joined, .joined])
        #expect(list.sounds.allSatisfy { $0.bend.isEmpty })
    }

    /// As drawn on the tab: past beats on other strings, but not past a rest.
    @Test func aJoinReachesPastOtherStrings() throws {
        let past = try play([
            beat(0, note(2, 5, hammer)), beat(0, note(1, 0)), beat(-1, note(2, 7)),
        ])
        let sounds = past.sounds.filter { $0.string == 2 }
        #expect(sounds.map(\.attack) == [.plucked, .joined])
        #expect(isClose(sounds.first?.stop, 1))
        let rested = try play([beat(0, note(2, 5, hammer)), rest(0), beat(-1, note(2, 7))])
        #expect(rested.sounds.map(\.attack) == [.plucked, .plucked])
        #expect(isClose(rested.sounds.first?.stop, 0.5))
    }

    /// The second time, another note comes first: nothing joins to it.
    @Test func aJoinIsNotCarriedThroughAJump() throws {
        var input = try song([
            ([beat(-1, note(2, 3)), beat(-1, note(2, 5, hammer))], []),
            ([beat(-2, note(2, 7))], []),
        ])
        input.measureHeaders[0].isRepeatOpen = true
        input.measureHeaders[0].repeatClose = 1
        let list = Performance(song: input, track: 0)
        #expect(list.sounds.map(\.fret) == [3, 5, 3, 5, 7])
        #expect(
            list.sounds.map(\.attack) == [.plucked, .plucked, .plucked, .plucked, .joined])
    }

    @Test func slidesGlideToTheNextNote() throws {
        for (bits, attack) in [(UInt8(0x02), Performance.Attack.joined), (0x01, .plucked)] {
            let list = try play([beat(-1, note(2, 5, slide(bits))), beat(-1, note(2, 9))])
            try #require(list.sounds.count == 2)
            #expect(list.sounds.map(\.attack) == [.plucked, attack])
            let first = list.sounds[0]
            // Leaves late, takes 90 ms and is there 50 ms before the next note.
            #expect(isClose(first.semitones(at: 0.85), 0))
            #expect(isClose(first.semitones(at: 0.905), 2))
            #expect(isClose(first.semitones(at: 0.95), 4) && isClose(first.semitones(at: 1), 4))
            #expect(isClose(first.stop, 1))
        }
    }

    @Test func slidesInAndOutMoveTwoAndFiveFrets() throws {
        func ends(_ bits: UInt8, fret: Int8) throws -> (Double, Double) {
            let list = try play([beat(-1, note(2, fret, slide(bits))), rest(-1)])
            let sound = try #require(list.sounds.first)
            #expect(isClose(sound.semitones(at: 0.5), 0) && isClose(sound.stop, 1))
            return (sound.semitones(at: 0), sound.semitones(at: 1))
        }
        #expect(try ends(0x10, fret: 7) == (-2, 0))
        #expect(try ends(0x20, fret: 7) == (2, 0))
        #expect(try ends(0x04, fret: 7) == (0, -5))
        #expect(try ends(0x08, fret: 7) == (0, 5))
        // There is nothing below the open string.
        #expect(try ends(0x10, fret: 1) == (-1, 0))
        #expect(try ends(0x04, fret: 3) == (0, -3))
    }

    // MARK: Grace notes and strums

    /// At 120, a grace note's demisemiquaver is 62.5 ms.
    @Test func graceNotesComeBeforeTheBeat() throws {
        for (join, attack) in [
            (GraceJoin.plain, Performance.Attack.plucked), (.hammer, .joined), (.slide, .joined),
        ] {
            let list = try play([beat(-1, note(2, 3)), beat(-1, note(2, 7, grace(5, join: join)))])
            try #require(list.sounds.count == 3)
            #expect(list.sounds.map(\.fret) == [3, 5, 7])
            #expect(list.sounds.map(\.isGrace) == [false, true, false])
            #expect(isClose(list.sounds[0].stop, 0.9375))
            #expect(isClose(list.sounds[1].start, 0.9375) && isClose(list.sounds[1].stop, 1))
            #expect(isClose(list.sounds[2].start, 1))
            #expect(list.sounds[2].attack == attack)
            #expect(isClose(list.sounds[1].semitones(at: 1), join == .slide ? 2 : 0))
        }
    }

    @Test func graceNotesOnTheBeatDelayTheirNote() throws {
        let marked = try play([rest(-1), beat(-1, note(2, 7, grace(5, flags: 0x02)))])
        #expect(marked.sounds.map(\.fret) == [5, 7])
        #expect(isClose(marked.sounds.first?.start, 1))
        #expect(isClose(marked.sounds.last?.start, 1.0625))
        // Nothing comes before the song.
        let first = try play([beat(-2, note(2, 7, grace(5)))])
        #expect(isClose(first.sounds.first?.start, 0))
        #expect(isClose(first.sounds.last?.start, 0.0625))
        let dead = try play([rest(-1), beat(-1, note(2, 7, grace(5, flags: 0x01)))])
        #expect(dead.sounds.map(\.tone) == [.dead, .normal])
    }

    /// A slow song's grace note is still quick.
    @Test func graceNotesAreAtMostATenthOfASecond() throws {
        let slow = try song([([rest(-1), beat(-1, note(2, 7, grace(5)))], [])], tempo: 40)
        #expect(isClose(Performance(song: slow, track: 0).sounds.first?.start, 2.9))
    }

    /// The stored "up" byte is a downward strum: low strings first.
    @Test func strumsCrossTheStrings() throws {
        func starts(_ stroke: Stroke, _ duration: Int8 = -1) throws -> [Int: Double] {
            let strummed = try play([
                beat(
                    duration, note(1, 3), note(2, 3), note(4, 3),
                    change: effects { $0.stroke = stroke })
            ])
            return Dictionary(uniqueKeysWithValues: strummed.sounds.map { ($0.string, $0.start) })
        }
        let down = try starts(Stroke(down: 0, up: 2))
        #expect(isClose(down[4], 0) && isClose(down[2], 0.026) && isClose(down[1], 0.039))
        let up = try starts(Stroke(down: 2, up: 0))
        #expect(isClose(up[1], 0) && isClose(up[2], 0.013) && isClose(up[4], 0.039))
        let rolled = try starts(Stroke(down: 0, up: 4))
        #expect(isClose(rolled[4], 0) && isClose(rolled[2], 0.08) && isClose(rolled[1], 0.12))
        // A roll fits in the first half of its beat, here a semiquaver (125 ms).
        #expect(isClose(try starts(Stroke(down: 0, up: 4), 2)[1], 0.0625))
    }

    @Test func aRepeatedStrumLeavesNoGap() throws {
        let strum = effects { $0.stroke = Stroke(down: 0, up: 2) }
        let list = try play([
            beat(-1, note(1, 3), note(4, 3), change: strum),
            beat(-1, note(1, 3), note(4, 3), change: strum),
        ])
        #expect(isClose(list.sounds.first { $0.string == 1 }?.stop, 1.039))
        #expect(list.sounds.first { $0.string == 1 }?.isCutOff == true)
    }

    // MARK: Loudness and the picking hand

    @Test func accentsAndGhostNotesChangeTheLoudness() throws {
        let list = try play([
            beat(0, note(2, 1, dynamic: 5) { $0.isAccent = true }),
            beat(0, note(2, 1, dynamic: 5) { $0.isHeavyAccent = true }),
            beat(0, note(2, 1, dynamic: 5) { $0.isGhost = true }),
            beat(1, note(2, 1, dynamic: 8) { $0.isAccent = true }),
            beat(1, note(2, 1, dynamic: 1) { $0.isGhost = true }),
        ])
        #expect(list.sounds.map(\.velocity) == [95, 111, 47, 127, 15])
    }

    @Test func tapsAndPopsAreStruckDifferently() throws {
        let list = try play([
            beat(-1, note(2, 7), change: effects { $0.slap = 1 }),
            beat(-1, note(2, 7), change: effects { $0.slap = 3 }),
        ])
        #expect(list.sounds.map(\.attack) == [.tapped, .popped])
        #expect(list.hits.isEmpty)
    }

    @Test func thumpsSoundWithNotesRestsAndHeldNotes() throws {
        var input = try song([
            (
                [
                    beat(0, note(2, 3, dynamic: 7)) { $0.text = "(T)" }, rest(0, text: "(T) hey"),
                    beat(0, note(2, 3)), beat(0, note(2, 3, kind: 2)) { $0.text = "(T)" },
                ], [rest(0, text: "(T)"), rest(0), rest(-1)]
            )
        ])
        input.measureHeaders[0].repeatClose = 1
        let list = Performance(song: input, track: 0)
        // One for each moment, whichever voice stores it, and again in the repeat.
        #expect(list.hits.map(\.start) == [0, 0.5, 1.5, 2, 2.5, 3.5])
        #expect(list.hits.allSatisfy { $0.kind == .thump && $0.bar == 0 })
        #expect(list.hits.prefix(3).map(\.velocity) == [111, 95, 95])
    }

    /// Dead notes in a slapped beat are the slap itself.
    @Test func slapsSoundWithTheirNotes() throws {
        let slap = effects { $0.slap = 2 }
        let list = try play([
            beat(-1, note(2, 3), note(5, 0, kind: 3), change: slap),
            beat(-1, note(5, 0, kind: 3), change: slap),
        ])
        #expect(list.hits.map(\.kind) == [.slap, .slap])
        #expect(list.hits.map(\.start) == [0, 1])
        #expect(list.sounds.map(\.string) == [2])
    }

    /// The hand lands on the low E and A strings, so it stops those and no others.
    @Test func aSlapSilencesOnlyTheTwoLowestStrings() throws {
        let slap = effects { $0.slap = 2 }
        let ringing = (1...6).map { note($0, 3, letRing) }
        var chord = Beat(duration: 0, notes: ringing)
        chord.effects = nil
        let list = try play([chord, beat(0, note(2, 5), change: slap), rest(-1)])
        #expect(list.hits.map(\.start) == [0.5])
        for sound in list.sounds where sound.start == 0 {
            switch sound.string {
            case 5, 6: #expect(sound.stop == 0.5 && sound.isCutOff)
            case 2: #expect(sound.stop == 0.5)  // played again
            default: #expect(sound.stop > 1)
            }
        }
        // A thump on the body stops nothing.
        let thumped = try play([chord, beat(0, note(2, 5)) { $0.text = "(T)" }, rest(-1)])
        #expect(thumped.sounds.filter { $0.string > 2 }.allSatisfy { $0.stop > 1 })
    }

    @Test func aLowNotePlayedWithTheSlapRings() throws {
        let slap = effects { $0.slap = 2 }
        let list = try play([
            beat(0, note(6, 3, letRing), note(5, 2, letRing), change: slap), rest(0),
            beat(-1, note(1, 0), change: slap),
        ])
        // It starts with the first slap and stops at the second.
        #expect(list.sounds.filter { $0.string >= 5 }.map(\.stop) == [1, 1])
    }

    /// Held through the slap or not, the string is silent afterwards; also when the thumb wrote it.
    @Test func aHeldLowNoteStaysSilentAfterTheSlap() throws {
        let slap = effects { $0.slap = 2 }
        let list = try play(
            [rest(0), beat(0, note(1, 3), change: slap), rest(-1)],
            [beat(-1, note(6, 3)), beat(-1, note(6, 3, kind: 2))])
        #expect(list.sounds.filter { $0.string == 6 }.map(\.stop) == [0.5])
    }

    // MARK: The readable list

    @Test func theListSaysHowEachNoteIsPlayed() throws {
        let bend = with { $0.bend = Bend(quarterTones: 4) }
        let input = try song([
            (
                [
                    beat(0, note(2, 5, hammer)) { $0.text = "(T)" },
                    beat(0, note(2, 7, slide(0x02))), beat(0, note(2, 9, grace(8))),
                    beat(0, note(2, 5, bend)),
                ], []
            )
        ])
        let lines = Performance.text(input, track: 0).split(separator: "\n").map {
            $0.split(separator: " ").joined(separator: " ")
        }
        #expect(
            lines == [
                "starts lasts string fret pitch loudness how",
                "bar 1",
                "0:00.000 thump f",
                "0:00.000 0.500 s B 5 E4 f plucked",
                "0:00.500 0.438 s B 7 F#4 f joined, moves +1",
                "0:00.938 0.063 s B 8 G4 f joined, grace note",
                "0:01.000 0.500 s B 9 G#4 f plucked",
                "0:01.500 0.500 s B 5 E4 f plucked, moves +2",
            ])
    }

    // MARK: Every file

    /// Whatever is written, a string plays one sound at a time and every sound lasts.
    @Test func aStringPlaysOneSoundAtATime() throws {
        let folders = ["Fixtures/generated", "gp5-examples"]
        var count = 0
        for folder in folders {
            let url = RepoFiles.url(folder)
            for file in try FileManager.default.contentsOfDirectory(atPath: url.path).sorted()
            where file.hasSuffix(".gp5") {
                let input = try GP5.read(Array(Data(contentsOf: url.appending(path: file))))
                for track in input.tracks.indices {
                    let list = Performance(song: input, track: track)
                    #expect(list.sounds.map(\.start) == list.sounds.map(\.start).sorted())
                    for (string, sounds) in Dictionary(grouping: list.sounds, by: \.string) {
                        #expect(
                            sounds.allSatisfy { $0.start >= 0 && $0.stop > $0.start },
                            "\(file) string \(string)")
                        for (sound, next) in zip(sounds, sounds.dropFirst()) {
                            #expect(sound.stop <= next.start, "\(file) string \(string)")
                        }
                        for sound in sounds {
                            #expect(sound.bend.map(\.time) == sound.bend.map(\.time).sorted())
                        }
                    }
                    count += list.sounds.count
                }
            }
        }
        #expect(count > 2500)
    }
}
