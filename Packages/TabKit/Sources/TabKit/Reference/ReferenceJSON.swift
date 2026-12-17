/// Our reading of a file in the same JSON shape `scripts/pygp json` produces from PyGuitarPro,
/// so the two can be compared field by field. Numbers are the raw values stored in the file.
/// Where PyGuitarPro changes a value on reading, the same change is applied here and commented.
public enum ReferenceJSON {
    public static func document(_ read: GP5.HeaderRead) -> JSONValue {
        .object([
            "header": header(
                read.header, measureCount: read.measureCount, trackCount: read.trackCount)
        ])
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
