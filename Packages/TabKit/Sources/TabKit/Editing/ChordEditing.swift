import Foundation

/// What a chord name looks like, to tell one stored as a beat's text ("Em7", "D/F#") from other
/// words ("Fade", "Close, like speech").
public enum ChordName {
    /// .gp5 keeps a name in 22 bytes, one for each character.
    static let longest = 22

    private static let words = [
        "maj", "min", "dim", "aug", "sus", "add", "alt", "no", "omit", "m", "M", "+", "-", "°", "ø",
    ]
    private static let numbers = ["69", "11", "13", "2", "3", "4", "5", "6", "7", "9"]

    /// A root (C, F#, Bb), then only what chord names are made of, then perhaps a bass note.
    public static func isChordName(_ text: String) -> Bool {
        guard text.unicodeScalars.count <= longest, let root = root(of: text) else { return false }
        var rest = text.dropFirst(root.length)
        var last = ""
        var depth = 0
        func take(from list: [String]) -> String? { list.first { rest.hasPrefix($0) } }
        while let next = rest.first {
            let token: String
            if next == "/" {
                let bass = String(rest.dropFirst())
                // "6/9" is a chord of its own; any other "/" is a bass note, which comes last.
                if last == "6", bass.first == "9" {
                    token = "/9"
                } else {
                    return depth == 0 && Self.root(of: bass)?.length == bass.count
                }
            } else if next == "(" {
                depth += 1
                token = "("
            } else if next == ")" || next == "," {
                guard depth > 0, !["(", ",", "add", "no", "omit"].contains(last) else {
                    return false
                }
                if next == ")" { depth -= 1 }
                token = String(next)
            } else if let number = take(from: numbers) {
                guard !numbers.contains(last), last != "/9" else { return false }
                token = number
            } else if next == "b" || next == "#" {
                let altered = rest.dropFirst()
                guard numbers.contains(where: { altered.hasPrefix($0) }) else { return false }
                token = String(next)
            } else if let word = take(from: words), word != last {
                token = word
            } else {
                return false
            }
            if ["add", "no", "omit"].contains(last), !numbers.contains(token),
                token != "b", token != "#"
            {
                return false
            }
            rest = rest.dropFirst(token.count)
            last = token
        }
        return depth == 0 && !["add", "no", "omit"].contains(last)
    }

    /// The note a name starts with: 0 for C up to 11 for B, and how many characters it takes.
    static func root(of name: String) -> (pitch: Int, isFlat: Bool, length: Int)? {
        let letters: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        guard let letter = name.first.flatMap({ letters[$0] }) else { return nil }
        switch name.dropFirst().first {
        case "#": return ((letter + 1) % 12, false, 2)
        case "b": return ((letter + 11) % 12, true, 2)
        default: return (letter, false, 1)
        }
    }
}

extension Chord {
    /// A name without a fret diagram, stored as Guitar Pro stores one.
    init(named name: String) {
        // Any text can be a name (N.C.); only a chord has a root.
        let root = ChordName.isChordName(name) ? ChordName.root(of: name) : nil
        let kind = name.dropFirst(root?.length ?? 0)
        let isMinor = root != nil && kind.hasPrefix("m") && !kind.hasPrefix("maj")
        self.init(
            name: name,
            format: .new(
                NewChord(
                    sharp: root?.isFlat != true, skipped: [0, 0, 0],
                    root: UInt8(root?.pitch ?? 0), type: isMinor ? 1 : 0, chordExtension: 0,
                    bass: 0, tonality: 0, add: false, fifth: 0, ninth: 0, eleventh: 0,
                    firstFret: 0, frets: Array(repeating: -1, count: 7), barreCount: 0,
                    barreFrets: Array(repeating: 0, count: 5),
                    barreStarts: Array(repeating: 0, count: 5),
                    barreEnds: Array(repeating: 0, count: 5),
                    omissions: Array(repeating: true, count: 7), skippedAfterOmissions: 0,
                    fingerings: Array(repeating: -2, count: 7), show: false)))
    }

    var hasDiagram: Bool {
        switch format {
        case .old(_, let frets): !frets.isEmpty
        case .new(let chord): chord.frets.contains { $0 >= 0 }
        }
    }
}

extension Beat {
    /// The beat's chord name: its chord's, or else its text where that reads as one (1a).
    public var chordName: String? {
        if let chord, !chord.name.isEmpty { return chord.name }
        return textChordName
    }

    /// The chord to draw above the beat.
    public var shownChord: Chord? {
        guard chord?.name.isEmpty != false, let name = textChordName else { return chord }
        return named(name)
    }

    /// The name in the text, whether or not there is a chord as well.
    private var textChordName: String? {
        guard let words = textBesideThump?.trimmed, ChordName.isChordName(words) else { return nil }
        return words
    }

    /// Named with text only.
    fileprivate var hasTextChord: Bool {
        chord?.name.isEmpty != false && textChordName != nil
    }

    /// A chord of this name for the beat; a fret diagram it has stays.
    private func named(_ name: String) -> Chord {
        guard var chord, chord.hasDiagram else { return Chord(named: name) }
        chord.name = name
        return chord
    }

    /// Names the beat's chord; empty takes the chord away. A name in the text goes, other text
    /// stays.
    fileprivate mutating func setChordName(_ name: String) {
        chord = name.isEmpty ? nil : named(name)
        if textChordName != nil { removeTextBesideThump() }
    }
}

extension Song {
    /// Names used in the song that start with what was typed and go on: Em7, Em9, Em11 (3b).
    public func chordNames(startingWith start: String) -> [String] {
        let start = start.trimmed
        guard !start.isEmpty else { return [] }
        let beats = tracks.lazy.flatMap(\.measures).flatMap(\.voices).flatMap(\.beats)
        let names = Set(beats.compactMap(\.chordName))
        return Array(
            names.filter { $0.hasPrefix(start) && $0 != start }
                .sorted { $0.compare($1, options: .numeric) == .orderedAscending }
                .prefix(5))
    }
}

/// Naming chords above beats (S4.3, choices A 1a 2a 3b). There is one name for each moment,
/// whichever voice's beat holds it. Each call is one undo step.
extension NoteEditor {
    /// The name drawn at the cursor's moment.
    public func chordName(at cursor: TabCursor) -> String? {
        namedBeats(at: cursor).first.flatMap { beat(at: $0).chordName }
    }

    /// Why no name can be put here; nil when one can.
    public func chordNameRefusal(at cursor: TabCursor) -> String? {
        guard beats(at: Moment(cursor)).isEmpty else { return nil }
        if case .failure(let message) = Self.locate(cursor, in: song, track: track) {
            return message
        }
        if case .refused(let message) = placing(nil, at: cursor) { return message }
        return nil
    }

    /// Names the chord at the cursor; an empty name takes it away. It goes on the beat that has
    /// one already, else on this voice's beat, else the other voice's; where neither has a beat a
    /// rest is written for it.
    public mutating func setChordName(_ name: String, at cursor: TabCursor) -> EditOutcome {
        stopTyping()
        // One byte for each character, so an accent typed on its own joins its letter.
        let name = name.precomposedStringWithCanonicalMapping.trimmed
        if let message = Self.refusal(ofChordName: name) { return refuse(message, at: cursor) }
        let old = chordName(at: cursor)
        guard name != old ?? "" else {
            return EditOutcome(song: song, cursor: cursor, changed: false)
        }
        if let message = chordNameRefusal(at: cursor) { return refuse(message, at: cursor) }
        var changed = song
        var after = cursor
        var message: String?
        let named = namedBeats(at: cursor)
        let starting = beats(at: Moment(cursor))
        if name.isEmpty {
            if named.contains(where: { beat(at: $0).chord?.hasDiagram == true }) {
                message = "The chord’s fret diagram went with its name. ⌘Z brings them back."
            }
            for place in named { changed.setChordName("", at: place, track: track) }
        } else if let place = named.first ?? starting.first(where: { $0.voice == cursor.voice })
            ?? starting.first
        {
            changed.setChordName(name, at: place, track: track)
        } else if case .placed(let song, let beat) = placing(nil, at: cursor) {
            changed = song
            after.beat = beat
            changed.setChordName(
                name,
                at: SelectedBeat(
                    bar: cursor.bar, voice: cursor.voice, beat: beat, tick: cursor.tick),
                track: track)
        }
        let action = old == nil ? "Add" : name.isEmpty ? "Remove" : "Change"
        record("\(action) Chord Name", after: changed, cursorBefore: cursor, cursorAfter: after)
        return EditOutcome(song: song, cursor: after, changed: true, message: message)
    }

    private static func refusal(ofChordName name: String) -> String? {
        if name.unicodeScalars.contains(
            where: CharacterSet.newlines.union(.controlCharacters).contains)
        {
            return "A chord name is a single line."
        }
        if name.contains(where: { $0 == "♯" || $0 == "♭" }) {
            return "Type # for sharp and b for flat. A GP5 file can't store ♯ or ♭."
        }
        if let character = name.first(where: { (try? CP1252.encode(String($0))) == nil }) {
            return "“\(character)” can't be saved in a GP5 file. The name was not changed."
        }
        guard name.unicodeScalars.count <= ChordName.longest else {
            return "A chord name can have at most \(ChordName.longest) characters."
        }
        return nil
    }

    /// The beats at the cursor's moment that have a name, voice 1's first.
    private func namedBeats(at cursor: TabCursor) -> [SelectedBeat] {
        beats(at: Moment(cursor)).filter { beat(at: $0).chordName != nil }
    }

    // MARK: Names stored as text (1a)

    /// How many beats of this track have a chord name only in their text.
    public var textChordCount: Int {
        guard song.tracks.indices.contains(track) else { return 0 }
        return song.tracks[track].measures.lazy.flatMap(\.voices).flatMap(\.beats)
            .count { $0.hasTextChord }
    }

    /// Makes them chords, as one edit. Other text stays.
    public mutating func convertTextChords(at cursor: TabCursor) -> EditOutcome {
        stopTyping()
        let count = textChordCount
        guard count > 0 else {
            return refuse("There are no chord names stored as text.", at: cursor)
        }
        var changed = song
        for bar in changed.tracks[track].measures.indices {
            for voice in changed.tracks[track].measures[bar].voices.indices {
                let beats = changed.tracks[track].measures[bar].voices[voice].beats
                for (index, beat) in beats.enumerated() where beat.hasTextChord {
                    changed.tracks[track].measures[bar].voices[voice].beats[index]
                        .setChordName(beat.chordName ?? "")
                }
            }
        }
        record("Convert Text Chords", after: changed, cursorBefore: cursor, cursorAfter: cursor)
        return EditOutcome(
            song: song, cursor: cursor, changed: true,
            message: count == 1
                ? "1 text chord is now a chord name. ⌘Z turns it back."
                : "\(count) text chords are now chord names. ⌘Z turns them back.")
    }
}

extension Song {
    fileprivate mutating func setChordName(_ name: String, at place: SelectedBeat, track: Int) {
        tracks[track].measures[place.bar].voices[place.voice].beats[place.beat].setChordName(name)
    }
}
