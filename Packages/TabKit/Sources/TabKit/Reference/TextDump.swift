/// Plain-text summaries of a file for people to read (`tabtool dump`).
public enum TextDump {
    public static func song(_ song: Song) -> String {
        var lines = [
            headerText(
                song.header, measureCount: Int32(song.measureHeaders.count),
                trackCount: Int32(song.tracks.count))
        ]
        for (index, track) in song.tracks.enumerated() {
            let strings = track.openStrings.map { pitchName(Int($0)) }.joined(separator: " ")
            let capo = track.capo > 0 ? ", capo \(track.capo)" : ""
            lines.append(
                row(
                    "track \(index + 1)",
                    "\"\(track.name)\": \(track.openStrings.count) strings \(strings)\(capo)"))
        }
        for index in song.measureHeaders.indices {
            let events = barEvents(song, index: index)
            if !events.isEmpty {
                lines.append(row("bar \(index + 1)", events.joined(separator: ", ")))
            }
        }
        for (index, track) in song.tracks.enumerated() where !track.isPercussion {
            lines.append("")
            lines.append("  track \(index + 1) tab")
            lines.append(
                "  marks: h hammer/pull, b bend, ~ vibrato, / \\ slides, m palm mute, r let ring, "
                    + "x dead, (n) tie, {n} ghost, <n> natural harmonic, [n] other harmonic")
            lines += asciiTab(track)
        }
        return lines.joined(separator: "\n")
    }

    // MARK: ASCII tab

    /// Four bars per row, one line per string (highest first). Columns are the moments where any
    /// beat starts, in either voice, so the spacing follows the rhythm.
    private static func asciiTab(_ track: Track) -> [String] {
        let strings = GP5MeasureCodec.usedStrings(track)
        guard strings > 0 else { return [] }
        var names = track.tuning.prefix(strings).map { pitchLetters(Int($0)) }
        names[0] = names[0].lowercased()
        let width = names.map(\.count).max() ?? 1
        let bars = zip(track.measures, track.resolvedFrets()).map { measure, frets in
            barColumns(measure, frets: frets, strings: strings)
        }
        var lines: [String] = []
        for start in stride(from: 0, to: bars.count, by: 4) {
            let group = bars[start..<min(start + 4, bars.count)]
            lines.append("  bars \(start + 1)–\(start + group.count)")
            for string in 0..<strings {
                let name = names[string].padding(toLength: width, withPad: " ", startingAt: 0)
                lines.append("  \(name)|" + group.map { $0[string] }.joined(separator: "|") + "|")
            }
        }
        return lines
    }

    /// One text per string for a bar.
    private static func barColumns(_ measure: Measure, frets: [[[Int]]], strings: Int) -> [String] {
        var cells: [Int: [Int: String]] = [:]  // tick -> string -> text
        for (voice, voiceFrets) in zip(measure.voices, frets) {
            var tick = 0
            for (beat, beatFrets) in zip(voice.beats, voiceFrets) {
                var column = cells[tick] ?? [:]
                for (note, fret) in zip(beat.notes, beatFrets) where column[note.string] == nil {
                    column[note.string] = cellText(note, fret: fret)
                }
                cells[tick] = column
                tick += beat.ticks
            }
        }
        guard !cells.isEmpty else { return Array(repeating: "---", count: strings) }
        let ticks = cells.keys.sorted()
        return (1...strings).map { string in
            ticks.reduce("-") { text, tick in
                let width = cells[tick]?.values.map(\.count).max() ?? 1
                let cell = cells[tick]?[string] ?? ""
                return text + cell.padding(toLength: max(width, 1), withPad: "-", startingAt: 0)
                    + "-"
            }
        }
    }

    /// A note as ASCII tab: the fret with technique marks around it (see the legend).
    private static func cellText(_ note: Note, fret: Int) -> String {
        if note.value?.isDead == true { return "x" }
        let effects = note.effects
        var core = "\(fret)"
        if note.value?.isTie == true {
            core = "(\(fret))"
        } else if note.isGhost {
            core = "{\(fret)}"
        }
        switch effects?.harmonic {
        case .natural: core = "<\(fret)>"
        case .some: core = "[\(fret)]"
        case nil: break
        }
        let slide = effects?.slide ?? 0
        var prefix = ""
        if slide & 0x10 != 0 { prefix += "/" }  // slide in from below
        if slide & 0x20 != 0 { prefix += "\\" }  // slide in from above
        var suffix = ""
        if effects?.isHammer == true { suffix += "h" }
        if effects?.bend != nil { suffix += "b" }
        if effects?.isVibrato == true { suffix += "~" }
        if slide & 0x03 != 0 { suffix += "/" }  // slide to the next note
        if slide & 0x04 != 0 { suffix += "\\" }  // slide out downwards
        if slide & 0x08 != 0 { suffix += "/" }  // slide out upwards
        if effects?.isPalmMute == true { suffix += "m" }
        if effects?.isLetRing == true { suffix += "r" }
        return prefix + core + suffix
    }

    private static func pitchLetters(_ midi: Int) -> String {
        let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
        return names[((midi % 12) + 12) % 12]
    }

    public static func header(_ read: GP5.HeaderRead) -> String {
        headerText(read.header, measureCount: read.measureCount, trackCount: read.trackCount)
    }

    private static func headerText(_ h: SongHeader, measureCount: Int32, trackCount: Int32)
        -> String
    {
        let version = h.version == .v500 ? "5.00" : "5.10"
        let lyricLines = h.lyrics.lines.filter { !$0.text.isEmpty }
        var lines = [
            h.artist.isEmpty ? h.title : "\(h.title) — \(h.artist)",
            row("subtitle", h.subtitle.isEmpty ? "-" : h.subtitle),
            row("file", "Guitar Pro \(version)"),
            row("tempo", "\(h.tempo) bpm" + (h.tempoName.isEmpty ? "" : " \"\(h.tempoName)\"")),
            row("key", keyDescription(h.key)),
            row("bars", "\(measureCount)"),
            row("tracks", "\(trackCount)"),
            row("page", "\(h.pageSetup.width) × \(h.pageSetup.height) mm"),
        ]
        if lyricLines.isEmpty {
            lines.append(row("lyrics", "none"))
        }
        for line in lyricLines {
            lines.append(row("lyrics", "from bar \(line.startingMeasure): \"\(line.text)\""))
        }
        return lines.joined(separator: "\n")
    }

    /// What starts or changes in a bar, in reading order.
    private static func barEvents(_ song: Song, index: Int) -> [String] {
        let bar = song.measureHeaders[index]
        let number = index + 1
        var events: [String] = []
        let signature = song.timeSignature(ofBar: index)
        if (bar.numerator != nil || bar.denominator != nil)
            && (index == 0 || signature != song.timeSignature(ofBar: index - 1))
        {
            events.append("\(signature.numerator)/\(signature.denominator)")
        }
        if let key = bar.keyChange, key.root != keyInEffect(song, before: index) {
            events.append("key \(keyDescription(key.root))" + (key.type == 1 ? " minor" : ""))
        }
        if bar.isRepeatOpen { events.append("repeat start") }
        if let times = bar.repeatClose { events.append("repeat end (×\(times))") }
        if let endings = bar.repeatAlternative, endings != 0 {
            let numbers = (0..<8).filter { endings & (1 << $0) != 0 }.map { "\($0 + 1)" }
            events.append(
                (numbers.count == 1 ? "ending " : "endings ") + numbers.joined(separator: ", "))
        }
        if let marker = bar.marker { events.append("marker \"\(marker.title)\"") }
        if bar.hasDoubleBar { events.append("double bar") }
        if bar.tripletFeel != 0 {
            events.append(bar.tripletFeel == 2 ? "triplet feel (16th)" : "triplet feel (8th)")
        }
        for (sign, target) in zip(directionNames, song.header.directions)
        where Int(target) == number {
            events.append(sign)
        }
        return events
    }

    private static func keyInEffect(_ song: Song, before index: Int) -> Int8 {
        song.measureHeaders.prefix(index).last { $0.keyChange != nil }?.keyChange?.root
            ?? song.header.key
    }

    private static let directionNames = [
        "Coda", "Double Coda", "Segno", "Segno Segno", "Fine", "Da Capo", "Da Capo al Coda",
        "Da Capo al Double Coda", "Da Capo al Fine", "Da Segno", "Da Segno al Coda",
        "Da Segno al Double Coda", "Da Segno al Fine", "Da Segno Segno", "Da Segno Segno al Coda",
        "Da Segno Segno al Double Coda", "Da Segno Segno al Fine", "Da Coda", "Da Double Coda",
    ]

    private static func pitchName(_ midi: Int) -> String {
        let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
        return names[((midi % 12) + 12) % 12] + "\(midi / 12 - 1)"
    }

    private static func row(_ label: String, _ value: String) -> String {
        "  " + label.padding(toLength: 12, withPad: " ", startingAt: 0) + value
    }

    private static func keyDescription(_ key: Int8) -> String {
        switch key {
        case 0: "no sharps or flats"
        case 1: "1 sharp"
        case -1: "1 flat"
        case 2...: "\(key) sharps"
        default: "\(-Int(key)) flats"
        }
    }
}
