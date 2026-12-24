/// Lets notes ring for as long as possible (S9.2): each is held until its string is played again,
/// the chord changes, the bar ends, or the hand would have to stretch over more than four frets.
/// Tried by ear in the experiments (plans/ai-assistant/plan.md, §4).
enum RingOn {
    private static let widestStretch = 4

    private struct Placed {
        var index: Int
        var start: Int
        var end: Int
        var beat: Beat
        var frets: [Int]

        func has(_ string: Int) -> Bool { beat.notes.contains { $0.string == string } }
    }

    /// Holds the bass notes of a voice, or all its notes on one string. Returns how many now last
    /// longer.
    static func apply(string: Int?, bar: Int, voice: Int, on editor: inout NoteEditor) -> Int {
        // Chosen from the bar as it is now: a lower note held on under a later one doesn't make
        // that one any less a bass note.
        let frets = editor.song.tracks[editor.track].resolvedFrets()[bar]
        let chosen = placed(bar, voice, frets, in: editor).flatMap { place in
            place.beat.struckNotes.filter { note in
                // The lowest note of its beat, on the D, A or E string.
                let isBass =
                    note.string >= 4 && !place.beat.notes.contains { $0.string > note.string }
                return note.value?.isDead != true && (string.map { $0 == note.string } ?? isBass)
            }.map { (index: place.index, note: $0) }
        }
        var count = 0
        for (index, note) in chosen
        where hold(note, from: index, bar: bar, voice: voice, on: &editor) {
            count += 1
        }
        return count
    }

    /// The beats of a voice; the frets are those of the whole bar, `resolvedFrets()[bar]`.
    private static func placed(
        _ bar: Int, _ voice: Int, _ barFrets: [[[Int]]], in editor: NoteEditor
    ) -> [Placed] {
        let frets = barFrets[voice]
        var start = 0
        var result: [Placed] = []
        for (index, beat) in editor.beats(inBar: bar, voice: voice).enumerated()
        where beat.status != 0 {
            let end = start + BarCheck.units(beat)
            result.append(
                Placed(index: index, start: start, end: end, beat: beat, frets: frets[index]))
            start = end
        }
        return result
    }

    private static func hold(
        _ note: Note, from index: Int, bar: Int, voice: Int, on editor: inout NoteEditor
    ) -> Bool {
        let frets = editor.song.tracks[editor.track].resolvedFrets()[bar]
        let own = placed(bar, voice, frets, in: editor)
        let other = placed(bar, 1 - voice, frets, in: editor)
        guard let first = own.first(where: { $0.index == index }) else { return false }
        let fret = Int(note.value?.fret ?? 0)
        var chord = chordName(at: first.start, bar: bar, in: editor)
        var isLonger = false
        for next in own where next.index > index {
            if let same = next.beat.notes.first(where: { $0.string == note.string }),
                next.beat.status != 2
            {
                guard same.value?.isTie == true else { break }
                // Already held here, over a change of chord too if the song does so.
                chord = chordName(at: next.start, bar: bar, in: editor)
                continue
            }
            let beside = other.filter { $0.start < next.end && $0.end > next.start }
            // Another name; the same one written again is no change.
            let isNewChord = ([next] + beside.filter { $0.start >= next.start }).contains {
                $0.beat.chordName.map { $0 != chord } == true
            }
            let sounding = ([next] + beside).filter { $0.beat.status != 2 }
            let isOutOfReach =
                fret > 0
                && sounding.contains {
                    zip($0.beat.notes, $0.frets).contains { other, otherFret in
                        other.value?.isDead != true && otherFret > 0
                            && abs(otherFret - fret) > widestStretch
                    }
                }
            if isNewChord || isOutOfReach || sounding.contains(where: { $0.has(note.string) }) {
                break
            }
            do {
                try editor.hold(note.string, at: .init(bar: bar, voice: voice, index: next.index))
            } catch { break }
            isLonger = true
        }
        return isLonger
    }

    /// The last name written at or before a moment, in this bar or an earlier one.
    private static func chordName(at start: Int, bar: Int, in editor: NoteEditor) -> String? {
        for earlier in stride(from: bar, through: 0, by: -1) {
            var last: (start: Int, name: String)?
            for voice in [0, 1] {
                var place = 0
                for beat in editor.beats(inBar: earlier, voice: voice) where beat.status != 0 {
                    if earlier == bar, place > start { break }
                    if let name = beat.chordName, place >= last?.start ?? 0 { last = (place, name) }
                    place += BarCheck.units(beat)
                }
            }
            if let last { return last.name }
        }
        return nil
    }
}
