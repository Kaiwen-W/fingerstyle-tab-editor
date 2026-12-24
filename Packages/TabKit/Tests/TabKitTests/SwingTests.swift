import Foundation
import Testing

@testable import TabKit

/// Swing (S8.2: B, 1a 2b): setting a bar's feel, and what is heard when.
@Suite struct SwingTests {
    private func song(
        _ bars: [([Beat], [Beat])], feels: [UInt8], signature: (Int8, Int8) = (4, 4)
    ) throws -> Song {
        var song = try GP5.read(Array(RepoFiles.data("Fixtures/generated/new-song.gp5")))
        song.header.tempo = 60  // a crotchet is a second
        let header = song.measureHeaders[0]
        song.measureHeaders = bars.indices.map { index in
            var next = header
            next.numerator = index == 0 ? signature.0 : nil
            next.denominator = index == 0 ? signature.1 : nil
            if index > 0 { next.keyChange = nil }
            next.tripletFeel = feels[index]
            return next
        }
        song.tracks[0].measures = bars.map {
            Measure(voices: [Voice(beats: $0.0), Voice(beats: $0.1)], lineBreak: 0)
        }
        return song
    }

    /// Lengths as stored: -1 minim, 0 crotchet, 1 quaver, 2 semiquaver.
    private func beat(
        _ duration: Int8, string: Int = 1, isHeld: Bool = false, tuplet: Int32? = nil
    ) -> Beat {
        Beat(
            duration: duration, tuplet: tuplet,
            notes: [
                Note(string: string, value: NoteValue(kind: isHeld ? 2 : 1, fret: 3), dynamic: 6)
            ])
    }

    private func beats(_ duration: Int8, _ count: Int, string: Int = 1, tuplet: Int32? = nil)
        -> [Beat]
    {
        (0..<count).map { _ in beat(duration, string: string, tuplet: tuplet) }
    }

    private func starts(_ events: PlaybackEvents, voice: Int = 0) -> [Double] {
        events.notes.filter { $0.voice == voice }.map { ($0.start * 1000).rounded() / 1000 }
    }

    private func isClose(_ a: Double?, _ b: Double) -> Bool { abs((a ?? .infinity) - b) < 1e-6 }

    // MARK: What is heard when

    @Test func theSecondQuaverOfAPairComesLate() throws {
        let events = PlaybackEvents(
            song: try song([(beats(1, 8), [])], feels: [1]), track: 0)
        #expect(starts(events) == [0, 0.667, 1, 1.667, 2, 2.667, 3, 3.667])
        #expect(
            isClose(events.notes[0].length, 2.0 / 3) && isClose(events.notes[1].length, 1.0 / 3))
        #expect(events.length == 4 && events.barStarts == [0])
    }

    @Test func swungSemiquaversLeaveTheQuaversAlone() throws {
        let events = PlaybackEvents(
            song: try song([(beats(2, 8) + beats(1, 4), [])], feels: [2]), track: 0)
        #expect(
            starts(events) == [0, 0.333, 0.5, 0.833, 1, 1.333, 1.5, 1.833, 2, 2.5, 3, 3.5])
    }

    @Test func semiquaversInASwungPairMoveInProportion() throws {
        let events = PlaybackEvents(
            song: try song([(beats(2, 4) + beats(0, 3), [])], feels: [1]), track: 0)
        #expect(starts(events) == [0, 0.333, 0.667, 0.833, 1, 2, 3])
    }

    @Test func melodyAndThumbSwingTogether() throws {
        let events = PlaybackEvents(
            song: try song([(beats(1, 8), beats(2, 16, string: 6))], feels: [1]), track: 0)
        let thumb = starts(events, voice: 1)
        #expect(thumb.count == 16 && starts(events).allSatisfy(thumb.contains))
        #expect(starts(events)[1] == 0.667)
    }

    @Test func aTripletAcrossThePairIsPlayedAsWrittenAndTheThumbMeetsItsLastNote() throws {
        let events = PlaybackEvents(
            song: try song(
                [(beats(1, 3, tuplet: 3) + beats(1, 6), beats(1, 8, string: 6))], feels: [1]),
            track: 0)
        #expect(starts(events).prefix(5) == [0, 0.333, 0.667, 1, 1.667])
        #expect(starts(events, voice: 1).prefix(4) == [0, 0.667, 1, 1.667])
    }

    @Test func aTripletInsideHalfAPairMakesThePairStraightInBothVoices() throws {
        let events = PlaybackEvents(
            song: try song(
                [(beats(2, 3, tuplet: 3) + beats(1, 7), beats(1, 8, string: 6))], feels: [1]),
            track: 0)
        #expect(starts(events).prefix(6) == [0, 0.167, 0.333, 0.5, 1, 1.667])
        #expect(starts(events, voice: 1).prefix(4) == [0, 0.5, 1, 1.667])
    }

    @Test func aPairTheBarCutsShortIsStraight() throws {
        let events = PlaybackEvents(
            song: try song(
                [(beats(1, 3), []), (beats(1, 3), [])], feels: [1, 1], signature: (3, 8)),
            track: 0)
        #expect(events.barStarts == [0, 1.5])
        #expect(starts(events) == [0, 0.667, 1, 1.5, 2.167, 2.5])
        #expect(events.notes.allSatisfy { $0.length > 0.3 && $0.length < 0.7 })
    }

    @Test func onlySwungBarsSwingAlsoInALoop() throws {
        let song = try song((0..<3).map { _ in (beats(1, 8), []) }, feels: [0, 1, 0])
        let whole = starts(PlaybackEvents(song: song, track: 0))
        #expect(whole[1] == 0.5 && whole[9] == 4.667 && whole[17] == 8.5)
        let loop = starts(PlaybackEvents(song: song, track: 0, bars: 1...2))
        #expect(loop[1] == 0.667 && loop[9] == 4.5)
    }

    @Test func aHeldNoteEndsWhereTheNextIsHeard() throws {
        // A crotchet and a half, then a quaver on the late half of beat 2; the last note is held
        // into the next bar's first pair.
        let events = PlaybackEvents(
            song: try song(
                [
                    (
                        [beat(0), beat(1, isHeld: true), beat(1)] + [beat(0)]
                            + [beat(1), beat(1, string: 2)], []
                    ),
                    ([beat(1, string: 2, isHeld: true), beat(1)] + beats(0, 3), []),
                ], feels: [1, 1]), track: 0)
        #expect(isClose(events.notes[0].length, 5.0 / 3) && isClose(events.notes[1].start, 5.0 / 3))
        let held = try #require(events.notes.first { $0.string == 2 })
        #expect(isClose(held.start, 11.0 / 3) && isClose(held.length, 1))
    }

    @Test func thumpsSwingWithTheNotesAndTheMetronomeStays() throws {
        var thump = beats(1, 8, string: 6)
        thump[1].text = "(T)"
        let swung = try song([(beats(1, 8), thump)], feels: [1])
        let straight = try song([(beats(1, 8), thump)], feels: [0])
        let performance = PlaybackPerformance(song: swung, track: 0)
        #expect(performance.hits.count == 1 && isClose(performance.hits.first?.start, 2.0 / 3))
        #expect(performance.events.clicks == PlaybackEvents(song: straight, track: 0).clicks)
    }

    @Test func theSliderGoesFromLightToFull() throws {
        let song = try song([(beats(1, 8), [])], feels: [1])
        #expect(starts(PlaybackEvents(song: song, track: 0, swing: 50))[1] == 0.583)
        #expect(starts(PlaybackEvents(song: song, track: 0, swing: 100))[1] == 0.667)
        let light = PlaybackPerformance(song: song, track: 0, swing: 50)
        #expect(isClose(light.sounds[1].start, 7.0 / 12))
        // Straight bars have nothing to make lighter.
        let straight = try self.song([(beats(1, 8), [])], feels: [0])
        #expect(
            PlaybackEvents(song: straight, track: 0, swing: 50)
                == PlaybackEvents(song: straight, track: 0))
    }

    @Test(arguments: [50, 80, 100])
    func aPlaceOnTheTabIsFoundWhereItIsHeard(swing: Int) throws {
        let song = try song(
            [(beats(1, 8), []), (beats(2, 16), []), (beats(1, 3, tuplet: 3) + beats(0, 3), [])],
            feels: [1, 2, 1])
        let events = PlaybackEvents(song: song, track: 0, swing: swing)
        var index = 0
        for (bar, measure) in song.tracks[0].measures.enumerated() {
            var tick = 0
            for beat in measure.voices[0].beats {
                let heard = events.seconds(at: events.notes[index].start)
                #expect(isClose(events.seconds(ofBar: bar, tick: tick, near: 0), heard))
                let place = try #require(events.place(at: heard + 1e-9))
                #expect(place.bar == bar && abs(place.tick - Double(tick)) < 0.01)
                tick += beat.ticks
                index += 1
            }
        }
        #expect(index == events.notes.count && index == 30)
        // In between, the line on the tab never goes back.
        let ticks = stride(from: 0.0, to: 4, by: 0.05).compactMap { events.place(at: $0)?.tick }
        #expect(ticks == ticks.sorted() && ticks.count == 80)
        if swing == 100 {
            #expect(abs(ticks[10] - 360) < 0.01)  // half a second in, three quarters of a quaver
        }
    }

    @Test func aRealSongKeepsItsNotesAndLength() throws {
        var song = try GP5.read(Array(RepoFiles.data("gp5-examples/no-punctuation.gp5")))
        let straight = PlaybackEvents(song: song, track: 0)
        for bar in song.measureHeaders.indices { song.measureHeaders[bar].tripletFeel = 1 }
        let swung = PlaybackEvents(song: song, track: 0)
        #expect(swung.length == straight.length && swung.barStarts == straight.barStarts)
        #expect(swung.notes.count == straight.notes.count)
        #expect(swung.notes.map(\.pitch).sorted() == straight.notes.map(\.pitch).sorted())
        #expect(swung.notes.map(\.start) != straight.notes.map(\.start))
        #expect(swung.notes.allSatisfy { $0.length > 0 })
    }

    // MARK: Setting it

    /// Soft Spot: Verse 1 is bars 9 to 16, Pre-chorus 1 starts at 17 (from 1).
    private func editor() throws -> NoteEditor {
        NoteEditor(
            song: try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5"))), track: 0)
    }

    private func at(_ bar: Int) -> TabCursor {
        TabCursor(bar: bar, tick: 0, string: 1, voice: 0, beat: 0)
    }

    /// 0-based bars that aren't straight.
    private func swung(_ song: Song) -> [Int] {
        song.measureHeaders.indices.filter { song.feel(ofBar: $0) != .straight }
    }

    @Test func itGoesAsFarAsAsked() throws {
        for (reach, bars) in [
            (FeelReach.untilNextChange, Array(8..<89)), (.endOfSection, Array(8..<16)),
            (.thisBar, [8]),
        ] {
            var editor = try editor()
            let before = editor.song
            let outcome = editor.setFeel(.swungQuavers, reach, at: at(8))
            #expect(outcome.changed && swung(editor.song) == bars, "\(reach)")
            #expect(try GP5.read(GP5.write(editor.song)) == editor.song)
            #expect(editor.song.tracks == before.tracks)
            _ = editor.undo()
            #expect(editor.song == before)
        }
    }

    @Test func untilTheNextChangeStopsThere() throws {
        var editor = try editor()
        _ = editor.setFeel(.swungSemiquavers, .endOfSection, at: at(8))
        _ = editor.setFeel(.swungQuavers, .untilNextChange, at: at(2))
        #expect((2..<8).allSatisfy { editor.song.feel(ofBar: $0) == .swungQuavers })
        #expect((8..<16).allSatisfy { editor.song.feel(ofBar: $0) == .swungSemiquavers })
        #expect(swung(editor.song) == Array(2..<16))
        // Straight again from the middle of the verse.
        _ = editor.setFeel(.straight, .untilNextChange, at: at(12))
        #expect(swung(editor.song) == Array(2..<12))
    }

    @Test func theLastSectionEndsWithTheSong() throws {
        var editor = try editor()
        _ = editor.setFeel(.swungQuavers, .endOfSection, at: at(88))
        #expect(swung(editor.song) == [88])
        _ = editor.setFeel(.swungQuavers, .endOfSection, at: at(12))
        #expect(swung(editor.song) == [12, 13, 14, 15, 88])
    }

    @Test func withBarsSelectedOnlyThoseChange() throws {
        for reach in FeelReach.allCases {
            var editor = try editor()
            let bars = TabSelection(anchor: at(5), head: at(3), isWholeBars: true)
            #expect(editor.setFeel(.swungQuavers, reach, at: at(3), in: bars).changed)
            #expect(swung(editor.song) == [3, 4, 5])
        }
        // Selected beats are not selected bars.
        var editor = try editor()
        let beats = TabSelection(anchor: at(3), head: at(5))
        _ = editor.setFeel(.swungQuavers, .thisBar, at: at(5), in: beats)
        #expect(swung(editor.song) == [5])
    }

    @Test func choosingWhatItHasChangesNothing() throws {
        var editor = try editor()
        #expect(!editor.setFeel(.straight, .untilNextChange, at: at(8)).changed)
        #expect(editor.setFeel(.swungQuavers, .thisBar, at: at(8)).changed)
        let once = editor.song
        #expect(!editor.setFeel(.swungQuavers, .thisBar, at: at(8)).changed)
        #expect(editor.song == once)
        // An odd value from a file counts as swung quavers and is left alone.
        var odd = once
        odd.measureHeaders[20].tripletFeel = 9
        editor = NoteEditor(song: odd, track: 0)
        #expect(!editor.setFeel(.swungQuavers, .thisBar, at: at(20)).changed)
        #expect(editor.song.measureHeaders[20].tripletFeel == 9)
    }

    @Test func theBarPanelIsToldTheFeel() throws {
        var editor = try editor()
        _ = editor.setFeel(.swungSemiquavers, .endOfSection, at: at(8))
        let told = [7, 8, 9, 16, 17].map { editor.barSettings(at: $0) }
        #expect(
            told.map { $0?.feel }
                == [.straight, .swungSemiquavers, .swungSemiquavers, .straight, .straight])
        #expect(told.map { $0?.feelChangesHere } == [false, true, false, true, false])
        _ = editor.setFeel(.swungQuavers, .thisBar, at: at(0))
        #expect(editor.barSettings(at: 0)?.feelChangesHere == false)  // the start of the song
    }
}
