/// Reads and writes bars, voices, beats and notes, including every technique (a beat can't be
/// skipped without decoding them). Field order follows PyGuitarPro's GP5 reader
/// (gp3/gp4/gp5.py `readMeasure`, `readBeat`, `readNote`, `readBeatEffects`, `readNoteEffects`,
/// `readChord`, `readMixTableChange`).
enum GP5MeasureCodec {
    // MARK: Bars

    /// Bars are stored bar by bar, each bar for every track in turn.
    static func readMeasures(
        into tracks: inout [Track],
        barCount: Int,
        version: GP5Version,
        _ input: inout ByteReader
    ) throws(GP5Error) {
        for _ in 0..<barCount {
            for index in tracks.indices {
                let strings = usedStrings(tracks[index])
                var voices: [Voice] = []
                for _ in 0..<2 {
                    voices.append(try readVoice(strings: strings, version: version, &input))
                }
                let lineBreak = input.isAtEnd ? nil : try input.readU8()
                tracks[index].measures.append(Measure(voices: voices, lineBreak: lineBreak))
            }
        }
    }

    static func writeMeasures(
        _ tracks: [Track],
        barCount: Int,
        version: GP5Version,
        to output: inout ByteWriter
    ) throws(GP5Error) {
        for (index, track) in tracks.enumerated() where track.measures.count != barCount {
            throw .invalidSong(
                "track \(index + 1) has \(track.measures.count) bars, the song has \(barCount)")
        }
        let lastTrack = tracks.count - 1
        for bar in 0..<barCount {
            for (index, track) in tracks.enumerated() {
                let measure = track.measures[bar]
                try GP5StructureCodec.requireCount(measure.voices.count, 2, "voices")
                for voice in measure.voices {
                    output.writeI32(Int32(voice.beats.count))
                    for beat in voice.beats {
                        try writeBeat(
                            beat, strings: usedStrings(track), version: version, to: &output)
                    }
                }
                if let lineBreak = measure.lineBreak {
                    output.writeU8(lineBreak)
                } else if bar != barCount - 1 || index != lastTrack {
                    throw .invalidSong(
                        "bar \(bar + 1) of track \(index + 1) has no line-break byte")
                }
            }
        }
    }

    /// Strings the reader looks at: at most 7, as Guitar Pro and PyGuitarPro do.
    static func usedStrings(_ track: Track) -> Int {
        max(0, min(Int(track.stringCount), 7))
    }

    private static func readVoice(strings: Int, version: GP5Version, _ input: inout ByteReader)
        throws(GP5Error) -> Voice
    {
        let count = try readCount(&input)
        var beats: [Beat] = []
        for _ in 0..<count {
            beats.append(try readBeat(strings: strings, version: version, &input))
        }
        return Voice(beats: beats)
    }

    // MARK: Beats

    private static func readBeat(strings: Int, version: GP5Version, _ input: inout ByteReader)
        throws(GP5Error) -> Beat
    {
        let flags = try input.readU8()
        var beat = Beat()
        beat.isDotted = flags & 0x01 != 0
        beat.unknownFlag = flags & 0x80 != 0
        if flags & 0x40 != 0 { beat.status = try input.readU8() }
        beat.duration = try input.readI8()
        if flags & 0x20 != 0 { beat.tuplet = try input.readI32() }
        if flags & 0x02 != 0 { beat.chord = try readChord(&input) }
        if flags & 0x04 != 0 { beat.text = try input.readIntByteSizeString() }
        if flags & 0x08 != 0 { beat.effects = try readBeatEffects(&input) }
        if flags & 0x10 != 0 {
            beat.mixTableChange = try readMixTableChange(version: version, &input)
        }
        let stringFlags = try input.readU8()
        beat.unusedStringBits = stringFlags & ~stringMask(strings)
        for string in 1..<(strings + 1) where stringFlags & stringBit(string) != 0 {
            beat.notes.append(try readNote(string: string, &input))
        }
        beat.displayFlags = try input.readI16()
        if beat.displayFlags & 0x0800 != 0 { beat.breakSecondary = try input.readU8() }
        return beat
    }

    private static func writeBeat(
        _ beat: Beat,
        strings: Int,
        version: GP5Version,
        to output: inout ByteWriter
    ) throws(GP5Error) {
        var flags: UInt8 = 0
        if beat.isDotted { flags |= 0x01 }
        if beat.chord != nil { flags |= 0x02 }
        if beat.text != nil { flags |= 0x04 }
        if beat.effects != nil { flags |= 0x08 }
        if beat.mixTableChange != nil { flags |= 0x10 }
        if beat.tuplet != nil { flags |= 0x20 }
        if beat.status != nil { flags |= 0x40 }
        if beat.unknownFlag { flags |= 0x80 }
        output.writeU8(flags)
        if let status = beat.status { output.writeU8(status) }
        output.writeI8(beat.duration)
        if let tuplet = beat.tuplet { output.writeI32(tuplet) }
        if let chord = beat.chord { try writeChord(chord, to: &output) }
        if let text = beat.text { try output.writeIntByteSizeString(text) }
        if let effects = beat.effects { try writeBeatEffects(effects, to: &output) }
        if let change = beat.mixTableChange {
            try writeMixTableChange(change, version: version, to: &output)
        }

        let noteStrings = beat.notes.map(\.string)
        guard noteStrings == noteStrings.sorted(), Set(noteStrings).count == noteStrings.count,
            noteStrings.allSatisfy({ $0 >= 1 && $0 <= strings })
        else {
            throw .invalidSong(
                "notes must be on different strings 1–\(strings), highest string first")
        }
        output.writeU8(
            noteStrings.reduce(beat.unusedStringBits & ~stringMask(strings)) { $0 | stringBit($1) })
        for note in beat.notes {
            try writeNote(note, to: &output)
        }
        output.writeI16(beat.displayFlags)
        if beat.displayFlags & 0x0800 != 0 {
            output.writeU8(beat.breakSecondary ?? 0)
        }
    }

    /// String 1 is bit 0x40, string 7 is bit 0x01.
    private static func stringBit(_ string: Int) -> UInt8 {
        UInt8(truncatingIfNeeded: 1 << (7 - string))
    }

    private static func stringMask(_ strings: Int) -> UInt8 {
        (1..<(strings + 1)).reduce(0) { $0 | stringBit($1) }
    }

    // MARK: Notes

    private static func readNote(string: Int, _ input: inout ByteReader) throws(GP5Error) -> Note {
        let flags = try input.readU8()
        var note = Note(string: string)
        note.isHeavyAccent = flags & 0x02 != 0
        note.isGhost = flags & 0x04 != 0
        note.isAccent = flags & 0x40 != 0
        let kind = flags & 0x20 != 0 ? try input.readU8() : nil
        if flags & 0x10 != 0 { note.dynamic = try input.readI8() }
        if let kind { note.value = NoteValue(kind: kind, fret: try input.readI8()) }
        if flags & 0x80 != 0 {
            note.fingering = Fingering(left: try input.readI8(), right: try input.readI8())
        }
        if flags & 0x01 != 0 { note.durationPercent = try input.readF64() }
        note.flags2 = try input.readU8()
        if flags & 0x08 != 0 { note.effects = try readNoteEffects(&input) }
        return note
    }

    private static func writeNote(_ note: Note, to output: inout ByteWriter) throws(GP5Error) {
        var flags: UInt8 = 0
        if note.durationPercent != nil { flags |= 0x01 }
        if note.isHeavyAccent { flags |= 0x02 }
        if note.isGhost { flags |= 0x04 }
        if note.effects != nil { flags |= 0x08 }
        if note.dynamic != nil { flags |= 0x10 }
        if note.value != nil { flags |= 0x20 }
        if note.isAccent { flags |= 0x40 }
        if note.fingering != nil { flags |= 0x80 }
        output.writeU8(flags)
        if let value = note.value { output.writeU8(value.kind) }
        if let dynamic = note.dynamic { output.writeI8(dynamic) }
        if let value = note.value { output.writeI8(value.fret) }
        if let fingering = note.fingering {
            output.writeI8(fingering.left)
            output.writeI8(fingering.right)
        }
        if let percent = note.durationPercent { output.writeF64(percent) }
        output.writeU8(note.flags2)
        if let effects = note.effects { try writeNoteEffects(effects, to: &output) }
    }

    private static func readNoteEffects(_ input: inout ByteReader) throws(GP5Error) -> NoteEffects {
        let flags1 = try input.readU8()
        let flags2 = try input.readU8()
        // The model keeps only on/off bits; "data follows" bits are implied by the data.
        var effects = NoteEffects(
            flags1: flags1 & ~NoteEffects.dataBits1, flags2: flags2 & ~NoteEffects.dataBits2)
        if flags1 & 0x01 != 0 { effects.bend = try readBend(&input) }
        if flags1 & 0x10 != 0 {
            effects.grace = Grace(
                fret: try input.readU8(), dynamic: try input.readU8(),
                transition: try input.readU8(),
                duration: try input.readU8(), flags: try input.readU8())
        }
        if flags2 & 0x04 != 0 { effects.tremoloPicking = try input.readI8() }
        if flags2 & 0x08 != 0 { effects.slide = try input.readU8() }
        if flags2 & 0x10 != 0 { effects.harmonic = try readHarmonic(&input) }
        if flags2 & 0x20 != 0 {
            effects.trill = Trill(fret: try input.readI8(), period: try input.readI8())
        }
        return effects
    }

    private static func writeNoteEffects(_ effects: NoteEffects, to output: inout ByteWriter)
        throws(GP5Error)
    {
        var flags1 = effects.flags1 & ~NoteEffects.dataBits1
        if effects.bend != nil { flags1 |= 0x01 }
        if effects.grace != nil { flags1 |= 0x10 }
        var flags2 = effects.flags2 & ~NoteEffects.dataBits2
        if effects.tremoloPicking != nil { flags2 |= 0x04 }
        if effects.slide != nil { flags2 |= 0x08 }
        if effects.harmonic != nil { flags2 |= 0x10 }
        if effects.trill != nil { flags2 |= 0x20 }
        output.writeU8(flags1)
        output.writeU8(flags2)
        if let bend = effects.bend { writeBend(bend, to: &output) }
        if let grace = effects.grace {
            output.writeBytes([
                grace.fret, grace.dynamic, grace.transition, grace.duration, grace.flags,
            ])
        }
        if let tremolo = effects.tremoloPicking { output.writeI8(tremolo) }
        if let slide = effects.slide { output.writeU8(slide) }
        if let harmonic = effects.harmonic { writeHarmonic(harmonic, to: &output) }
        if let trill = effects.trill {
            output.writeI8(trill.fret)
            output.writeI8(trill.period)
        }
    }

    private static func readHarmonic(_ input: inout ByteReader) throws(GP5Error) -> Harmonic {
        let offset = input.offset
        switch try input.readI8() {
        case 1: return .natural
        case 2:
            return .artificial(
                semitone: try input.readU8(), accidental: try input.readI8(),
                octave: try input.readU8())
        case 3: return .tapped(fret: try input.readU8())
        case 4: return .pinch
        case 5: return .semi
        case let other: throw .invalidValue("harmonic type", value: Int(other), offset: offset)
        }
    }

    private static func writeHarmonic(_ harmonic: Harmonic, to output: inout ByteWriter) {
        switch harmonic {
        case .natural: output.writeI8(1)
        case .artificial(let semitone, let accidental, let octave):
            output.writeI8(2)
            output.writeU8(semitone)
            output.writeI8(accidental)
            output.writeU8(octave)
        case .tapped(let fret):
            output.writeI8(3)
            output.writeU8(fret)
        case .pinch: output.writeI8(4)
        case .semi: output.writeI8(5)
        }
    }

    private static func readBend(_ input: inout ByteReader) throws(GP5Error) -> Bend {
        let type = try input.readI8()
        let value = try input.readI32()
        let count = try readCount(&input)
        var points: [BendPoint] = []
        for _ in 0..<count {
            points.append(
                BendPoint(
                    position: try input.readI32(), value: try input.readI32(),
                    vibrato: try input.readBool()))
        }
        return Bend(type: type, value: value, points: points)
    }

    private static func writeBend(_ bend: Bend, to output: inout ByteWriter) {
        output.writeI8(bend.type)
        output.writeI32(bend.value)
        output.writeI32(Int32(bend.points.count))
        for point in bend.points {
            output.writeI32(point.position)
            output.writeI32(point.value)
            output.writeBool(point.vibrato)
        }
    }

    // MARK: Beat effects

    private static func readBeatEffects(_ input: inout ByteReader) throws(GP5Error) -> BeatEffects {
        let flags1 = try input.readU8()
        let flags2 = try input.readU8()
        var effects = BeatEffects(
            flags1: flags1 & ~BeatEffects.dataBits1, flags2: flags2 & ~BeatEffects.dataBits2)
        if flags1 & 0x20 != 0 { effects.slap = try input.readI8() }
        if flags2 & 0x04 != 0 { effects.tremoloBar = try readBend(&input) }
        if flags1 & 0x40 != 0 {
            effects.stroke = Stroke(down: try input.readI8(), up: try input.readI8())
        }
        if flags2 & 0x02 != 0 { effects.pickStroke = try input.readI8() }
        return effects
    }

    private static func writeBeatEffects(_ effects: BeatEffects, to output: inout ByteWriter)
        throws(GP5Error)
    {
        var flags1 = effects.flags1 & ~BeatEffects.dataBits1
        if effects.slap != nil { flags1 |= 0x20 }
        if effects.stroke != nil { flags1 |= 0x40 }
        var flags2 = effects.flags2 & ~BeatEffects.dataBits2
        if effects.pickStroke != nil { flags2 |= 0x02 }
        if effects.tremoloBar != nil { flags2 |= 0x04 }
        output.writeU8(flags1)
        output.writeU8(flags2)
        if let slap = effects.slap { output.writeI8(slap) }
        if let bar = effects.tremoloBar { writeBend(bar, to: &output) }
        if let stroke = effects.stroke {
            output.writeI8(stroke.down)
            output.writeI8(stroke.up)
        }
        if let pick = effects.pickStroke { output.writeI8(pick) }
    }

    // MARK: Chords

    private static func readChord(_ input: inout ByteReader) throws(GP5Error) -> Chord {
        guard try input.readBool() else {
            let name = try input.readIntByteSizeString()
            let firstFret = try input.readI32()
            var frets: [Int32] = []
            if firstFret != 0 {
                for _ in 0..<6 {
                    frets.append(try input.readI32())
                }
            }
            return Chord(name: name, format: .old(firstFret: firstFret, frets: frets))
        }
        let sharp = try input.readBool()
        let skipped = try input.readBytes(3)
        let root = try input.readU8()
        let type = try input.readU8()
        let chordExtension = try input.readU8()
        let bass = try input.readI32()
        let tonality = try input.readI32()
        let add = try input.readBool()
        let name = try input.readByteSizeString(count: 22)
        let fifth = try input.readU8()
        let ninth = try input.readU8()
        let eleventh = try input.readU8()
        let firstFret = try input.readI32()
        var frets: [Int32] = []
        for _ in 0..<7 {
            frets.append(try input.readI32())
        }
        let barreCount = try input.readU8()
        let barreFrets = try input.readBytes(5)
        let barreStarts = try input.readBytes(5)
        let barreEnds = try input.readBytes(5)
        var omissions: [Bool] = []
        for _ in 0..<7 {
            omissions.append(try input.readBool())
        }
        let skippedAfterOmissions = try input.readU8()
        var fingerings: [Int8] = []
        for _ in 0..<7 {
            fingerings.append(try input.readI8())
        }
        let show = try input.readBool()
        return Chord(
            name: name,
            format: .new(
                NewChord(
                    sharp: sharp, skipped: skipped, root: root, type: type,
                    chordExtension: chordExtension,
                    bass: bass, tonality: tonality, add: add, fifth: fifth, ninth: ninth,
                    eleventh: eleventh, firstFret: firstFret, frets: frets, barreCount: barreCount,
                    barreFrets: barreFrets, barreStarts: barreStarts, barreEnds: barreEnds,
                    omissions: omissions, skippedAfterOmissions: skippedAfterOmissions,
                    fingerings: fingerings, show: show)))
    }

    private static func writeChord(_ chord: Chord, to output: inout ByteWriter) throws(GP5Error) {
        switch chord.format {
        case .old(let firstFret, let frets):
            output.writeBool(false)
            try output.writeIntByteSizeString(chord.name)
            output.writeI32(firstFret)
            if firstFret != 0 {
                try GP5StructureCodec.requireCount(frets.count, 6, "old-style chord frets")
                for fret in frets {
                    output.writeI32(fret)
                }
            }
        case .new(let c):
            try GP5StructureCodec.requireCount(c.skipped.count, 3, "chord filler bytes")
            try GP5StructureCodec.requireCount(c.frets.count, 7, "chord frets")
            for (count, what) in [
                (c.barreFrets.count, "barre frets"), (c.barreStarts.count, "barre starts"),
                (c.barreEnds.count, "barre ends"),
            ] {
                try GP5StructureCodec.requireCount(count, 5, what)
            }
            try GP5StructureCodec.requireCount(c.omissions.count, 7, "chord omissions")
            try GP5StructureCodec.requireCount(c.fingerings.count, 7, "chord fingerings")
            output.writeBool(true)
            output.writeBool(c.sharp)
            output.writeBytes(c.skipped)
            output.writeBytes([c.root, c.type, c.chordExtension])
            output.writeI32(c.bass)
            output.writeI32(c.tonality)
            output.writeBool(c.add)
            try output.writeByteSizeString(chord.name, count: 22)
            output.writeBytes([c.fifth, c.ninth, c.eleventh])
            output.writeI32(c.firstFret)
            for fret in c.frets {
                output.writeI32(fret)
            }
            output.writeU8(c.barreCount)
            output.writeBytes(c.barreFrets + c.barreStarts + c.barreEnds)
            for omission in c.omissions {
                output.writeBool(omission)
            }
            output.writeU8(c.skippedAfterOmissions)
            for fingering in c.fingerings {
                output.writeI8(fingering)
            }
            output.writeBool(c.show)
        }
    }

    // MARK: Mix table changes

    private static func readMixTableChange(version: GP5Version, _ input: inout ByteReader)
        throws(GP5Error) -> MixTableChange
    {
        let isV510 = version == .v510
        let instrument = try input.readI8()
        var rse = RSEInstrument(
            instrument: try input.readI32(), unknown: try input.readI32(),
            soundBank: try input.readI32(),
            effectNumber: 0)
        var blank: UInt8 = 0
        if isV510 {
            rse.effectNumber = try input.readI32()
        } else {
            rse.effectNumber = Int32(try input.readI16())
            rse.blank = try input.readU8()
            blank = try input.readU8()
        }
        var levels: [Int8] = []
        for _ in 0..<6 {
            levels.append(try input.readI8())
        }
        let tempoName = try input.readIntByteSizeString()
        let tempo = try input.readI32()
        var transitions: [Int8] = []
        for _ in levels.filter({ $0 >= 0 }) {
            transitions.append(try input.readI8())
        }
        var hideTempo = false
        if tempo >= 0 {
            transitions.append(try input.readI8())
            if isV510 { hideTempo = try input.readBool() }
        }
        var change = MixTableChange(
            instrument: instrument, rseInstrument: rse, blank: blank, levels: levels,
            tempoName: tempoName,
            tempo: tempo, transitions: transitions, hideTempo: hideTempo, flags: try input.readU8(),
            wah: try input.readI8())
        if isV510 {
            change.rseEffect = try input.readIntByteSizeString()
            change.rseEffectCategory = try input.readIntByteSizeString()
        }
        return change
    }

    private static func writeMixTableChange(
        _ change: MixTableChange,
        version: GP5Version,
        to output: inout ByteWriter
    ) throws(GP5Error) {
        let isV510 = version == .v510
        try GP5StructureCodec.requireCount(change.levels.count, 6, "mix levels")
        let expectedTransitions =
            change.levels.filter { $0 >= 0 }.count + (change.tempo >= 0 ? 1 : 0)
        try GP5StructureCodec.requireCount(
            change.transitions.count, expectedTransitions, "mix transitions")
        output.writeI8(change.instrument)
        output.writeI32(change.rseInstrument.instrument)
        output.writeI32(change.rseInstrument.unknown)
        output.writeI32(change.rseInstrument.soundBank)
        if isV510 {
            output.writeI32(change.rseInstrument.effectNumber)
        } else {
            guard let effectNumber = Int16(exactly: change.rseInstrument.effectNumber) else {
                throw .valueOutOfRange(
                    "RSE effect number", value: Int(change.rseInstrument.effectNumber))
            }
            output.writeI16(effectNumber)
            output.writeU8(change.rseInstrument.blank)
            output.writeU8(change.blank)
        }
        for level in change.levels {
            output.writeI8(level)
        }
        try output.writeIntByteSizeString(change.tempoName)
        output.writeI32(change.tempo)
        for transition in change.transitions {
            output.writeI8(transition)
        }
        if change.tempo >= 0 && isV510 {
            output.writeBool(change.hideTempo)
        }
        output.writeU8(change.flags)
        output.writeI8(change.wah)
        if isV510 {
            try output.writeIntByteSizeString(change.rseEffect)
            try output.writeIntByteSizeString(change.rseEffectCategory)
        }
    }

    // MARK: Checks

    private static func readCount(_ input: inout ByteReader) throws(GP5Error) -> Int {
        let start = input.offset
        let count = Int(try input.readI32())
        guard count >= 0 else { throw .invalidLength(offset: start, length: count) }
        return count
    }
}
