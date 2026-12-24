import Foundation

/// Everything the assistant's text says about one beat (S9.1): `SongText` writes it, `BarText`
/// reads it. What a beat stores beyond this (loudness, fingers, a bend's size, a tempo change…)
/// isn't in the text, and stays as it is when the beat is rewritten.
///
///     @2.5 1/8 e3[hammer]=G4 Dx {letRing, thump, chord Em7, text "slower"}
struct WrittenBeat: Equatable {
    struct Length: Equatable {
        /// 1, 2, 4 … 64: a part of a semibreve.
        var part = 4
        var isDotted = false
        var tuplet: Int32?
    }

    struct Note: Equatable {
        /// 1 = highest string.
        var string: Int
        /// nil: a dead note.
        var fret: Int?
        /// Those of this note alone. `tie` is one, `dead` isn't.
        var marks: Set<Technique> = []

        var isHeld: Bool { marks.contains(.tie) }
    }

    var length = Length()
    /// Highest string first; a rest has none.
    var notes: [Note] = []
    /// Those of the whole beat.
    var marks: Set<Technique> = []
    var hits: Set<GuitarHit> = []
    /// When read from a text, nil says nothing about it and an empty one takes it away.
    var chord: String?
    var text: String?

    /// Highest first, named by place whatever the tuning.
    static let strings: [Character] = ["e", "B", "G", "D", "A", "E"]

    // MARK: A stored beat

    /// `frets`: what `Track.resolvedFrets` gives for its notes.
    init(_ beat: Beat, frets: [Int], in track: Track) {
        length = Length(beat)
        if beat.status != 2 {
            notes = zip(beat.notes, frets).map { note, fret in
                let marks = NoteTechniques(
                    note, in: beat, fret: fret,
                    openPitch: NoteEditor.openPitch(of: note.string, in: track)
                ).on.filter { !Self.isForWholeBeat($0) && $0 != .dead }
                return Note(
                    string: note.string, fret: note.value?.isDead == true ? nil : fret,
                    marks: marks)
            }
        }
        marks = beat.wholeBeatTechniques
        if beat.effects?.isVibrato == true { marks.insert(.wideVibrato) }
        hits = Set(beat.hits)
        chord = beat.chordName
        // A chord name can be stored as text: it is written once.
        if let words = beat.textBesideHits, chord == nil || words.trimmed != chord { text = words }
    }

    /// Wide vibrato is stored for the beat, though the panel shows it with a note's marks.
    static func isForWholeBeat(_ mark: Technique) -> Bool {
        mark.isForWholeBeat || mark == .wideVibrato
    }

    private static let bends: Set<Technique> = [.bend, .bendRelease]
    /// These need a size or a fret, which the text doesn't have.
    static let sizedMarks: Set<Technique> = bends.union([
        .grace, .artificialHarmonic, .tappedHarmonic,
    ])

    /// One kind of bend can be made into the other: it keeps its size.
    static func isOtherBend(_ mark: Technique, than marks: Set<Technique>) -> Bool {
        bends.contains(mark) && !bends.isDisjoint(with: marks)
    }

    static func name(_ string: Int) -> Character { strings[string - 1] }

    // MARK: Writing

    /// `pitches`: what to write after each note; none for a dead note.
    func written(pitches: [String?] = []) -> String {
        var parts = [length.written]
        if notes.isEmpty { parts.append("rest") }
        for (index, note) in notes.enumerated() {
            let pitch = pitches.indices.contains(index) ? pitches[index] : nil
            parts.append(note.written + (pitch.map { "=\($0)" } ?? ""))
        }
        var items = Self.names(marks) + GuitarHit.allCases.filter(hits.contains).map(\.rawValue)
        if let chord { items.append("chord " + (Self.isPlain(chord) ? chord : Self.quoted(chord))) }
        if let text { items.append("text " + Self.quoted(text)) }
        if !items.isEmpty { parts.append("{\(items.joined(separator: ", "))}") }
        return parts.joined(separator: " ")
    }

    fileprivate static func names(_ marks: Set<Technique>) -> [String] {
        Technique.allCases.filter(marks.contains).map { "\($0)" }
    }

    /// Needs no quotation marks: nothing in it could be taken for the format's own signs.
    private static func isPlain(_ name: String) -> Bool {
        !name.isEmpty
            && name.unicodeScalars.allSatisfy {
                CharacterSet.alphanumerics.contains($0) || "#/()+-°.".unicodeScalars.contains($0)
            }
    }

    /// On one line, whatever is in it.
    static func quoted(_ text: String) -> String {
        var result = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"", "\\": result += "\\\(scalar)"
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }

    /// A place in a bar, in beats from 1: "2.5", "1.333".
    static func place(_ units: Int, in signature: TimeSignature) -> String {
        let beat = Double(signature.beatTicks * BarCheck.parts)
        let place = ((Double(units) / beat + 1) * 1000).rounded() / 1000
        return place == place.rounded() ? "\(Int(place))" : "\(place)"
    }
}

extension WrittenBeat.Length {
    /// A stored length no guitar program writes is shown as the nearest one there is.
    init(_ beat: Beat) {
        part = 1 << (min(max(Int(beat.duration), -2), 4) + 2)
        isDotted = beat.isDotted
        tuplet = beat.tupletRatio == (1, 1) ? nil : beat.tuplet
    }

    var written: String { "1/\(part)" + (isDotted ? "." : "") + (tuplet.map { "t\($0)" } ?? "") }

    /// "1/4", "1/8.", "1/8t3".
    init?(_ text: String) {
        guard let match = text.wholeMatch(of: #/1/(1|2|4|8|16|32|64)(\.?)(?:t(\d{1,2}))?/#),
            let part = Int(match.1)
        else { return nil }
        self.part = part
        isDotted = !match.2.isEmpty
        if let count = match.3 {
            tuplet = Int32(count)
            if Beat(tuplet: tuplet).tupletRatio == (1, 1) { return nil }
        }
    }

    /// The one plain or dotted length that lasts this long.
    init?(ticks: Int) {
        for part in [1, 2, 4, 8, 16, 32, 64] {
            for isDotted in [false, true]
            where 3840 / part * (isDotted ? 3 : 2) == ticks * 2 {
                self.init(part: part, isDotted: isDotted)
                return
            }
        }
        return nil
    }

    func store(in beat: inout Beat) {
        beat.duration = Int8(part.trailingZeroBitCount - 2)
        beat.isDotted = isDotted
        beat.tuplet = tuplet
    }
}

extension WrittenBeat.Note {
    var name: String { "\(WrittenBeat.strings[string - 1])\(fret.map(String.init) ?? "x")" }

    var written: String {
        name + (marks.isEmpty ? "" : "[\(WrittenBeat.names(marks).joined(separator: ","))]")
    }
}

// MARK: Reading

extension WrittenBeat {
    /// Cuts a text at a sign, but not inside quotation marks.
    static func split(
        _ text: String, at separator: Unicode.Scalar
    ) throws(AssistantRefusal) -> [String] {
        var parts = [String.UnicodeScalarView()]
        var isQuoted = false
        var isEscaped = false
        for scalar in text.unicodeScalars {
            if scalar == separator, !isQuoted {
                parts.append(.init())
                continue
            }
            if scalar == "\"", !isEscaped { isQuoted.toggle() }
            isEscaped = isQuoted && scalar == "\\" && !isEscaped
            parts[parts.count - 1].append(scalar)
        }
        if isQuoted { throw AssistantRefusal("a quotation mark isn't closed in \(text.trimmed)") }
        return parts.map { String($0) }
    }

    /// One beat's text. The place and the pitches are for the reader's help, so they are skipped:
    /// a beat starts where the one before it ends.
    init(reading written: String) throws(AssistantRefusal) {
        var body = written.trimmed
        var items: [String] = []
        if let open = body.firstIndex(of: "{") {
            guard body.last == "}" else { throw AssistantRefusal("a { has no } in \(body)") }
            items = try Self.split(
                String(body[body.index(after: open)...].dropLast()), at: ",")
            body = String(body[..<open])
        }
        var words = try Self.words(body)
        if words.first?.hasPrefix("@") == true { words.removeFirst() }
        guard let first = words.first else { throw AssistantRefusal("a beat has no length") }
        length = try Self.length(first)
        words.removeFirst()
        if words.isEmpty {
            throw AssistantRefusal("say rest, or the notes, after \(first)")
        } else if words.contains("rest") {
            guard words.count == 1 else { throw AssistantRefusal("a rest can't have notes") }
        } else {
            for word in words { try read(note: word) }
        }
        notes.sort { $0.string < $1.string }
        for item in items { try read(item: item.trimmed) }
    }

    static func length(_ text: String) throws(AssistantRefusal) -> Length {
        guard let length = Length(text) else {
            throw AssistantRefusal(
                "\(text) isn't a length: use 1/1 1/2 1/4 1/8 1/16 1/32, . for dotted, t3 for a triplet"
            )
        }
        return length
    }

    /// Cut at spaces, but not inside [ ].
    private static func words(_ text: String) throws(AssistantRefusal) -> [String] {
        var words = [""]
        var isInside = false
        for character in text {
            if character == "[" { isInside = true }
            if character == "]" { isInside = false }
            if !character.isWhitespace {
                words[words.count - 1].append(character)
            } else if !isInside {
                words.append("")
            }
        }
        if isInside { throw AssistantRefusal("a [ has no ] in \(text.trimmed)") }
        return words.filter { !$0.isEmpty }
    }

    private mutating func read(note word: String) throws(AssistantRefusal) {
        guard let match = word.wholeMatch(of: #/([^\[\]=]+)(?:\[([^\[\]]*)\])?(?:=.*)?/#),
            let letter = match.1.first, let index = Self.strings.firstIndex(of: letter)
        else {
            throw AssistantRefusal("\(word) isn't a note: start with its string, e B G D A or E")
        }
        let fretText = match.1.dropFirst()
        let isDead = fretText.lowercased() == "x"
        let fret = Int(fretText)
        guard isDead || fret.map({ $0 >= 0 }) == true else {
            throw AssistantRefusal("\(word) has no fret: write a number, or x for a dead note")
        }
        guard !notes.contains(where: { $0.string == index + 1 }) else {
            throw AssistantRefusal("two notes on the \(letter) string in one beat")
        }
        notes.append(Note(string: index + 1, fret: isDead ? nil : fret))
        for name in (match.2 ?? "").split(separator: ",") {
            try add(Self.mark(String(name)), toNoteAt: notes.count - 1)
        }
    }

    static func mark(_ name: String) throws(AssistantRefusal) -> Technique {
        guard let mark = Technique.allCases.first(where: { "\($0)" == name }) else {
            throw AssistantRefusal("there is no mark called \(name)")
        }
        return mark
    }

    /// A mark of the whole beat may stand with a note.
    private mutating func add(_ mark: Technique, toNoteAt index: Int) {
        if Self.isForWholeBeat(mark) {
            marks.insert(mark)
        } else if mark == .dead {
            notes[index].fret = nil
        } else {
            notes[index].marks.insert(mark)
        }
    }

    /// One thing between { and }. A mark of single notes is for all those the beat plays.
    private mutating func read(item: String) throws(AssistantRefusal) {
        if item.isEmpty { return }
        if let hit = GuitarHit(rawValue: item) {
            hits.insert(hit)
        } else if let name = Self.value(of: "chord", in: item) {
            chord = name
        } else if let words = Self.value(of: "text", in: item) {
            text = words
        } else {
            let mark = try Self.mark(item)
            if Self.isForWholeBeat(mark) || notes.isEmpty { marks.insert(mark) }
            for index in notes.indices where !notes[index].isHeld {
                add(mark, toNoteAt: index)
            }
        }
    }

    /// What follows the word: `chord Em7`, `text "slower"`.
    private static func value(of word: String, in item: String) -> String? {
        guard item.hasPrefix(word + " ") || item.hasPrefix(word + "\"") else { return nil }
        let value = String(item.dropFirst(word.count)).trimmed
        guard value.unicodeScalars.count >= 2, value.unicodeScalars.first == "\"",
            value.unicodeScalars.last == "\""
        else { return value }
        var result = String.UnicodeScalarView()
        var isEscaped = false
        for scalar in value.unicodeScalars.dropFirst().dropLast() {
            if isEscaped {
                result.append(scalar == "n" ? "\n" : scalar == "r" ? "\r" : scalar)
                isEscaped = false
            } else if scalar == "\\" {
                isEscaped = true
            } else {
                result.append(scalar)
            }
        }
        return String(result)
    }
}
