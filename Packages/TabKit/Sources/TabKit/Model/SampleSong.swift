extension Song {
    /// The few bars beside the settings (S7.5), in which every setting shows: two sections, melody
    /// and thumb, fretting fingers, two dynamics, a tap, a slap and a pop, each hit on the guitar, and a last bar that is a beat short.
    /// The last bar is the widest, so that lines break elsewhere when sections run on.
    public static func sample() -> Song {
        var song = blank()
        song.header.title = "Sample"
        let grey = Color(red: 128, green: 128, blue: 128)
        song.measureHeaders[0].marker = Marker(title: "Verse", color: grey)
        var plain = song.measureHeaders[0]
        plain.marker = nil
        plain.keyChange = nil
        var chorus = plain
        chorus.marker = Marker(title: "Chorus", color: grey)
        song.measureHeaders += [chorus, plain]

        /// A crotchet (or `duration`) with one note.
        func beat(
            _ string: Int, _ fret: Int8, finger: Int8? = nil, hit: Int8? = nil, duration: Int8 = 0
        ) -> Beat {
            var note = Note(string: string)
            note.value = NoteValue(kind: 1, fret: fret)
            note.fingering = finger.map { Fingering(left: $0, right: -1) }
            var beat = Beat()
            beat.duration = duration
            beat.notes = [note]
            if let hit {
                var effects = BeatEffects()
                effects.slap = hit
                beat.effects = effects
            }
            return beat
        }
        func thumb(_ first: (Int, Int8), _ second: (Int, Int8)) -> Voice {
            Voice(beats: [
                beat(first.0, first.1, duration: -1), beat(second.0, second.1, duration: -1),
            ])
        }
        song.tracks[0].measures = [
            Measure(
                voices: [
                    Voice(beats: [
                        beat(2, 1, finger: 1, duration: 1), beat(3, 0, duration: 1), beat(1, 0),
                        beat(1, 3, finger: 4), beat(1, 0),
                    ]), thumb((5, 3), (4, 2)),
                ], lineBreak: 0),
            Measure(
                voices: [
                    Voice(beats: [
                        beat(1, 5, hit: 1, duration: 1), beat(2, 0, hit: 2, duration: 1),
                        beat(1, 3, hit: 3, duration: 1), beat(2, 0, duration: 1), beat(2, 1),
                        beat(1, 0),
                    ]), thumb((6, 3), (4, 0)),
                ], lineBreak: 0),
            Measure(
                voices: [
                    Voice(beats: [
                        beat(2, 1, finger: 1, duration: 1), beat(3, 0, duration: 1),
                        beat(1, 0, duration: 1), beat(3, 0, duration: 1),
                        beat(2, 1, finger: 1, duration: 2), beat(2, 3, finger: 4, duration: 2),
                        beat(2, 1, finger: 1, duration: 2), beat(2, 0, duration: 2),
                    ]),
                    thumb((5, 3), (5, 3)),
                ], lineBreak: 0),
        ]
        // The Verse has every hit (S8.3), in pairs.
        for (beat, codes) in [(2, "(T) (knock)"), (4, "(golpe) (nail)")] {
            song.tracks[0].measures[0].voices[0].beats[beat].text = codes
        }
        // The Verse is mf and the Chorus f, the thumb a step or two softer (S8.1).
        let levels: [[Int8]] = [[5, 4], [6, 4], [6, 4]]
        for (bar, levels) in levels.enumerated() {
            for (voice, level) in levels.enumerated() {
                for beat in song.tracks[0].measures[bar].voices[voice].beats.indices {
                    song.tracks[0].measures[bar].voices[voice].beats[beat].notes[0].dynamic = level
                }
            }
        }
        return song
    }
}
