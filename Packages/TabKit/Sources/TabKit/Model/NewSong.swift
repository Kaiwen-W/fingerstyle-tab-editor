extension Song {
    /// What File › New makes (S3.3): a Guitar Pro 5.10 song at ♩ = 120 (no tempo name) in C major
    /// with one guitar track ("Guitar", standard tuning, 24 frets, no capo) and one 4/4 bar holding
    /// a whole rest in voice 1. Every other field is what PyGuitarPro writes for a new song, so the result
    /// equals `Fixtures/generated/new-song.gp5`, made independently by `scripts/pygp`.
    public static func blank() -> Song {
        let channel = MidiChannel(
            instrument: 25, volume: 13, balance: 8, chorus: 0, reverb: 0, phaser: 0, tremolo: 0,
            spare: [0, 0])
        var drums = channel
        drums.instrument = -1
        let header = SongHeader(
            version: .v510, title: "", subtitle: "", artist: "", album: "", words: "", music: "",
            copyright: "", tab: "", instructions: "", notice: [],
            lyrics: Lyrics(
                trackChoice: 0,
                lines: Array(repeating: LyricLine(startingMeasure: 1, text: ""), count: 5)),
            rseMaster: RSEMasterEffect(),
            pageSetup: PageSetup(
                width: 210, height: 297, marginLeft: 10, marginRight: 10, marginTop: 15,
                marginBottom: 10, scoreSizeProportion: 100, headerAndFooter: 511,
                title: "%title%", subtitle: "%subtitle%", artist: "%artist%", album: "%album%",
                words: "Words by %words%", music: "Music by %music%",
                wordsAndMusic: "Words & Music by %WORDSMUSIC%",
                copyrightLine1: "Copyright %copyright%",
                copyrightLine2: "All Rights Reserved - International Copyright Secured",
                pageNumber: "Page %N%/%P%"),
            tempoName: "", tempo: 120, hideTempo: false, key: 0, octave: 0,
            // 4 ports × 16 channels; channel 10 of each port is for drums.
            midiChannels: (0..<64).map { $0 % 16 == 9 ? drums : channel },
            directions: Array(repeating: -1, count: 19), masterReverb: 0)
        var bar = MeasureHeader()
        bar.numerator = 4
        bar.denominator = 4
        bar.keyChange = KeyChange(root: 0, type: 0)
        bar.beams = [2, 2, 2, 2]
        let track = Track(
            flags: 0x08, name: "Guitar", stringCount: 6, tuning: [64, 59, 55, 50, 45, 40, 0],
            port: 1, channel: 1, effectChannel: 2, fretCount: 24, capo: 0,
            color: Color(red: 255, green: 0, blue: 0), settingsFlags: 67, autoAccentuation: 0,
            bank: 0, humanize: 0, clefTranspose: 0, clefTransposeSecondary: 0, unknown: 100,
            reserved: Array(repeating: 0, count: 12),
            rse: TrackRSE(
                instrument: -1, unknown: -1, soundBank: -1, effectNumber: -1,
                equalizer: [0, 0, 0, 0]),
            measures: [
                Measure(
                    voices: [Voice(beats: [Beat(status: 2, duration: -2)]), Voice(beats: [])],
                    lineBreak: 0)
            ])
        return Song(
            header: header, measureHeaders: [bar], tracks: [track], trackListTrailer: [0])
    }
}
