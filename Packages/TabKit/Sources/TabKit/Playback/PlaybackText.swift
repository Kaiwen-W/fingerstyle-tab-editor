extension PlaybackEvents {
    /// A readable list for checking by eye: time, string and fret, pitch, length, loudness.
    public static func text(_ song: Song, track: Int) -> String {
        guard song.tracks.indices.contains(track) else { return "" }
        let list = PlaybackEvents(song: song, track: track)
        let guitar = song.tracks[track]
        let title = [song.header.title, song.header.artist].filter { !$0.isEmpty }
        let bars = song.measureHeaders.count
        let played = list.order.count == bars ? "" : " (\(list.order.count) as played)"
        var lines = [
            title.isEmpty ? "Untitled" : title.joined(separator: " — "),
            "  \(bars) \(bars == 1 ? "bar" : "bars")\(played), \(list.notes.count) notes, "
                + "lasts \(clock(list.seconds(at: list.length))), "
                + (guitar.capo > 0 ? "capo \(guitar.capo), " : "")
                + "tempo \(list.tempos.first?.bpm ?? 120)",
            row(["time", "beat", "voice", "string", "fret", "pitch", "length", "loudness"]),
        ]
        var tempos = list.tempos.dropFirst()
        var notes = list.notes[...]
        var times: [Int: Int] = [:]
        for (index, bar) in list.order.enumerated() {
            let barStart = list.barStarts[index]
            let end = index + 1 < list.order.count ? list.barStarts[index + 1] : list.length
            times[bar, default: 0] += 1
            let time = times[bar] ?? 1
            lines.append("bar \(bar + 1)" + (time > 1 ? " (\(ordinal(time)) time)" : ""))
            while true {
                let change = tempos.first.flatMap { $0.start < end ? $0 : nil }
                let note = notes.first.flatMap { $0.start < end ? $0 : nil }
                if let change, change.start <= note?.start ?? .infinity {
                    lines.append("  \(clock(list.seconds(at: change.start)))  tempo \(change.bpm)")
                    tempos.removeFirst()
                } else if let note {
                    let beat =
                        Double(4) / Double(max(1, song.timeSignature(ofBar: bar).denominator))
                    let from = list.seconds(at: note.start)
                    let lasts = list.seconds(at: note.start + note.length) - from
                    lines.append(
                        row([
                            clock(from), short((note.start - barStart) / beat + 1),
                            note.voice == 0 ? "melody" : "thumb",
                            stringName(note.string, of: guitar), "\(note.fret)",
                            note.isDead
                                ? "dead" : pitchName(note.pitch, inFlats: song.isInFlats(bar)),
                            "\(fixed(lasts, 3)) s (\(short(note.length / beat)))",
                            dynamicName(note.velocity),
                        ]))
                    notes.removeFirst()
                } else {
                    break
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    /// "2nd", "3rd", "11th"
    private static func ordinal(_ number: Int) -> String {
        let endings = [1: "st", 2: "nd", 3: "rd"]
        let isTeen = (11...13).contains(number % 100)
        return "\(number)" + (isTeen ? "th" : endings[number % 10] ?? "th")
    }

    fileprivate static func row(
        _ cells: [String], widths: [Int] = [10, 7, 8, 8, 6, 7, 18, 0]
    ) -> String {
        "  "
            + zip(cells, widths).map { cell, width in
                cell + String(repeating: " ", count: max(0, width - cell.count))
            }.joined()
    }

    /// "0:01.500"
    fileprivate static func clock(_ seconds: Double) -> String {
        let thousandths = Int((seconds * 1000).rounded())
        let rest = fixed(Double(thousandths % 60_000) / 1000, 3)
        return "\(thousandths / 60_000):\(rest.count < 6 ? "0" : "")\(rest)"
    }

    fileprivate static func fixed(_ value: Double, _ places: Int) -> String {
        let scale = (0..<places).reduce(1) { all, _ in all * 10 }
        let whole = Int((value * Double(scale)).rounded())
        let part = String(whole % scale)
        return "\(whole / scale)." + String(repeating: "0", count: places - part.count) + part
    }

    /// "1", "1.5", "2.333"
    fileprivate static func short(_ value: Double) -> String {
        var text = fixed(value, 3)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    /// As on the tab for six strings (e B G D A E), otherwise the string's number.
    fileprivate static func stringName(_ string: Int, of track: Track) -> String {
        let names = ["e", "B", "G", "D", "A", "E"]
        return track.stringCount == 6 ? names[string - 1] : "\(string)"
    }

    fileprivate static func pitchName(_ pitch: Int, inFlats: Bool) -> String {
        let sharps = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
        let flats = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]
        return "\((inFlats ? flats : sharps)[pitch % 12])\(pitch / 12 - 1)"
    }

    fileprivate static func dynamicName(_ velocity: Int) -> String {
        let names = ["ppp", "pp", "p", "mp", "mf", "f", "ff", "fff"]
        return names[min(7, velocity / 16)]
    }
}

extension PlaybackPerformance {
    /// A readable list of what the hands do, for checking by eye.
    public static func text(_ song: Song, track: Int) -> String {
        guard song.tracks.indices.contains(track) else { return "" }
        typealias List = PlaybackEvents
        let performance = PlaybackPerformance(song: song, track: track)
        var rows = performance.hits.map { hit in
            (
                hit.start, hit.bar,
                "  \(List.clock(hit.start))  \(hit.kind == .nailSnare ? "nail snare" : "\(hit.kind)")  "
                    + List.dynamicName(hit.velocity)
            )
        }
        rows += performance.sounds.map { sound in
            // Between two notes, some harmonics' pitches are rounded to the nearest.
            let pitch = Int(sound.pitch.rounded())
            let cells = [
                List.clock(sound.start), "\(List.fixed(sound.stop - sound.start, 3)) s",
                List.stringName(sound.string, of: song.tracks[track]), "\(sound.fret)",
                sound.tone == .dead
                    ? "dead" : List.pitchName(pitch, inFlats: song.isInFlats(sound.bar)),
                List.dynamicName(sound.velocity), sound.how,
            ]
            return (sound.start, sound.bar, List.row(cells, widths: Self.widths))
        }
        var lines = [
            List.row(
                ["starts", "lasts", "string", "fret", "pitch", "loudness", "how"], widths: widths)
        ]
        var bar: Int?
        // Hits come first in the list, so they stay above the notes they sound with.
        for row in rows.enumerated().sorted(by: { ($0.1.0, $0.0) < ($1.1.0, $1.0) }).map(\.1) {
            if row.1 != bar { lines.append("bar \(row.1 + 1)") }
            bar = row.1
            lines.append(row.2)
        }
        return lines.joined(separator: "\n")
    }

    private static let widths = [10, 10, 8, 6, 7, 10, 0]
}

extension PlaybackPerformance.Sound {
    /// "joined", "plucked, palm muted", "plucked, moves +2"
    fileprivate var how: String {
        let struck =
            switch attack {
            case .plucked: "plucked"
            case .joined: "joined"
            case .tapped: "tapped"
            case .popped: "popped"
            }
        var words = [struck]
        if isGrace { words.append("grace note") }
        switch tone {
        case .palmMuted: words.append("palm muted")
        case .harmonic: words.append("harmonic")
        case .normal, .dead: break
        }
        if let furthest = bend.map(\.semitones).max(by: { abs($0) < abs($1) }), furthest != 0 {
            let sign = furthest > 0 ? "+" : "-"
            words.append("moves \(sign)\(PlaybackEvents.short(abs(furthest)))")
        }
        if let vibrato { words.append(vibrato.isWide ? "wide vibrato" : "vibrato") }
        return words.joined(separator: ", ")
    }
}

extension Song {
    fileprivate func isInFlats(_ bar: Int) -> Bool { key(ofBar: bar).root < 0 }
}
