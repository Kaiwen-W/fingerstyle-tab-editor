import Testing

@testable import TabKit

/// Each technique in the generated techniques file lands under the right name in our model.
/// (Field-by-field agreement with PyGuitarPro is `GP5BeatTests.notesMatchPyGuitarPro`.)
/// Beat order is `technique_beats()` in tools/pygp/pygp.py: one technique per beat, except the
/// triplet group (3 beats) and the dotted pair (2 beats).
@Suite struct GP5EffectTests {
    private func beats(_ fixture: String) throws -> [Beat] {
        let song = try GP5.read(Array(RepoFiles.data(fixture)))
        return song.tracks[0].measures.flatMap { $0.voices[0].beats }
    }

    @Test(arguments: RepoFiles.techniqueFixtures)
    func noteTechniques(fixture: String) throws {
        let b = try beats(fixture)
        #expect(b.count == 47)
        let note = { (index: Int) in b[index].notes[0] }
        #expect(note(0).effects?.isHammer == true)
        #expect(note(1).effects?.isLetRing == true)
        #expect(note(2).effects?.isStaccato == true)
        #expect(note(3).effects?.isPalmMute == true)
        #expect(note(4).effects?.isVibrato == true)
        #expect(note(5).isHeavyAccent)
        #expect(note(6).isAccent)
        #expect(note(7).isGhost)
        #expect(note(8).value?.isDead == true)
        #expect(note(9).value?.isTie == true)
        #expect(note(10).fingering == Fingering(left: 1, right: 2))  // index, middle
        #expect(note(11).dynamic == 2)  // pp
        #expect(note(12).effects?.bend?.points.count == 3)
        #expect(note(13).effects?.grace?.fret == 3)
        #expect(note(14).effects?.tremoloPicking != nil)
        #expect(note(15).effects?.slide == 0x01)  // shift
        #expect(note(16).effects?.slide == 0x02)  // legato
        #expect(note(17).effects?.slide == 0x0C)  // out downwards + out upwards
        #expect(note(18).effects?.slide == 0x30)  // in from below + in from above
        #expect(note(19).effects?.harmonic == .natural)
        #expect(note(20).effects?.harmonic == .artificial(semitone: 4, accidental: 1, octave: 1))
        #expect(note(21).effects?.harmonic == .tapped(fret: 12))
        #expect(note(22).effects?.harmonic == .pinch)
        #expect(note(23).effects?.harmonic == .semi)
        #expect(note(24).effects?.trill?.fret == 7)
        #expect(note(45).durationPercent == 0.5)
        #expect(note(46).flags2 & 0x02 != 0)  // swap accidentals
    }

    @Test(arguments: RepoFiles.techniqueFixtures)
    func beatTechniques(fixture: String) throws {
        let b = try beats(fixture)
        #expect(b[25].strum == .down)
        #expect(b[26].strum == .up)
        #expect(b[25].notes.count == 3)
        #expect(b[27].effects?.isRasgueado == true)
        #expect(b[28].effects?.pickStroke != nil)
        #expect([b[29], b[30], b[31]].map { $0.effects?.slap } == [1, 2, 3])  // tap, slap, pop
        #expect(b[32].effects?.isFadeIn == true)
        #expect(b[33].effects?.isVibrato == true)
        #expect(b[34].effects?.tremoloBar?.points.count == 3)
        #expect(b[35].chord?.name == "C")
        #expect(b[35].chord?.frets(strings: 6) == [0, 1, 0, 2, 3, -1])
        #expect(b[36].text == "Close, like speech")
        #expect(b[37].mixTableChange?.tempo == 90)
        #expect(b[37].mixTableChange?.tempoName == "Slower")
        #expect(b[38...40].map(\.tuplet) == [3, 3, 3])
        #expect(b[41].isDotted)
        #expect(b[43].status == 2)  // rest
        #expect(b[43].notes.isEmpty)
        #expect(b[44].displayFlags & 0x0010 != 0)  // 8va
    }
}
