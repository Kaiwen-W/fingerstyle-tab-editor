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

    private static func row(_ cells: [String]) -> String {
        let widths = [10, 7, 8, 8, 6, 7, 18, 0]
        return "  "
            + zip(cells, widths).map { cell, width in
                cell + String(repeating: " ", count: max(0, width - cell.count))
            }.joined()
    }

    /// "0:01.500"
    private static func clock(_ seconds: Double) -> String {
        let thousandths = Int((seconds * 1000).rounded())
        let rest = fixed(Double(thousandths % 60_000) / 1000, 3)
        return "\(thousandths / 60_000):\(rest.count < 6 ? "0" : "")\(rest)"
    }

    private static func fixed(_ value: Double, _ places: Int) -> String {
        let scale = (0..<places).reduce(1) { all, _ in all * 10 }
        let whole = Int((value * Double(scale)).rounded())
        let part = String(whole % scale)
        return "\(whole / scale)." + String(repeating: "0", count: places - part.count) + part
    }

    /// "1", "1.5", "2.333"
    private static func short(_ value: Double) -> String {
        var text = fixed(value, 3)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    /// As on the tab for six strings (e B G D A E), otherwise the string's number.
    private static func stringName(_ string: Int, of track: Track) -> String {
        let names = ["e", "B", "G", "D", "A", "E"]
        return track.stringCount == 6 ? names[string - 1] : "\(string)"
    }

    private static func pitchName(_ pitch: Int, inFlats: Bool) -> String {
        let sharps = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
        let flats = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]
        return "\((inFlats ? flats : sharps)[pitch % 12])\(pitch / 12 - 1)"
    }

    private static func dynamicName(_ velocity: Int) -> String {
        let names = ["ppp", "pp", "p", "mp", "mf", "f", "ff", "fff"]
        return names[min(7, velocity / 16)]
    }
}

extension Song {
    fileprivate func isInFlats(_ bar: Int) -> Bool { key(ofBar: bar).root < 0 }
}
