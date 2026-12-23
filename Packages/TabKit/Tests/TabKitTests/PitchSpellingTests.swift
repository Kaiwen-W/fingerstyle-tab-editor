import CoreGraphics
import Foundation
import Testing

@testable import TabKit
@testable import TabRender

/// Pitches on the staff (S6.1, look B with 1b 2a 3a): which line or space each note goes on, how
/// it is spelled, which signs it needs, and where the staff's marks go above the tab.
@Suite struct PitchSpellingTests {
    private let softSpot = "gp5-examples/soft-spot.gp5"
    private let noPunctuation = "gp5-examples/no-punctuation.gp5"
    private let structure = "Fixtures/generated/structure.gp5"

    private func file(_ path: String) throws -> Song {
        try GP5.read(Array(RepoFiles.data(path)))
    }

    /// A 4/4 song in standard tuning: each bar's voice 1 and voice 2, and a key per bar.
    private func song(
        _ bars: [([Beat], [Beat])], keys: [(sharps: Int8, minor: Bool)] = [(0, false)]
    )
        throws -> Song
    {
        var song = try file("Fixtures/generated/new-song.gp5")
        song.header.key = keys[0].sharps
        let header = song.measureHeaders[0]
        song.measureHeaders = bars.indices.map { index in
            var next = header
            if index > 0 {
                next.numerator = nil
                next.denominator = nil
            }
            next.keyChange =
                keys.indices.contains(index)
                ? KeyChange(root: keys[index].sharps, type: keys[index].minor ? 1 : 0) : nil
            return next
        }
        song.tracks[0].measures = bars.map {
            Measure(voices: [Voice(beats: $0.0), Voice(beats: $0.1)], lineBreak: 0)
        }
        return song
    }

    private enum Kind: UInt8 {
        case struck = 1
        case held = 2
        case dead = 3
    }

    private func beat(
        _ frets: [(string: Int, fret: Int8)], _ kind: Kind = .struck, duration: Int8 = 0,
        harmonic: Harmonic? = nil
    ) -> Beat {
        Beat(
            duration: duration,
            notes: frets.map {
                var note = Note(
                    string: $0.string, value: NoteValue(kind: kind.rawValue, fret: $0.fret),
                    dynamic: 6)
                if let harmonic {
                    var effects = NoteEffects()
                    effects.harmonic = harmonic
                    note.effects = effects
                }
                return note
            })
    }

    private func beat(_ string: Int, _ fret: Int8, _ kind: Kind = .struck) -> Beat {
        beat([(string, fret)], kind)
    }

    private func rest(_ duration: Int8 = 0) -> Beat { Beat(status: 2, duration: duration) }

    private func names(_ staff: StaffNotes, bar: Int = 0, voice: Int = 0) -> [String] {
        guard staff.bars.indices.contains(bar) else { return [] }
        return staff.bars[bar].filter { $0.voice == voice }.map {
            $0.notes.map(\.pitch.name).joined(separator: " ")
        }
    }

    /// The signs written in a bar, in order: "♯", "♭", "♮", "(♮)", or "-" for a note with none.
    private func signs(_ staff: StaffNotes, bar: Int = 0, voice: Int = 0) -> [String] {
        guard staff.bars.indices.contains(bar) else { return [] }
        return staff.bars[bar].filter { $0.voice == voice }.flatMap(\.notes).map { note in
            guard let sign = note.sign else { return "-" }
            let text = [-1: "♭", 0: "♮", 1: "♯"][sign.alteration] ?? "?"
            return sign.isReminder ? "(\(text))" : text
        }
    }

    // MARK: Lines and spaces

    /// Treble clef 8vb: written an octave above what sounds. 0 is the bottom line, 8 the top.
    @Test(arguments: [
        (1, 0, "E5", 7), (2, 0, "B4", 4), (3, 0, "G4", 2), (4, 0, "D4", -1), (5, 0, "A3", -4),
        (6, 0, "E3", -7), (1, 1, "F5", 8), (1, 12, "E6", 14), (2, 1, "C5", 5), (3, 2, "A4", 3),
        (5, 3, "C4", -2),
    ])
    func openStringsAndFretsHaveTheirPlace(string: Int, fret: Int, name: String, place: Int) throws
    {
        let staff = StaffNotes(song: try song([([beat(string, Int8(fret))], [])]), track: 0)
        let note = try #require(staff.bars.first?.first?.notes.first)
        #expect(note.pitch.name == name)
        #expect(note.pitch.place == place)
        #expect(note.string == string)
    }

    @Test func theCapoIsNotCountedButTheTuningIs() throws {
        var input = try song([([beat(6, 0), beat(6, 2)], [])])
        input.tracks[0].capo = 4
        #expect(names(StaffNotes(song: input, track: 0)) == ["E3", "F♯3"])
        input.tracks[0].tuning[5] = 38  // drop D
        #expect(names(StaffNotes(song: input, track: 0)) == ["D3", "E3"])
    }

    @Test func aChordIsReadLowestFirst() throws {
        let staff = StaffNotes(
            song: try song([([beat([(1, 0), (3, 0), (5, 3)]), rest()], [beat(6, 3)])]), track: 0)
        #expect(names(staff) == ["C4 G4 E5", ""])
        #expect(names(staff, voice: 1) == ["G3"])
    }

    // MARK: Keys

    @Test(arguments: [
        (0, []), (1, [8]), (2, [8, 5]), (3, [8, 5, 9]), (4, [8, 5, 9, 6]), (5, [8, 5, 9, 6, 3]),
        (6, [8, 5, 9, 6, 3, 7]), (7, [8, 5, 9, 6, 3, 7, 4]), (-1, [4]), (-2, [4, 7]),
        (-3, [4, 7, 3]), (-4, [4, 7, 3, 6]), (-5, [4, 7, 3, 6, 2]), (-6, [4, 7, 3, 6, 2, 5]),
        (-7, [4, 7, 3, 6, 2, 5, 1]),
    ])
    func keySignaturesUseThePrintedPlaces(sharps: Int, places: [Int]) {
        #expect(StaffKey(sharps: sharps).places == places)
    }

    @Test func aKeyChangesItsOwnLetters() {
        // C D E F G A B
        let altered = { (sharps: Int) in
            (0..<7).map { StaffKey(sharps: sharps).alteration(ofLetter: $0) }
        }
        #expect(altered(0) == [0, 0, 0, 0, 0, 0, 0])
        #expect(altered(1) == [0, 0, 0, 1, 0, 0, 0])
        #expect(altered(3) == [1, 0, 0, 1, 1, 0, 0])
        #expect(altered(-2) == [0, 0, -1, 0, 0, 0, -1])
        #expect(altered(-7) == [-1, -1, -1, -1, -1, -1, -1])
    }

    /// The twelve notes from C, in each key.
    @Test(arguments: [
        (0, false, "C D♭ D E♭ E F F♯ G A♭ A B♭ B"),
        (1, false, "C C♯ D E♭ E F F♯ G A♭ A B♭ B"),
        (4, false, "C C♯ D D♯ E F F♯ G G♯ A A♯ B"),
        (-3, false, "C D♭ D E♭ E F G♭ G A♭ A B♭ B"),
        (0, true, "C C♯ D D♯ E F F♯ G G♯ A B♭ B"),
        (-1, true, "C C♯ D E♭ E F F♯ G G♯ A B♭ B"),
    ])
    func theUsualNamesInAKey(sharps: Int, minor: Bool, expected: String) {
        let key = StaffKey(sharps: sharps, isMinor: minor)
        let found = (60..<72).map { midi in
            String(key.usualPitch(midi).name.dropLast())
        }
        #expect(found.joined(separator: " ") == expected)
    }

    /// However a note is spelled, it is still that note, and the key's own notes need no sign.
    @Test func everyKeySpellsEveryNoteCorrectly() {
        let naturals = [0, 2, 4, 5, 7, 9, 11]
        for sharps in -7...7 {
            for minor in [false, true] {
                let key = StaffKey(sharps: sharps, isMinor: minor)
                let own = Set(
                    naturals.indices.map { (naturals[$0] + key.alteration(ofLetter: $0) + 12) % 12 }
                )
                #expect(own.count == 7)
                for midi in 40...100 {
                    let pitch = key.usualPitch(midi)
                    let sound = (pitch.octave + 1) * 12 + naturals[pitch.letter] + pitch.alteration
                    #expect(sound == midi, "\(sharps) \(minor) \(midi): \(pitch.name)")
                    let needsSign = pitch.alteration != key.alteration(ofLetter: pitch.letter)
                    #expect(needsSign != own.contains(midi % 12), "\(sharps) \(minor) \(midi)")
                }
            }
        }
    }

    // MARK: Sharp or flat (2a)

    /// A note outside the key follows the tune: G major, on the G string (fret 1 is G♯ or A♭).
    @Test(arguments: [
        ([1, 2], "G♯4"),  // one up
        ([1, 3], "G♯4"),  // two up
        ([1, 0], "A♭4"),  // one down
        ([1], "A♭4"),  // nothing after it: the usual name
        ([1, 5], "A♭4"),  // a jump: the usual name
        ([1, 1, 2], "G♯4"),  // repeats are skipped
        ([6, 7], "C♯5"), ([6, 5], "D♭5"), ([6, 12], "C♯5"),
        ([10, 9], "F5"),  // F has one everyday name
    ])
    func notesOutsideTheKeyFollowTheTune(frets: [Int], expected: String) throws {
        let staff = StaffNotes(
            song: try song([(frets.map { beat(3, Int8($0)) }, [])], keys: [(1, false)]), track: 0)
        #expect(names(staff).first == expected)
    }

    @Test func theTuneIsFollowedIntoTheNextBarOnly() throws {
        let one = beat(3, 1)
        let up = beat(3, 2)
        let next = StaffNotes(
            song: try song([([one], []), ([up], [])], keys: [(1, false)]), track: 0)
        #expect(names(next) == ["G♯4"])
        let later = StaffNotes(
            song: try song([([one], []), ([rest(-2)], []), ([up], [])], keys: [(1, false)]),
            track: 0)
        #expect(names(later) == ["A♭4"])
    }

    @Test func theNearestNoteOfTheNextChordInTheSameVoiceCounts() throws {
        // Voice 1 goes on to A (one up) under a high E; voice 2 goes down to G.
        let staff = StaffNotes(
            song: try song(
                [([beat(3, 1), beat([(3, 2), (1, 0)])], [beat(4, 6), beat(4, 5)])],
                keys: [(1, false)]), track: 0)
        #expect(names(staff) == ["G♯4", "A4 E5"])
        #expect(names(staff, voice: 1) == ["A♭4", "G4"])
    }

    @Test func aHeldNoteKeepsItsSpelling() throws {
        let staff = StaffNotes(
            song: try song(
                [([beat(3, 1)], []), ([beat(3, 0, .held), beat(3, 0)], [])], keys: [(1, false)]),
            track: 0)
        // Held over the bar line, then down to G: both are A♭ and the held one has no sign.
        #expect(names(staff) == ["A♭4"])
        #expect(names(staff, bar: 1) == ["A♭4", "G4"])
        #expect(signs(staff, bar: 1) == ["-", "-"])
        #expect(staff.bars.last?.first?.notes.first?.isHeld == true)
    }

    // MARK: Signs and reminders (3a)

    @Test func aSignLastsToTheEndOfItsBar() throws {
        // C major: F♯ F♯ F F♯ with a low B between them, then F♯ again in the next bar.
        let tune = [2, 2, 1, 2].flatMap { [beat(1, $0), beat(2, 0)] }
        let staff = StaffNotes(
            song: try song([(tune, []), ([beat(1, 2)], [])]), track: 0)
        #expect(names(staff).filter { $0 != "B4" } == ["F♯5", "F♯5", "F5", "F♯5"])
        #expect(signs(staff) == ["♯", "-", "-", "-", "♮", "-", "♯", "-"])
        #expect(signs(staff, bar: 1) == ["♯"])
    }

    @Test func aSignCountsForBothVoicesButOneOctave() throws {
        // F♯5 in voice 1, then F♯4 and F♯5 in voice 2.
        let staff = StaffNotes(
            song: try song([
                ([beat(1, 2)], [rest(), beat(4, 4), beat(2, 7)])
            ]), track: 0)
        #expect(signs(staff) == ["♯"])
        #expect(signs(staff, voice: 1) == ["♯", "-"])
    }

    @Test func notesOfTheKeyNeedNoSign() throws {
        let staff = StaffNotes(
            song: try song(
                [([beat(1, 2), beat(1, 1), beat(1, 2)], [])], keys: [(1, false)]), track: 0)
        #expect(signs(staff) == ["-", "♮", "♯"])
    }

    @Test func deadNotesHaveNoSignAndChangeNothing() throws {
        let staff = StaffNotes(
            song: try song([([beat(1, 2, .dead), beat(1, 2)], [])]), track: 0)
        #expect(signs(staff) == ["-", "♯"])
        #expect(staff.bars.first?.first?.notes.first?.isDead == true)
    }

    @Test func aReminderInTheVeryNextBar() throws {
        let sharp = beat(1, 2)
        let plain = beat(1, 1)
        let staff = StaffNotes(
            song: try song([
                ([sharp], []), ([beat(4, 3), plain, plain], []), ([plain], []),
            ]), track: 0)
        #expect(signs(staff) == ["♯"])
        // F an octave lower needs none; the first F at the same place does; the bar after doesn't.
        #expect(signs(staff, bar: 1) == ["-", "(♮)", "-"])
        #expect(signs(staff, bar: 2) == ["-"])
    }

    @Test func noReminderAfterACancelledSignARestBarOrAKeyChange() throws {
        let sharp = beat(1, 2)
        let plain = beat(1, 1)
        let low = beat(2, 0)
        let cancelled = StaffNotes(
            song: try song([([sharp, low, plain], []), ([plain], [])]), track: 0)
        #expect(signs(cancelled) == ["♯", "-", "♮"])
        #expect(signs(cancelled, bar: 1) == ["-"])
        let rested = StaffNotes(
            song: try song([([sharp], []), ([rest(-2)], []), ([plain], [])]), track: 0)
        #expect(signs(rested, bar: 2) == ["-"])
        let changed = StaffNotes(
            song: try song([([sharp, low], []), ([plain], [])], keys: [(0, false), (-1, false)]),
            track: 0)
        #expect(signs(changed, bar: 1) == ["-"])
    }

    // MARK: Harmonics

    /// Natural harmonics are written at the pitch that sounds. The B string, open B4 as written.
    @Test(arguments: [
        (12, "B5"), (7, "F♯6"), (19, "F♯6"), (5, "B6"), (24, "B6"), (4, "D♯7"), (9, "D♯7"),
        (1, "C5"),  // not a harmonic's place: as fretted
    ])
    func naturalHarmonicsAreWrittenAsHeard(fret: Int, name: String) throws {
        let staff = StaffNotes(
            song: try song(
                [([beat([(2, Int8(fret))], harmonic: .natural)], [])], keys: [(4, false)]),
            track: 0)
        #expect(names(staff) == [name])
    }

    @Test func playbackAndTheStaffAgreeAboutHarmonics() throws {
        for fret in 1...24 {
            var input = try song([([beat([(2, Int8(fret))], harmonic: .natural)], [])])
            input.tracks[0].capo = 0
            let heard = try #require(
                PlaybackPerformance(song: input, track: 0).sounds.first?.pitch)
            let pitch = try #require(
                StaffNotes(song: input, track: 0).bars.first?.first?.notes.first?.pitch)
            let written =
                (pitch.octave + 1) * 12 + [0, 2, 4, 5, 7, 9, 11][pitch.letter]
                + pitch.alteration
            #expect(abs(Double(written - 12) - heard) <= 0.5, "fret \(fret)")
        }
    }

    // MARK: The user's songs

    @Test func noPunctuationBarFiveRisesToA() throws {
        let staff = StaffNotes(song: try file(noPunctuation), track: 0)
        try #require(staff.bars.count == 83)
        let bass = names(staff, bar: 4, voice: 1)
        #expect(bass.contains("G♯3"))
        #expect(!bass.joined().contains("A♭"))
    }

    @Test func remindersAreWhereTheDesignPageSaid() throws {
        let bars = { (path: String) in
            StaffNotes(song: try self.file(path), track: 0).bars.enumerated().filter {
                $0.element.contains { $0.notes.contains { $0.sign?.isReminder == true } }
            }.map { $0.offset + 1 }
        }
        #expect(try bars(noPunctuation) == [62, 82])
        #expect(try bars(softSpot) == [])
    }

    /// Every note of both songs, against playback (whose pitches were checked with MuseScore):
    /// written an octave higher than it sounds without the capo.
    @Test func theStaffWritesWhatIsPlayed() throws {
        for path in [softSpot, noPunctuation] {
            let song = try file(path)
            let written = StaffNotes(song: song, track: 0).bars.joined().flatMap(\.notes)
                .filter { !$0.isHeld }.map {
                    ($0.pitch.octave + 1) * 12 + WrittenPitch.semitones[$0.pitch.letter]
                        + $0.pitch.alteration
                }
            let played = PlaybackEvents(song: song, track: 0).notes.map {
                Int($0.pitch) - Int(song.tracks[0].capo) + 12
            }
            #expect(written.count > 1000)
            #expect(written.sorted() == played.sorted(), "\(path)")
        }
    }

    @Test func softSpotKeepsItsFlatThird() throws {
        // The Cm6 chords of bars 8 and 16: E♭, not D♯.
        let staff = StaffNotes(song: try file(softSpot), track: 0)
        try #require(staff.bars.count == 89)
        for bar in [7, 15] {
            let all = names(staff, bar: bar, voice: 1).joined(separator: " ")
            #expect(all.contains("E♭4") && !all.contains("D♯"), "bar \(bar + 1): \(all)")
        }
    }

    // MARK: Layout

    private func layout(_ song: Song, width: CGFloat = 760, notation: Bool = true) -> TabLayout {
        var style = TabStyle.standard
        style.showNotation = notation
        return TabLayout(song: song, track: 0, width: width, style: style)
    }

    @Test func theTabAloneHasNoStaff() throws {
        let plain = layout(try file(softSpot), notation: false)
        #expect(plain == TabLayout(song: try file(softSpot), track: 0, width: 760))
        #expect(plain.lines.allSatisfy { $0.staff == nil })
    }

    @Test func fiveLinesSevenPointsApartAboveTheTab() throws {
        for line in layout(try file(softSpot)).lines {
            let staff = try #require(line.staff)
            try #require(staff.lineYs.count == 5)
            for (above, below) in zip(staff.lineYs, staff.lineYs.dropFirst()) {
                #expect(abs(below - above - 7) < 0.001)
            }
            #expect(staff.frame.minY >= line.chordBaseline)
            #expect(staff.frame.maxY <= line.staffTop)
        }
    }

    @Test func eachLineStartsWithClefAndKey() throws {
        for line in layout(try file(softSpot)).lines {
            let staff = try #require(line.staff)
            #expect(staff.clef.minX > line.staffLeft)
            let key = staff.keySigns.filter { $0.frame.maxX <= line.bars[0].left }
            #expect(key.map(\.glyph) == [.sharp])
            #expect(key.map(\.place) == [8])
            #expect((key.first?.frame.minX ?? 0) > staff.clef.maxX)
        }
    }

    @Test func aHeadSitsOnItsPlaceRightAboveItsNumber() throws {
        for path in [softSpot, noPunctuation] {
            let song = try file(path)
            let notes = StaffNotes(song: song, track: 0)
            var count = 0
            for line in layout(song).lines {
                let staff = try #require(line.staff)
                for head in staff.heads {
                    let y = staff.lineYs[4] - CGFloat(head.place) * 3.5
                    #expect(abs(head.frame.midY - y) < 0.001)
                }
                count += staff.heads.count
                for bar in line.bars {
                    for moment in bar.moments {
                        let heads = staff.heads.filter {
                            $0.bar == bar.index && $0.tick == moment.tick
                        }
                        #expect(
                            heads.isEmpty
                                || heads.contains { abs($0.frame.midX - moment.x) < 0.001 },
                            "\(path) bar \(bar.index + 1) tick \(moment.tick)")
                    }
                }
            }
            #expect(count == notes.bars.joined().map(\.notes.count).reduce(0, +))
            #expect(count > 1000)
        }
    }

    @Test func headsFollowTheNoteLength() throws {
        let staff = try #require(
            layout(
                try song([
                    ([beat([(1, 0)], duration: -1), beat(1, 0), beat(1, 0, .dead)], []),
                    ([beat([(1, 0)], duration: -2)], []),
                ])
            ).lines.first?.staff)
        #expect(staff.heads.map(\.glyph) == [.halfHead, .blackHead, .deadHead, .wholeHead])
    }

    /// Short lines for notes above and below the five.
    @Test func ledgerLines() throws {
        func count(_ string: Int, _ fret: Int8) throws -> Int {
            let layout = layout(try song([([beat(string, fret)], [])]))
            return try #require(layout.lines.first?.staff).ledgerLines.count
        }
        #expect(try count(4, 0) == 0)  // D4 hangs below the bottom line
        #expect(try count(5, 3) == 1)  // C4
        #expect(try count(5, 2) == 1)  // B3
        #expect(try count(5, 0) == 2)  // A3
        #expect(try count(6, 0) == 3)  // E3
        #expect(try count(1, 3) == 0)  // G5 sits on the top line
        #expect(try count(1, 5) == 1)  // A5
        #expect(try count(1, 12) == 3)  // E6
    }

    /// A second in a chord, and voices a step apart, stand side by side.
    @Test func neighboursDoNotCoverEachOther() throws {
        // C4 and D4 in one chord; then B4 over A4 in two voices.
        for bars in [
            [([beat([(5, 3), (4, 0)])], [Beat]())], [([beat(2, 0)], [beat(3, 2)])],
        ] {
            let staff = try #require(layout(try song(bars)).lines.first?.staff)
            try #require(staff.heads.count == 2)
            let (one, other) = (staff.heads[0].frame, staff.heads[1].frame)
            #expect(!one.insetBy(dx: 1, dy: 0.2).intersects(other.insetBy(dx: 1, dy: 0.2)))
        }
    }

    /// Nothing on the staff covers anything else, at any window size.
    @Test(arguments: [500, 760, 1000])
    func marksOnTheStaffDoNotOverlap(width: Int) throws {
        for path in [softSpot, noPunctuation, structure] {
            for line in layout(try file(path), width: CGFloat(width)).lines {
                let staff = try #require(line.staff)
                #expect(line.staffRight <= CGFloat(width) + 0.001)
                let signs = staff.signs.map { ($0.frame, "sign") }
                let marks =
                    signs + staff.keySigns.map { ($0.frame, "key") } + [(staff.clef, "clef")]
                    + staff.timeSignatures.map { ($0.upper.union($0.lower), "time") }
                    + staff.repeatDots.map {
                        (CGRect(x: $0.x - 1, y: $0.y - 1, width: 2, height: 2), "dot")
                    }
                for (index, mark) in marks.enumerated() {
                    let box = mark.0.insetBy(dx: 0.1, dy: 0.1)
                    let place = "\(path) bars \(line.bars[0].index + 1)…: \(mark.1)"
                    for other in marks[(index + 1)...] {
                        #expect(!box.intersects(other.0), "\(place) × \(other.1)")
                    }
                    for head in staff.heads {
                        #expect(!box.intersects(head.frame), "\(place) × head in \(head.bar + 1)")
                    }
                    for bar in line.bars {
                        #expect(!(box.minX < bar.right && box.maxX > bar.right), "\(place)")
                    }
                }
                for (index, head) in staff.heads.enumerated() {
                    for other in staff.heads[(index + 1)...]
                    where (other.bar, other.tick) != (head.bar, head.tick) {
                        #expect(
                            !head.frame.insetBy(dx: 0.1, dy: 0.1).intersects(other.frame),
                            "\(path) bar \(head.bar + 1)")
                    }
                    #expect(staff.frame.contains(head.frame))
                }
            }
        }
    }

    @Test func timeSignaturesAreOnTheStaffToo() throws {
        let layout = layout(try file(noPunctuation))
        for line in layout.lines {
            let staff = try #require(line.staff)
            #expect(staff.timeSignatures.map(\.bar) == line.marks.timeSignatures.map(\.bar))
            for (mark, tab) in zip(staff.timeSignatures, line.marks.timeSignatures) {
                #expect(mark.numerator == tab.numerator && mark.denominator == tab.denominator)
                #expect(abs(mark.upper.midX - tab.upper.midX) < 0.001)
                #expect(mark.upper.minY >= staff.lineYs[0] - 0.5)
                #expect(mark.lower.maxY <= staff.lineYs[4] + 0.5)
            }
        }
        #expect(layout.lines.first?.staff?.timeSignatures.count == 1)
    }

    /// A key change inside a line: new signs after the bar line; back to C, naturals take them off.
    @Test func aKeyChangeIsWrittenWhereItHappens() throws {
        let bar = ([beat(1, 0), beat(1, 0), beat(1, 0), beat(1, 0)], [Beat]())
        let line = try #require(
            layout(
                try song(
                    [bar, bar, bar, bar],
                    keys: [(0, false), (2, false), (-1, false), (0, false)])
            ).lines.first)
        let staff = try #require(line.staff)
        try #require(line.bars.count == 4)
        let signs = line.bars.map { bar in
            staff.keySigns.filter { $0.frame.minX > bar.left && $0.frame.maxX < bar.right }
        }
        #expect(signs.map { $0.map(\.glyph) } == [[], [.sharp, .sharp], [.flat], [.natural]])
        #expect(signs.map { $0.map(\.place) } == [[], [8, 5], [4], [4]])
        for (bar, signs) in zip(line.bars, signs) {
            for sign in signs { #expect(sign.frame.maxX < bar.moments[0].x - 4) }
        }
    }

    // MARK: Pictures

    private func check(_ layout: TabLayout, lines: Range<Int>, named name: String) throws {
        let dark = name.hasSuffix("dark")
        let image = try #require(
            TabImage.render(
                layout, lines: lines, colors: dark ? .dark : .light,
                background: dark ? TabColors.darkBackground : TabColors.lightBackground))
        try Snapshot.check(image, named: name)
    }

    @Test(arguments: ["notation-pitches", "notation-pitches-dark"])
    func pitchesSnapshot(name: String) throws {
        try check(layout(try file(noPunctuation)), lines: 0..<3, named: name)
    }

    /// Made up: signs, a reminder, key changes, high and low notes, seconds and harmonics.
    @Test func signsSnapshot() throws {
        let example = try song(
            [
                ([beat(3, 1), beat(3, 2), beat(3, 1), beat(3, 0)], [beat([(6, 0)], duration: -2)]),
                (
                    [beat(3, 0), beat([(5, 3), (4, 0)]), beat(2, 0), beat(1, 12)],
                    [rest(-1), beat(3, 2), rest()]
                ),
                ([beat([(1, 2), (2, 1), (3, 1), (4, 1)]), beat(1, 1), beat(2, 4, .dead)], []),
                (
                    [12, 7, 5].map { beat([(2, $0)], harmonic: .natural) }, []
                ),
            ], keys: [(1, false), (1, false), (-3, false), (0, false)])
        let layout = layout(example)
        try check(layout, lines: 0..<layout.lines.count, named: "notation-signs")
    }

    @Test func structureSnapshot() throws {
        let layout = layout(try file(structure))
        try check(layout, lines: 0..<layout.lines.count, named: "notation-structure")
    }
}
