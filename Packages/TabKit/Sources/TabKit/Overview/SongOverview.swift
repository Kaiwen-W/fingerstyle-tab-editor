import Foundation

/// What the document window shows about a song before any tab is drawn: the title line, the
/// header above the tab, the guitar tracks to choose from, the sections and a one-line summary.
public struct SongOverview: Equatable, Sendable {
    public struct GuitarTrack: Equatable, Sendable {
        /// Position in `Song.tracks`.
        public var trackIndex: Int
        public var name: String
        /// Under the track picker, e.g. "6 strings · E A D G B E · capo 4".
        public var detail: String
        /// In the header, e.g. "Standard tuning · Capo 4".
        public var tuningLine: String
    }

    public struct Section: Equatable, Sendable {
        public var name: String
        /// 1-based, as musicians count.
        public var bar: Int
    }

    /// The song's title, or the file name when it has none.
    public var title: String
    /// "Title — Artist".
    public var windowTitle: String
    /// "Artist · Subtitle" (either may be missing).
    public var byline: String
    /// "♩ = 106  Relaxed".
    public var tempo: String
    /// The key at the start of the song: "G major".
    public var key: String
    /// Tracks the app can show: 6 strings and not drums.
    public var guitarTracks: [GuitarTrack]
    /// One per bar with a section marker.
    public var sections: [Section]
    /// "89 bars · 4/4 · Guitar Pro 5.00".
    public var summary: String

    /// `fileName` is used when the song has no title.
    public init(_ song: Song, fileName: String) {
        let header = song.header
        let songTitle = header.title.trimmed
        title = songTitle.isEmpty ? fileName : songTitle
        windowTitle = Self.windowTitle(of: header, fileName: fileName)
        byline = [header.artist.trimmed, header.subtitle.trimmed].filter { !$0.isEmpty }
            .joined(separator: " · ")
        let tempoName = header.tempoName.trimmed
        tempo = "♩ = \(header.tempo)" + (tempoName.isEmpty ? "" : "  \(tempoName)")
        let startKey = song.measureHeaders.first?.keyChange
        key = Self.keyName(
            sharps: Int(startKey?.root ?? header.key), minor: startKey?.type == 1)

        guitarTracks = song.tracks.enumerated().compactMap { index, track in
            guard track.stringCount == 6, !track.isPercussion else { return nil }
            let name = track.name.trimmed
            let notes = track.openStrings.map { Self.noteName(Int($0)) }.joined(separator: " ")
            let isStandard = track.openStrings == Self.standardTuning
            return GuitarTrack(
                trackIndex: index,
                name: name.isEmpty ? "Track \(index + 1)" : name,
                detail: "6 strings · \(notes)" + (track.capo > 0 ? " · capo \(track.capo)" : ""),
                tuningLine: (isStandard ? "Standard tuning" : "Tuning \(notes)")
                    + (track.capo > 0 ? " · Capo \(track.capo)" : ""))
        }

        sections = song.measureHeaders.enumerated().compactMap { index, bar in
            guard let marker = bar.marker else { return nil }
            return Section(name: Self.sectionName(marker), bar: index + 1)
        }

        let bars = song.measureHeaders.count
        var meters: [String] = []
        for index in song.measureHeaders.indices {
            let signature = song.timeSignature(ofBar: index)
            let text = "\(signature.numerator)/\(signature.denominator)"
            if !meters.contains(text) { meters.append(text) }
        }
        let version =
            switch header.version {
            case .v500: "Guitar Pro 5.00"
            case .v510: "Guitar Pro 5.10"
            }
        summary = [bars == 1 ? "1 bar" : "\(bars) bars", meters.joined(separator: ", "), version]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// "Title — Artist"; the file name stands in for a missing title. Needs only the header, so
    /// lists of files (e.g. recent songs) can show it without reading the whole song.
    public static func windowTitle(of header: SongHeader, fileName: String) -> String {
        let title = header.title.trimmed.isEmpty ? fileName : header.title.trimmed
        let artist = header.artist.trimmed
        return artist.isEmpty ? title : "\(title) — \(artist)"
    }

    /// E2 A2 D3 G3 B3 E4, lowest string first.
    private static let standardTuning: [Int32] = [40, 45, 50, 55, 59, 64]

    /// A section's name as shown in the sidebar and above the tab.
    public static func sectionName(_ marker: Marker) -> String {
        let name = marker.title.trimmed
        return name.isEmpty ? "Untitled section" : name
    }

    /// A key from its number of sharps (positive) or flats (negative): "F♯ major", "C minor".
    public static func keyName(sharps: Int, minor: Bool) -> String {
        // Around the circle of fifths, from 7 flats to 7 sharps.
        let majors = [
            "C♭", "G♭", "D♭", "A♭", "E♭", "B♭", "F", "C", "G", "D", "A", "E", "B", "F♯", "C♯",
        ]
        let minors = [
            "A♭", "E♭", "B♭", "F", "C", "G", "D", "A", "E", "B", "F♯", "C♯", "G♯", "D♯", "A♯",
        ]
        let index = min(max(sharps, -7), 7) + 7
        return minor ? "\(minors[index]) minor" : "\(majors[index]) major"
    }

    /// Flats, as guitarists usually name lowered tunings (E♭ standard, drop D♭).
    public static func noteName(_ midi: Int) -> String {
        let names = ["C", "D♭", "D", "E♭", "E", "F", "G♭", "G", "A♭", "A", "B♭", "B"]
        return names[((midi % 12) + 12) % 12]
    }
}

extension String {
    fileprivate var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
