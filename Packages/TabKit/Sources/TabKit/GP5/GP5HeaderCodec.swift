/// Reads and writes the song header: everything from the version string up to the bar and
/// track counts. Field order follows PyGuitarPro's GP5 reader (gp5.py `readSong`).
enum GP5HeaderCodec {
    static let midiChannelCount = 64
    static let directionCount = 19
    static let lyricLineCount = 5
    static let equalizerBands = 11

    static func read(_ input: inout ByteReader) throws(GP5Error) -> GP5.HeaderRead {
        let versionText = try input.readByteSizeString(count: 30)
        guard let version = GP5Version(rawValue: versionText) else {
            throw .unsupportedVersion(versionText)
        }
        let isV510 = version == .v510

        let title = try input.readIntByteSizeString()
        let subtitle = try input.readIntByteSizeString()
        let artist = try input.readIntByteSizeString()
        let album = try input.readIntByteSizeString()
        let words = try input.readIntByteSizeString()
        let music = try input.readIntByteSizeString()
        let copyright = try input.readIntByteSizeString()
        let tab = try input.readIntByteSizeString()
        let instructions = try input.readIntByteSizeString()
        let noticeCount = try readCount(&input)
        var notice: [String] = []
        for _ in 0..<noticeCount {
            notice.append(try input.readIntByteSizeString())
        }

        let lyrics = try readLyrics(&input)
        let rseMaster = isV510 ? try readRSEMaster(&input) : RSEMasterEffect()
        let pageSetup = try readPageSetup(&input)
        let tempoName = try input.readIntByteSizeString()
        let tempo = try input.readI32()
        let hideTempo = isV510 ? try input.readBool() : false
        let key = try input.readI8()
        let octave = try input.readI32()
        var midiChannels: [MidiChannel] = []
        for _ in 0..<midiChannelCount {
            midiChannels.append(try readMidiChannel(&input))
        }
        var directions: [Int16] = []
        for _ in 0..<directionCount {
            directions.append(try input.readI16())
        }
        let masterReverb = try input.readI32()
        let measureCount = try input.readI32()
        let trackCount = try input.readI32()

        let header = SongHeader(
            version: version, title: title, subtitle: subtitle, artist: artist, album: album,
            words: words, music: music, copyright: copyright, tab: tab, instructions: instructions,
            notice: notice, lyrics: lyrics, rseMaster: rseMaster, pageSetup: pageSetup,
            tempoName: tempoName, tempo: tempo, hideTempo: hideTempo, key: key, octave: octave,
            midiChannels: midiChannels, directions: directions, masterReverb: masterReverb
        )
        return GP5.HeaderRead(header: header, measureCount: measureCount, trackCount: trackCount)
    }

    static func write(
        _ header: SongHeader,
        measureCount: Int32,
        trackCount: Int32,
        to output: inout ByteWriter
    ) throws(GP5Error) {
        let isV510 = header.version == .v510
        try output.writeByteSizeString(header.version.rawValue, count: 30)
        for text in [
            header.title, header.subtitle, header.artist, header.album, header.words, header.music,
            header.copyright, header.tab, header.instructions,
        ] {
            try output.writeIntByteSizeString(text)
        }
        output.writeI32(Int32(header.notice.count))
        for line in header.notice {
            try output.writeIntByteSizeString(line)
        }

        try writeLyrics(header.lyrics, to: &output)
        if isV510 {
            try writeRSEMaster(header.rseMaster, to: &output)
        }
        try writePageSetup(header.pageSetup, to: &output)
        try output.writeIntByteSizeString(header.tempoName)
        output.writeI32(header.tempo)
        if isV510 {
            output.writeBool(header.hideTempo)
        }
        output.writeI8(header.key)
        output.writeI32(header.octave)
        try requireCount(header.midiChannels.count, midiChannelCount, "MIDI channels")
        for channel in header.midiChannels {
            try writeMidiChannel(channel, to: &output)
        }
        try requireCount(header.directions.count, directionCount, "directions")
        for direction in header.directions {
            output.writeI16(direction)
        }
        output.writeI32(header.masterReverb)
        output.writeI32(measureCount)
        output.writeI32(trackCount)
    }

    // MARK: Parts

    private static func readLyrics(_ input: inout ByteReader) throws(GP5Error) -> Lyrics {
        let trackChoice = try input.readI32()
        var lines: [LyricLine] = []
        for _ in 0..<lyricLineCount {
            let startingMeasure = try input.readI32()
            lines.append(
                LyricLine(startingMeasure: startingMeasure, text: try input.readIntSizeString()))
        }
        return Lyrics(trackChoice: trackChoice, lines: lines)
    }

    private static func writeLyrics(_ lyrics: Lyrics, to output: inout ByteWriter) throws(GP5Error)
    {
        try requireCount(lyrics.lines.count, lyricLineCount, "lyric lines")
        output.writeI32(lyrics.trackChoice)
        for line in lyrics.lines {
            output.writeI32(line.startingMeasure)
            try output.writeIntSizeString(line.text)
        }
    }

    private static func readRSEMaster(_ input: inout ByteReader) throws(GP5Error) -> RSEMasterEffect
    {
        let volume = try input.readI32()
        let reserved = try input.readI32()
        var equalizer: [Int8] = []
        for _ in 0..<equalizerBands {
            equalizer.append(try input.readI8())
        }
        return RSEMasterEffect(volume: volume, reserved: reserved, equalizer: equalizer)
    }

    private static func writeRSEMaster(
        _ master: RSEMasterEffect,
        to output: inout ByteWriter
    ) throws(GP5Error) {
        try requireCount(master.equalizer.count, equalizerBands, "equalizer bands")
        output.writeI32(master.volume)
        output.writeI32(master.reserved)
        for band in master.equalizer {
            output.writeI8(band)
        }
    }

    private static func readPageSetup(_ input: inout ByteReader) throws(GP5Error) -> PageSetup {
        PageSetup(
            width: try input.readI32(), height: try input.readI32(),
            marginLeft: try input.readI32(), marginRight: try input.readI32(),
            marginTop: try input.readI32(), marginBottom: try input.readI32(),
            scoreSizeProportion: try input.readI32(), headerAndFooter: try input.readI16(),
            title: try input.readIntByteSizeString(), subtitle: try input.readIntByteSizeString(),
            artist: try input.readIntByteSizeString(), album: try input.readIntByteSizeString(),
            words: try input.readIntByteSizeString(), music: try input.readIntByteSizeString(),
            wordsAndMusic: try input.readIntByteSizeString(),
            copyrightLine1: try input.readIntByteSizeString(),
            copyrightLine2: try input.readIntByteSizeString(),
            pageNumber: try input.readIntByteSizeString()
        )
    }

    private static func writePageSetup(_ page: PageSetup, to output: inout ByteWriter)
        throws(GP5Error)
    {
        for number in [
            page.width, page.height, page.marginLeft, page.marginRight, page.marginTop,
            page.marginBottom, page.scoreSizeProportion,
        ] {
            output.writeI32(number)
        }
        output.writeI16(page.headerAndFooter)
        for text in [
            page.title, page.subtitle, page.artist, page.album, page.words, page.music,
            page.wordsAndMusic, page.copyrightLine1, page.copyrightLine2, page.pageNumber,
        ] {
            try output.writeIntByteSizeString(text)
        }
    }

    private static func readMidiChannel(_ input: inout ByteReader) throws(GP5Error) -> MidiChannel {
        MidiChannel(
            instrument: try input.readI32(), volume: try input.readI8(),
            balance: try input.readI8(),
            chorus: try input.readI8(), reverb: try input.readI8(), phaser: try input.readI8(),
            tremolo: try input.readI8(), spare: try input.readBytes(2)
        )
    }

    private static func writeMidiChannel(
        _ channel: MidiChannel,
        to output: inout ByteWriter
    ) throws(GP5Error) {
        try requireCount(channel.spare.count, 2, "spare MIDI channel bytes")
        output.writeI32(channel.instrument)
        for value in [
            channel.volume, channel.balance, channel.chorus, channel.reverb, channel.phaser,
            channel.tremolo,
        ] {
            output.writeI8(value)
        }
        output.writeBytes(channel.spare)
    }

    // MARK: Checks

    /// A count stored in the file; negative counts are damage.
    private static func readCount(_ input: inout ByteReader) throws(GP5Error) -> Int {
        let start = input.offset
        let count = Int(try input.readI32())
        guard count >= 0 else { throw .invalidLength(offset: start, length: count) }
        return count
    }

    /// The model must have exactly as many items as the format has slots.
    private static func requireCount(_ actual: Int, _ expected: Int, _ what: String)
        throws(GP5Error)
    {
        guard actual == expected else {
            throw .wrongCount(what, expected: expected, actual: actual)
        }
    }
}
