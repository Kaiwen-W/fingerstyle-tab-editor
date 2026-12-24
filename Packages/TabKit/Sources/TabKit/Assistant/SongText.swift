import Foundation

/// The song as the text the assistant reads (S9.1), in the form of
/// plans/ai-assistant/tested-prompt.md. Of the song's details it gives only the title and the
/// artist: never the file's name or place, or who made the tab.
public enum SongText {
    /// The whole song: a few lines about it, then every bar.
    public static func song(_ song: Song, track index: Int) -> String {
        guard BarText.isGuitar(index, in: song) else { return "" }
        let track = song.tracks[index]
        let overview = SongOverview(song, fileName: "Untitled")
        let tuning = track.openStrings.map { WrittenPitch.plainName(Int($0)) }
        let count = song.measureHeaders.count
        let top = """
            Title: \(oneLine(overview.windowTitle))
            Tempo: \(song.header.tempo) bpm. Key as written (chord shapes, before the capo): \
            \(plain(overview.key)). Capo: \(track.capo).
            Tuning, low to high: \(tuning.joined(separator: " ")). \
            Highest fret: \(track.fretCount). Bars: \(count).
            """
        return count == 0 ? top : top + "\n\n" + bars(1...count, of: song, track: index)
    }

    /// Bars by number (1 is the first); those the song doesn't have are left out. A voice with
    /// nothing in a bar has no line.
    public static func bars(
        _ numbers: ClosedRange<Int>, of song: Song, track index: Int
    ) -> String {
        guard BarText.isGuitar(index, in: song) else { return "" }
        let track = song.tracks[index]
        let frets = track.resolvedFrets()
        let staff = StaffNotes(song: song, track: index)
        var lines: [String] = []
        for bar in track.measures.indices
        where numbers.contains(bar + 1) && song.measureHeaders.indices.contains(bar) {
            lines.append(title(ofBar: bar, in: song, keys: staff.keys))
            for (voice, stored) in track.measures[bar].voices.enumerated() {
                let staffBeats = staff.bars[bar].filter { $0.voice == voice }
                var beats: [String] = []
                var place = 0
                for (beat, beatFrets) in zip(stored.beats, frets[bar][voice])
                where beat.status != 0 {
                    let written = WrittenBeat(beat, frets: beatFrets, in: track)
                    let pitches = written.notes.map { note in
                        note.fret == nil
                            ? nil : staffBeats[beats.count].notes.first { $0.string == note.string }
                    }
                    beats.append(
                        "@\(WrittenBeat.place(place, in: song.timeSignature(ofBar: bar))) "
                            + written.written(pitches: pitches.map { $0?.pitch.soundingName }))
                    place += BarCheck.units(beat)
                }
                if !beats.isEmpty {
                    lines.append("  \(BarText.voices[voice]): " + beats.joined(separator: "; "))
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    /// "bar 9 (4/4) section "Verse 1" repeat-start".
    private static func title(ofBar bar: Int, in song: Song, keys: [StaffKey]) -> String {
        let header = song.measureHeaders[bar]
        let signature = song.timeSignature(ofBar: bar)
        var parts = ["bar \(bar + 1) (\(signature.numerator)/\(signature.denominator))"]
        if let marker = header.marker {
            parts.append("section \(WrittenBeat.quoted(marker.title))")
        }
        if header.isRepeatOpen { parts.append("repeat-start") }
        if let times = header.repeatClose { parts.append("repeat-end x\(times)") }
        if let endings = header.repeatAlternative, endings != 0 {
            let numbers = (0..<8).filter { endings & (1 << $0) != 0 }.map { "\($0 + 1)" }
            parts.append("ending \(numbers.joined(separator: ","))")
        }
        if bar > 0, keys[bar] != keys[bar - 1] {
            let name = SongOverview.keyName(sharps: keys[bar].sharps, minor: keys[bar].isMinor)
            parts.append("key \(plain(name))")
        }
        return parts.joined(separator: " ")
    }

    private static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    /// With signs a GP5 file can store, as the assistant should write them too.
    fileprivate static func plain(_ name: String) -> String {
        name.replacing("♯", with: "#").replacing("♭", with: "b")
    }
}

extension WrittenPitch {
    /// "G#3": the staff is written an octave higher than the guitar sounds.
    fileprivate var soundingName: String {
        SongText.plain(
            WrittenPitch(letter: letter, octave: octave - 1, alteration: alteration).name)
    }

    fileprivate static func plainName(_ midi: Int) -> String {
        SongText.plain(StaffKey(sharps: 0).usualPitch(midi).name)
    }
}
