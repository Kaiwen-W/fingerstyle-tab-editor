/// A fixed set of edits that make the writer rebuild flags, string bits and lengths for content
/// that didn't come from a file. Used by `tabtool roundtrip --edit` (checked by PyGuitarPro and
/// MuseScore in scripts/writer-check.sh) and the round-trip tests. Not a user feature.
public enum WriterExercise {
    public static func apply(to song: inout Song) throws(GP5Error) {
        guard !song.measureHeaders.isEmpty, let track = song.tracks.first, !track.measures.isEmpty,
            GP5MeasureCodec.usedStrings(track) > 0
        else {
            throw .invalidSong("the edits need at least one bar and one track with strings")
        }
        song.header.title += " (edited é)"
        song.header.tempo = 77
        song.measureHeaders[0].marker = Marker(
            title: "Edited marker", color: Color(red: 200, green: 30, blue: 30))
        song.measureHeaders[0].keyChange = KeyChange(root: 2, type: 0)

        var bar = song.tracks[0].measures[0]
        if bar.voices[0].beats.isEmpty {
            bar.voices[0].beats.append(Beat())
        }
        var beat = bar.voices[0].beats[0]
        beat.status = nil
        beat.text = "(T) edited"
        beat.chord = Chord(name: "Am", format: .new(nameOnlyChord(root: 9)))
        if beat.notes.isEmpty {
            beat.notes = [Note(string: 1)]
        }
        var note = beat.notes[0]
        note.value = NoteValue(kind: 1, fret: Int8((Int(note.value?.fret ?? 0) + 1) % 20))
        note.isGhost = false
        note.dynamic = 6
        var effects = note.effects ?? NoteEffects()
        effects.bend = Bend(
            type: 1, value: 50,
            points: [
                BendPoint(position: 0, value: 0, vibrato: false),
                BendPoint(position: 30, value: 50, vibrato: false),
                BendPoint(position: 60, value: 50, vibrato: true),
            ])
        note.effects = effects
        beat.notes[0] = note
        bar.voices[0].beats[0] = beat

        // Voice 2: a rest if it's empty; otherwise text (a rest would overfill a full bar).
        if bar.voices[1].beats.isEmpty {
            bar.voices[1].beats.append(Beat(status: 2))
        } else {
            bar.voices[1].beats[0].text = "voice 2 edited"
        }
        song.tracks[0].measures[0] = bar

        removeLastNoteOfFirstChord(in: &song.tracks[0])
        removeEffectsOfFirstOtherNote(in: &song.tracks[0])
    }

    private static func removeLastNoteOfFirstChord(in track: inout Track) {
        for m in track.measures.indices {
            for v in track.measures[m].voices.indices {
                for b in track.measures[m].voices[v].beats.indices
                where track.measures[m].voices[v].beats[b].notes.count >= 2 {
                    track.measures[m].voices[v].beats[b].notes.removeLast()
                    return
                }
            }
        }
    }

    /// Skips bar 1's first beat, which the bend edit above uses.
    private static func removeEffectsOfFirstOtherNote(in track: inout Track) {
        for m in track.measures.indices {
            for v in track.measures[m].voices.indices {
                for b in track.measures[m].voices[v].beats.indices where (m, v, b) != (0, 0, 0) {
                    let notes = track.measures[m].voices[v].beats[b].notes
                    if let n = notes.firstIndex(where: { $0.effects != nil }) {
                        track.measures[m].voices[v].beats[b].notes[n].effects = nil
                        return
                    }
                }
            }
        }
    }

    /// A chord with a name and no diagram, laid out like the chords in the user's files.
    static func nameOnlyChord(root: UInt8) -> NewChord {
        NewChord(
            sharp: true, skipped: [0, 0, 0], root: root, type: 0, chordExtension: 0,
            bass: Int32(root),
            tonality: 0, add: false, fifth: 0, ninth: 0, eleventh: 0, firstFret: 0,
            frets: Array(repeating: -1, count: 7), barreCount: 0,
            barreFrets: Array(repeating: 0, count: 5),
            barreStarts: Array(repeating: 0, count: 5), barreEnds: Array(repeating: 0, count: 5),
            omissions: Array(repeating: true, count: 7), skippedAfterOmissions: 0,
            fingerings: Array(repeating: -2, count: 7), show: false)
    }
}
