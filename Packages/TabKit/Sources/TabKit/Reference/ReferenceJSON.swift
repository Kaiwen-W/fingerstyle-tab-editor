/// Our reading of a file in the same JSON shape `scripts/pygp json` produces from PyGuitarPro,
/// so the two can be compared field by field. Numbers are the raw values stored in the file.
/// Where PyGuitarPro changes a value on reading, the same change is applied here and commented.
public enum ReferenceJSON {
    public static func document(_ song: Song) -> JSONValue {
        .object([
            "header": header(
                song.header, measureCount: Int32(song.measureHeaders.count),
                trackCount: Int32(song.tracks.count)),
            "measureHeaders": .array(
                song.measureHeaders.indices.map { measureHeader(song, index: $0) }),
            "tracks": .array(song.tracks.map { track($0, version: song.header.version) }),
            "measures": .array(song.tracks.map(measures)),
        ])
    }

    /// Basic note fields; techniques are added in S1.5.
    static func measures(_ track: Track) -> JSONValue {
        let frets = track.resolvedFrets()
        return .array(
            zip(track.measures, frets).map { measure, measureFrets in
                .object([
                    "voices": .array(
                        zip(measure.voices, measureFrets).map { voice, voiceFrets in
                            .object([
                                "beats": .array(zip(voice.beats, voiceFrets).map(beat))
                            ])
                        }),
                    "lineBreak": number(measure.lineBreak ?? 0),
                ])
            })
    }

    private static func beat(_ beat: Beat, frets: [Int]) -> JSONValue {
        let shift = Int(beat.duration) + 2
        let ratio = beat.tupletRatio
        return .object([
            "status": number(beat.status ?? 1),
            "duration": .number((0..<31).contains(shift) ? 1 << shift : 0),
            "dotted": .bool(beat.isDotted),
            "tuplet": .array([.number(ratio.enters), .number(ratio.times)]),
            "notes": .array(
                zip(beat.notes, frets).map { note, fret in
                    .object([
                        "string": .number(note.string), "value": .number(fret),
                        "type": number(note.value?.kind ?? 1),
                        // PyGuitarPro: 95 (forte) when the note stores no dynamic.
                        "velocity": .number(note.dynamic.map { 15 + 16 * Int($0) - 16 } ?? 95),
                    ])
                }),
        ])
    }

    static func measureHeader(_ song: Song, index: Int) -> JSONValue {
        let bar = song.measureHeaders[index]
        let effective = song.timeSignature(ofBar: index)
        let storesTimeSignature = bar.numerator != nil || bar.denominator != nil
        return .object([
            "numerator": optional(bar.numerator), "denominator": optional(bar.denominator),
            "isRepeatOpen": .bool(bar.isRepeatOpen), "repeatClose": optional(bar.repeatClose),
            "marker": bar.marker.map {
                .object(["title": .string($0.title), "color": color($0.color)])
            }
                ?? .null,
            "keyChange": bar.keyChange.map { .array([number($0.root), number($0.type)]) } ?? .null,
            "repeatAlternative": optional(bar.repeatAlternative),
            "hasDoubleBar": .bool(bar.hasDoubleBar),
            "beams": storesTimeSignature ? .array(bar.beams.map(number)) : .null,
            "tripletFeel": number(bar.tripletFeel),
            "timeSignature": .array([number(effective.numerator), number(effective.denominator)]),
        ])
    }

    static func track(_ track: Track, version: GP5Version) -> JSONValue {
        let flag = { (bit: UInt8) in JSONValue.bool(track.flags & bit != 0) }
        let setting = { (bit: Int16) in JSONValue.bool(track.settingsFlags & bit != 0) }
        let isV510 = version == .v510
        let channelIndex = track.channel - 1
        let used = max(0, min(Int(track.stringCount), track.tuning.count))
        return .object([
            // PyGuitarPro also treats any track on MIDI channel 10 as percussion.
            "isPercussionTrack": .bool(track.flags & 0x01 != 0 || channelIndex == 9),
            "is12StringedGuitarTrack": flag(0x02), "isBanjoTrack": flag(0x04),
            "isVisible": flag(0x08),
            "isSolo": flag(0x10), "isMute": flag(0x20), "useRSE": flag(0x40),
            "indicateTuning": flag(0x80),
            "name": .string(track.name), "tuning": .array(track.tuning.prefix(used).map(number)),
            "port": number(track.port), "channel": number(track.channel),
            // PyGuitarPro only records the effect channel for non-percussion channels.
            "effectChannel": channelIndex % 16 == 9 ? .null : number(track.effectChannel),
            "fretCount": number(track.fretCount), "capo": number(track.capo),
            "color": color(track.color),
            "settings": .object([
                "tablature": setting(0x0001), "notation": setting(0x0002),
                "diagramsAreBelow": setting(0x0004), "showRhythm": setting(0x0008),
                "forceHorizontal": setting(0x0010), "forceChannels": setting(0x0020),
                "diagramList": setting(0x0040), "diagramsInScore": setting(0x0080),
                "autoLetRing": setting(0x0200), "autoBrush": setting(0x0400),
                "extendRhythmic": setting(0x0800),
            ]),
            "autoAccentuation": number(track.autoAccentuation), "bank": number(track.bank),
            "humanize": number(track.humanize), "clefTranspose": number(track.clefTranspose),
            "clefTransposeSecondary": number(track.clefTransposeSecondary),
            "rseInstrument": .object([
                "instrument": number(track.rse.instrument), "unknown": number(track.rse.unknown),
                "soundBank": number(track.rse.soundBank),
                "effectNumber": number(track.rse.effectNumber),
            ]),
            "rseEqualizer": isV510 ? .array(track.rse.equalizer.map(number)) : .null,
            "rseEffect": isV510 ? .string(track.rse.effect) : .null,
            "rseEffectCategory": isV510 ? .string(track.rse.effectCategory) : .null,
        ])
    }

    private static func color(_ color: Color) -> JSONValue {
        .array([number(color.red), number(color.green), number(color.blue)])
    }

    private static func optional(_ value: (some BinaryInteger)?) -> JSONValue {
        value.map(number) ?? .null
    }

    public static func header(_ h: SongHeader, measureCount: Int32, trackCount: Int32) -> JSONValue
    {
        let page = h.pageSetup
        return .object([
            "version": .string(h.version.rawValue),
            "title": .string(h.title), "subtitle": .string(h.subtitle), "artist": .string(h.artist),
            "album": .string(h.album), "words": .string(h.words), "music": .string(h.music),
            "copyright": .string(h.copyright), "tab": .string(h.tab),
            "instructions": .string(h.instructions),
            "notice": .array(h.notice.map(JSONValue.string)),
            "lyrics": .object([
                "trackChoice": number(h.lyrics.trackChoice),
                "lines": .array(
                    h.lyrics.lines.map {
                        .object([
                            "startingMeasure": number($0.startingMeasure), "text": .string($0.text),
                        ])
                    }),
            ]),
            "rseMaster": h.version == .v510
                ? .object([
                    "volume": number(h.rseMaster.volume),
                    "equalizer": .array(h.rseMaster.equalizer.map(number)),
                ]) : .null,
            "pageSetup": .object([
                "width": number(page.width), "height": number(page.height),
                "marginLeft": number(page.marginLeft), "marginRight": number(page.marginRight),
                "marginTop": number(page.marginTop), "marginBottom": number(page.marginBottom),
                "scoreSizeProportion": number(page.scoreSizeProportion),
                "headerAndFooter": number(page.headerAndFooter),
                "title": .string(page.title), "subtitle": .string(page.subtitle),
                "artist": .string(page.artist), "album": .string(page.album),
                "words": .string(page.words), "music": .string(page.music),
                "wordsAndMusic": .string(page.wordsAndMusic),
                // PyGuitarPro joins the two copyright lines with a newline.
                "copyright": .string(page.copyrightLine1 + "\n" + page.copyrightLine2),
                "pageNumber": .string(page.pageNumber),
            ]),
            "tempoName": .string(h.tempoName), "tempo": number(h.tempo),
            "hideTempo": .bool(h.hideTempo),
            "key": number(h.key), "octave": number(h.octave),
            "midiChannels": .array(
                h.midiChannels.enumerated().map { index, channel in
                    midiChannel(channel, index: index)
                }),
            "directions": .array(h.directions.map(number)),
            "masterReverb": number(h.masterReverb),
            "measureCount": number(measureCount), "trackCount": number(trackCount),
        ])
    }

    private static func midiChannel(_ channel: MidiChannel, index: Int) -> JSONValue {
        // PyGuitarPro reads instrument -1 on a percussion channel (10th of each port) as 0.
        let isPercussion = index % 16 == 9
        let instrument = isPercussion && channel.instrument == -1 ? 0 : channel.instrument
        return .object([
            "instrument": number(instrument), "volume": number(channel.volume),
            "balance": number(channel.balance), "chorus": number(channel.chorus),
            "reverb": number(channel.reverb), "phaser": number(channel.phaser),
            "tremolo": number(channel.tremolo),
        ])
    }

    private static func number(_ value: some BinaryInteger) -> JSONValue {
        .number(Int(value))
    }
}
