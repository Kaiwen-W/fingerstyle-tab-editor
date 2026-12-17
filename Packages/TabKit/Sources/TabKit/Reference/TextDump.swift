/// Plain-text summaries of a file for people to read (`tabtool dump`).
public enum TextDump {
    public static func header(_ read: GP5.HeaderRead) -> String {
        let h = read.header
        let version = h.version == .v500 ? "5.00" : "5.10"
        let lyricLines = h.lyrics.lines.filter { !$0.text.isEmpty }
        var lines = [
            h.artist.isEmpty ? h.title : "\(h.title) — \(h.artist)",
            row("subtitle", h.subtitle.isEmpty ? "-" : h.subtitle),
            row("file", "Guitar Pro \(version)"),
            row("tempo", "\(h.tempo) bpm" + (h.tempoName.isEmpty ? "" : " \"\(h.tempoName)\"")),
            row("key", keyDescription(h.key)),
            row("bars", "\(read.measureCount)"),
            row("tracks", "\(read.trackCount)"),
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
