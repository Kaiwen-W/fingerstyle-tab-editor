/// Bars, beats and notes with every technique, in PyGuitarPro's shape. PyGuitarPro decodes some
/// stored values on reading (bend points, grace and trill durations, strum direction…); the same
/// decoding is applied here so the two readings can be compared.
extension ReferenceJSON {
    static func measures(_ track: Track, version: GP5Version) -> JSONValue {
        let frets = track.resolvedFrets()
        let strings = GP5MeasureCodec.usedStrings(track)
        return .array(
            zip(track.measures, frets).map { measure, measureFrets in
                .object([
                    "voices": .array(
                        zip(measure.voices, measureFrets).map { voice, voiceFrets in
                            .object([
                                "beats": .array(
                                    zip(voice.beats, voiceFrets).map {
                                        beat($0, frets: $1, strings: strings, version: version)
                                    })
                            ])
                        }),
                    "lineBreak": number(measure.lineBreak ?? 0),
                ])
            })
    }

    private static func beat(_ beat: Beat, frets: [Int], strings: Int, version: GP5Version)
        -> JSONValue
    {
        let shift = Int(beat.duration) + 2
        let ratio = beat.tupletRatio
        let display = beat.displayFlags
        let bit = { (mask: Int16) in display & mask != 0 }
        var octave = 0
        for (mask, value) in [(Int16(0x0010), 1), (0x0020, 3), (0x0040, 2), (0x0100, 4)]
        where bit(mask) {
            octave = value
        }
        var beamDirection = 0
        if bit(0x0002) { beamDirection = 2 }
        if bit(0x0008) { beamDirection = 1 }
        var tupletBracket = 0
        if bit(0x0200) { tupletBracket = 1 }
        if bit(0x0400) { tupletBracket = 2 }
        let effects = beat.effects ?? BeatEffects()
        return .object([
            "status": number(beat.status ?? 1),
            "duration": .number((0..<31).contains(shift) ? 1 << shift : 0),
            "dotted": .bool(beat.isDotted),
            "tuplet": .array([.number(ratio.enters), .number(ratio.times)]),
            "notes": .array(zip(beat.notes, frets).map(note)),
            "text": beat.text.map(JSONValue.string) ?? .null,
            "octave": .number(octave),
            "display": .object([
                "breakBeam": .bool(bit(0x0001)), "forceBeam": .bool(bit(0x0004)),
                "beamDirection": .number(beamDirection), "tupletBracket": .number(tupletBracket),
                "breakSecondary": number(beat.breakSecondary ?? 0),
                "breakSecondaryTuplet": .bool(bit(0x1000)), "forceBracket": .bool(bit(0x2000)),
            ]),
            "effects": .object([
                "vibrato": .bool(effects.isVibrato), "fadeIn": .bool(effects.isFadeIn),
                "slap": number(effects.slap ?? 0), "tremoloBar": bend(effects.tremoloBar),
                "stroke": stroke(effects.stroke), "rasgueado": .bool(effects.isRasgueado),
                "pickStroke": number(effects.pickStroke ?? 0),
            ]),
            "chord": beat.chord.map { chord($0, strings: strings) } ?? .null,
            "mixTableChange": beat.mixTableChange.map { mix($0, version: version) } ?? .null,
        ])
    }

    private static func note(_ note: Note, fret: Int) -> JSONValue {
        let effects = note.effects ?? NoteEffects()
        let slideBits: [(UInt8, Int)] = [
            (0x01, 1), (0x02, 2), (0x04, 3), (0x08, 4), (0x10, -1), (0x20, -2),
        ]
        return .object([
            "string": .number(note.string), "value": .number(fret),
            // PyGuitarPro: kind 0 (rest) when not stored; 95 (forte) when no dynamic is stored.
            "type": number(note.value?.kind ?? 0),
            "velocity": .number(note.dynamic.map { velocity(Int($0)) } ?? 95),
            "heavyAccent": .bool(note.isHeavyAccent), "ghost": .bool(note.isGhost),
            "accent": .bool(note.isAccent),
            "leftFinger": number(note.fingering?.left ?? -1),
            "rightFinger": number(note.fingering?.right ?? -1),
            "durationPercent": .string("\(note.durationPercent ?? 1.0)"),
            "swapAccidentals": .bool(note.flags2 & 0x02 != 0),
            "hammer": .bool(effects.isHammer), "letRing": .bool(effects.isLetRing),
            "staccato": .bool(effects.isStaccato), "palmMute": .bool(effects.isPalmMute),
            "vibrato": .bool(effects.isVibrato), "bend": bend(effects.bend),
            "grace": effects.grace.map {
                .object([
                    "fret": number($0.fret), "velocity": .number(velocity(Int($0.dynamic))),
                    "transition": number($0.transition),
                    "duration": .number($0.duration <= 7 ? 1 << (7 - Int($0.duration)) : 0),
                    "isDead": .bool($0.flags & 0x01 != 0), "isOnBeat": .bool($0.flags & 0x02 != 0),
                ])
            } ?? .null,
            "tremoloPicking": effects.tremoloPicking.map {
                duration(from: $0, table: [1: 8, 2: 16, 3: 32])
            }
                ?? .null,
            "slides": .array(
                slideBits.filter { (effects.slide ?? 0) & $0.0 != 0 }.map { .number($0.1) }),
            "harmonic": effects.harmonic.map(harmonic) ?? .null,
            "trill": effects.trill.map {
                .object([
                    "fret": number($0.fret),
                    "duration": duration(from: $0.period, table: [1: 16, 2: 32, 3: 64]),
                ])
            } ?? .null,
        ])
    }

    /// PyGuitarPro's unpackVelocity.
    private static func velocity(_ dynamic: Int) -> Int {
        15 + 16 * dynamic - 16
    }

    private static func duration(from stored: Int8, table: [Int8: Int]) -> JSONValue {
        table[stored].map(JSONValue.number) ?? .null
    }

    /// PyGuitarPro converts points to 1/12ths of the note and to semitones, rounding half to even.
    /// A bend with no points reads as no bend.
    private static func bend(_ bend: Bend?) -> JSONValue {
        guard let bend, !bend.points.isEmpty else { return .null }
        return .object([
            "type": number(bend.type), "value": number(bend.value),
            "points": .array(
                bend.points.map {
                    .array([
                        .number(Int((Double($0.position) * 12 / 60).rounded(.toNearestOrEven))),
                        .number(Int((Double($0.value) * 1 / 25).rounded(.toNearestOrEven))),
                        .bool($0.vibrato),
                    ])
                }),
        ])
    }

    private static func harmonic(_ harmonic: Harmonic) -> JSONValue {
        switch harmonic {
        case .natural: .object(["type": .number(1)])
        case .artificial(let semitone, let accidental, let octave):
            .object([
                "type": .number(2), "pitch": .array([number(semitone), number(accidental)]),
                "octave": number(octave),
            ])
        case .tapped(let fret): .object(["type": .number(3), "fret": number(fret)])
        case .pinch: .object(["type": .number(4)])
        case .semi: .object(["type": .number(5)])
        }
    }

    /// [direction (0 none, 1 up, 2 down), speed as a note value].
    private static func stroke(_ stroke: Stroke?) -> JSONValue {
        let speeds: [Int8: Int] = [1: 128, 2: 64, 3: 32, 4: 16, 5: 8, 6: 4]
        guard let stroke else { return .array([.number(0), .number(0)]) }
        if stroke.up > 0 { return .array([.number(2), .number(speeds[stroke.up] ?? 64)]) }
        if stroke.down > 0 { return .array([.number(1), .number(speeds[stroke.down] ?? 64)]) }
        return .array([.number(0), .number(0)])
    }

    private static func chord(_ chord: Chord, strings: Int) -> JSONValue {
        var fields: [String: JSONValue] = [
            "name": .string(chord.name),
            "strings": .array(chord.frets(strings: strings).map(number)),
        ]
        switch chord.format {
        case .old(let firstFret, _):
            fields["newFormat"] = .bool(false)
            fields["firstFret"] = number(firstFret)
        case .new(let c):
            let barres = (0..<min(Int(c.barreCount), 5)).map {
                JSONValue.array([
                    number(c.barreFrets[$0]), number(c.barreStarts[$0]), number(c.barreEnds[$0]),
                ])
            }
            fields.merge([
                "newFormat": .bool(true), "firstFret": number(c.firstFret), "sharp": .bool(c.sharp),
                "root": number(c.root), "type": number(c.type),
                "extension": number(c.chordExtension),
                "bass": number(c.bass), "tonality": number(c.tonality), "add": .bool(c.add),
                "fifth": number(c.fifth), "ninth": number(c.ninth), "eleventh": number(c.eleventh),
                "barres": .array(barres), "omissions": .array(c.omissions.map(JSONValue.bool)),
                "fingerings": .array(c.fingerings.map(number)), "show": .bool(c.show),
            ]) { $1 }
        }
        return .object(fields)
    }

    private static func mix(_ change: MixTableChange, version: GP5Version) -> JSONValue {
        let isV510 = version == .v510
        let names = ["volume", "balance", "chorus", "reverb", "phaser", "tremolo"]
        var transitions = change.transitions.makeIterator()
        var fields: [String: JSONValue] = [:]
        for (index, (name, level)) in zip(names, change.levels).enumerated() {
            if level >= 0 {
                fields[name] = .array([
                    number(level), number(transitions.next() ?? 0),
                    .bool(change.flags & (1 << UInt8(index)) != 0),
                ])
            } else {
                fields[name] = .null
            }
        }
        let tempoChanges = change.tempo >= 0
        let hasInstrument = change.instrument >= 0
        let rse = change.rseInstrument
        fields.merge([
            "instrument": hasInstrument ? number(change.instrument) : .null,
            "rse": hasInstrument
                ? .array([
                    number(rse.instrument), number(rse.unknown), number(rse.soundBank),
                    number(rse.effectNumber),
                ])
                : .null,
            "tempo": tempoChanges
                ? .array([number(change.tempo), number(transitions.next() ?? 0), .bool(false)])
                : .null,
            "tempoName": .string(tempoChanges ? change.tempoName : ""),
            // PyGuitarPro: true unless a 5.10 file stores it with a tempo change.
            "hideTempo": .bool(tempoChanges ? isV510 && change.hideTempo : true),
            "wah": .array([number(change.wah), .bool(change.flags & 0x80 != 0)]),
            "useRSE": .bool(change.flags & 0x40 != 0),
            "rseEffect": isV510 ? .string(change.rseEffect) : .null,
            "rseEffectCategory": isV510 ? .string(change.rseEffectCategory) : .null,
        ]) { $1 }
        return .object(fields)
    }
}
