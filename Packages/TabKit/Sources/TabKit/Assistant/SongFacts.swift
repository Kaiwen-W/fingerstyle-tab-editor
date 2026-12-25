/// What the app can say for certain about the harmony, to go with each question (S9.6): the key,
/// each named chord's place in it, and the bass line. Models on this Mac get these wrong by
/// themselves (plans/ai-assistant/plan.md, §4). Without chord names it gives no chords.
enum SongFacts {
    /// Of a section longer than this, only the bars near the cursor.
    private static let mostBars = 16

    static func text(
        for place: AssistantConversation.Place, in song: Song, track index: Int
    ) -> String {
        guard BarText.isGuitar(index, in: song) else { return "" }
        let staff = StaffNotes(song: song, track: index)
        guard let bars = bars(of: place, in: song, count: staff.bars.count) else { return "" }
        let keys = Array(staff.keys[bars])
        var lines = [keyLine(keys, first: bars.lowerBound, capo: Int(song.tracks[index].capo))]
        if place == .wholeSong { return lines[0] }
        let named = chords(in: song.tracks[index], count: staff.bars.count)
        let here = named.filter { bars.contains($0.bar) }
        let before = named.last { $0.bar < bars.lowerBound }
        guard !here.isEmpty else {
            lines.append("No chord names are written here.")
            let notes = bars.compactMap { lowest(at: 0, in: staff.bars[$0]) }
            if !notes.isEmpty {
                lines.append(
                    "Lowest note at the start of each bar: "
                        + notes.map(\.bassName).joined(separator: " ") + ".")
            }
            return lines.joined(separator: "\n")
        }

        // The chord that is still sounding when these bars begin.
        let starts = here.first.map { $0.bar == bars.lowerBound && $0.tick == 0 } == true
        let held = starts ? nil : before
        lines.append(
            chordLine(
                here, held: held, next: named.first { $0.bar > bars.upperBound }, bars: bars,
                keys: staff.keys))
        var bass: [WrittenPitch] = []
        for chord in (held == nil ? [] : [Named(bar: bars.lowerBound, tick: 0, name: "")]) + here {
            guard let note = lowest(at: chord.tick, in: staff.bars[chord.bar]) else { continue }
            if bass.last?.isSameNote(as: note) != true { bass.append(note) }
        }
        if !bass.isEmpty {
            lines.append(
                "Bass line: " + bass.map(\.bassName).joined(separator: " ")
                    + direction(of: bass, in: keys) + ".")
        }
        return lines.joined(separator: "\n")
    }

    /// The bars a question is about, 0-based; the cursor means its section.
    private static func bars(
        of place: AssistantConversation.Place, in song: Song, count: Int
    ) -> ClosedRange<Int>? {
        guard count > 0 else { return nil }
        switch place {
        case .wholeSong: return 0...(count - 1)
        case .selection(let bars): return bars.clamped(within: 0...(count - 1))
        case .cursor(let bar):
            guard (0..<count).contains(bar) else { return nil }
            let starts = song.measureHeaders.prefix(count).indices.filter {
                song.measureHeaders[$0].marker != nil
            }
            let first = starts.last { $0 <= bar } ?? 0
            let last = (starts.first { $0 > bar } ?? count) - 1
            guard last - first >= mostBars else { return first...last }
            return max(first, bar - mostBars / 2 + 1)...min(last, bar + mostBars / 2)
        }
    }

    // MARK: Lines

    private static func keyLine(_ keys: [StaffKey], first: Int, capo: Int) -> String {
        func names(_ name: (StaffKey) -> String) -> String {
            keys.enumerated().compactMap { position, key in
                if position == 0 { return name(key) }
                return key == keys[position - 1]
                    ? nil : "from bar \(first + position + 1) \(name(key))"
            }.joined(separator: ", ")
        }
        let shapes = "Key of the shapes, according to the file: \(names(\.words)). "
        guard capo > 0 else { return shapes + "No capo, so it sounds in that key." }
        return shapes + "Capo \(capo), so it really sounds in "
            + names { $0.raised(by: capo).words } + "."
    }

    private static func chordLine(
        _ chords: [Named], held: Named?, next: Named?, bars: ClosedRange<Int>, keys: [StaffKey]
    ) -> String {
        func described(_ chord: Named, in key: StaffKey) -> String {
            chord.name + (role(of: chord.name, in: key).map { " (\($0))" } ?? "")
        }
        var parts: [String] = []
        for bar in bars {
            let names = chords.filter { $0.bar == bar }.map { described($0, in: keys[bar]) }
            var words = names.joined(separator: ", ")
            if let held, bar == bars.lowerBound {
                let old = described(held, in: keys[bar]) + ", still from bar \(held.bar + 1)"
                words = names.isEmpty ? old : old + ", then " + words
            }
            if !words.isEmpty { parts.append("bar \(bar + 1) " + words) }
        }
        let isOneKey = bars.allSatisfy { keys[$0] == keys[bars.lowerBound] }
        let place = isOneKey ? keys[bars.lowerBound].words : "the key"
        let after = next.map {
            " Next, bar \($0.bar + 1): \(described($0, in: keys[$0.bar]))."
        }
        return "Chords, with their place in \(place): " + parts.joined(separator: "; ") + "."
            + (after ?? "")
    }

    /// A walk down the scale may jump an octave where the guitar runs out of low notes. Any other
    /// line that turns says so outright, as Qwen4 calls every bass line a walk down.
    private static func direction(of bass: [WrittenPitch], in keys: [StaffKey]) -> String {
        guard bass.count > 2 else { return "" }
        let pairs = zip(bass, bass.dropFirst())
        if let key = keys.first, keys.allSatisfy({ $0 == key }),
            bass.allSatisfy({ $0.alteration == key.alteration(ofLetter: $0.letter) })
        {
            switch Set(pairs.map { ($1.letter - $0.letter + 7) % 7 }) {
            case [6]: return ", down the scale one step at a time"
            case [1]: return ", up the scale one step at a time"
            default: break
            }
        }
        let moves = pairs.map { ($1.octave - $0.octave) * 7 + $1.letter - $0.letter }
        let turns = moves.contains { $0 > 0 } && moves.contains { $0 < 0 }
        return turns ? ", going up and down" : ""
    }

    // MARK: Reading the song

    private struct Named {
        var bar: Int
        var tick: Int
        var name: String
    }

    /// Every chord name in the order of the page. Both voices can name the same one.
    private static func chords(in track: Track, count: Int) -> [Named] {
        track.measures.prefix(count).enumerated().flatMap { bar, measure in
            var found: [Named] = []
            for voice in measure.voices {
                var tick = 0
                for beat in voice.beats where beat.status != 0 {
                    if let name = beat.chordName, !found.contains(where: { $0.tick == tick }) {
                        found.append(Named(bar: bar, tick: tick, name: name))
                    }
                    tick += beat.ticks
                }
            }
            return found.sorted { $0.tick < $1.tick }
        }
    }

    /// The lowest note heard at this moment, held ones included; if there is none, of the next
    /// notes in the bar.
    private static func lowest(at tick: Int, in beats: [StaffNotes.Beat]) -> WrittenPitch? {
        var sounding: [StaffNotes.Note] = []
        for voice in Set(beats.map(\.voice)) {
            // The voice's beat at that moment: the last that has begun.
            sounding += beats.last { $0.voice == voice && $0.tick <= tick }?.notes ?? []
        }
        sounding.removeAll(where: \.isDead)
        if sounding.isEmpty {
            let later = beats.filter { beat in
                beat.tick > tick && beat.notes.contains { !$0.isDead }
            }
            let next = later.map(\.tick).min()
            sounding = later.filter { $0.tick == next }.flatMap(\.notes).filter { !$0.isDead }
        }
        return sounding.map(\.pitch).min { $0.midi < $1.midi }
    }

    // MARK: Roles

    /// "iii with F# in the bass", "iv, borrowed from G minor: its E flat is not in G major". nil
    /// for what isn't a chord name.
    static func role(of name: String, in key: StaffKey) -> String? {
        guard let chord = ChordNotes(name) else { return nil }
        let interval = (chord.root.pitchClass - key.tonic.pitchClass + 12) % 12
        var role = (key.isMinor ? minorDegrees : majorDegrees)[interval]
        if chord.isMinorLike { role = role.lowercased() }
        if chord.isDiminished { role += "°" }
        if chord.isAugmented { role += "+" }
        if let bass = chord.bass { role += " with \(bass.plainName) in the bass" }

        let outside = chord.notes.filter { !key.has($0) }
        guard !outside.isEmpty else { return role }
        let list = outside.map(\.words)
        let names =
            list.count == 1
            ? list[0] : list.dropLast().joined(separator: ", ") + " and " + (list.last ?? "")
        let isNot = "its \(names) \(list.count == 1 ? "is" : "are") not in \(key.words)"
        // A minor key's own dominant.
        let raised = (key.tonic.pitchClass + 11) % 12
        if key.isMinor, outside.count == 1, outside[0].pitchClass == raised,
            [7, 11].contains(interval)
        {
            return role + ", with the raised 7th of \(key.words): \(names)"
        }
        let third = chord.triad.count > 1 ? chord.triad[1] : chord.root
        let target = (chord.root.pitchClass + 5) % 12
        let isDominant =
            chord.isMajorTriad && !key.has(third) && target != key.tonic.pitchClass
            && !chord.hasMajorSeventh
        let goal = key.triadName(on: target)
        if isDominant, chord.hasMinorSeventh, let goal {
            return role + ", the dominant of \(goal): \(isNot)"
        }
        let parallel = key.parallel
        if outside.allSatisfy({ parallel.has($0) }), chord.triad.allSatisfy({ parallel.has($0) }) {
            return role + ", borrowed from \(parallel.words): \(isNot)"
        }
        if isDominant, let goal { return role + ", the dominant of \(goal): \(isNot)" }
        return role + ": \(isNot)"
    }

    private static let majorDegrees = [
        "I", "bII", "II", "bIII", "III", "IV", "#IV", "V", "bVI", "VI", "bVII", "VII",
    ]
    private static let minorDegrees = [
        "I", "bII", "II", "III", "#III", "IV", "#IV", "V", "VI", "#VI", "VII", "VII",
    ]
}

/// A note without its octave: a letter and what is done to it.
private struct NoteName: Equatable {
    /// 0 = C … 6 = B.
    var letter: Int
    /// 1 sharp, -1 flat; more for double signs.
    var alteration: Int

    private static let letters = ["C", "D", "E", "F", "G", "A", "B"]

    var pitchClass: Int { (WrittenPitch.semitones[letter] + alteration + 24) % 12 }

    /// "F#".
    var plainName: String {
        Self.letters[letter]
            + String(repeating: alteration < 0 ? "b" : "#", count: abs(alteration))
    }

    /// "F sharp".
    var words: String {
        let sign = alteration < 0 ? " flat" : " sharp"
        return switch abs(alteration) {
        case 0: Self.letters[letter]
        case 1: Self.letters[letter] + sign
        default: Self.letters[letter] + " double" + sign
        }
    }

    /// Up by a number of letters and of semitones.
    func up(_ letters: Int, _ semitones: Int) -> NoteName {
        let new = (letter + letters) % 7
        let wanted = (pitchClass + semitones) % 12
        var alteration = (wanted - WrittenPitch.semitones[new] + 12) % 12
        if alteration > 6 { alteration -= 12 }
        return NoteName(letter: new, alteration: alteration)
    }
}

/// The notes a chord's name asks for.
private struct ChordNotes {
    let root: NoteName
    let bass: NoteName?
    /// Root, third (or what stands for it) and fifth.
    private(set) var triad: [NoteName] = []
    /// Those, the sevenths, ninths and so on, and the bass; each note once.
    private(set) var notes: [NoteName] = []
    private(set) var isMinorLike = false
    private(set) var isDiminished = false
    private(set) var isAugmented = false
    private(set) var isMajorTriad = false
    private(set) var hasMinorSeventh = false
    private(set) var hasMajorSeventh = false

    init?(_ name: String) {
        guard ChordName.isChordName(name), let root = Self.note(name) else { return nil }
        self.root = root
        var kind = String(name.dropFirst(root.alteration == 0 ? 1 : 2))
        // What follows "/" is the bass, but in 6/9.
        if let slash = kind.lastIndex(of: "/"),
            let bass = Self.note(kind[kind.index(after: slash)...])
        {
            self.bass = bass
            kind = String(kind[..<slash])
        } else {
            bass = nil
        }
        read(kind)
    }

    private static func note(_ text: some StringProtocol) -> NoteName? {
        guard let letter = text.first.flatMap({ Array("CDEFGAB").firstIndex(of: $0) }) else {
            return nil
        }
        let sign = text.dropFirst().first
        return NoteName(letter: letter, alteration: sign == "#" ? 1 : sign == "b" ? -1 : 0)
    }

    private mutating func read(_ kind: String) {
        var rest = Substring(kind)
        func has(_ word: String) -> Bool { kind.contains(word) }
        let isMajorWord = has("maj") || has("M")
        let isMinor =
            (rest.hasPrefix("m") && !rest.hasPrefix("maj")) || rest.hasPrefix("-")
        isDiminished = has("dim") || has("°") || has("ø") || (isMinor && has("b5"))
        isAugmented = has("aug") || has("+")
        isMinorLike = isMinor || isDiminished

        // The numbers, each with its sign and what "add", "sus" or "no" says of it.
        var degrees: [Int: Int] = [:]  // letters above the root: semitones
        let natural = [2: 2, 3: 4, 4: 5, 5: 7, 6: 9, 7: 10, 9: 14, 11: 17, 13: 21]
        var word = ""
        var sign = 0
        var suspended: Set<Int> = []
        var missing: Set<Int> = []
        var highest = 0
        while let next = rest.first {
            if let number = [11, 13, 2, 3, 4, 5, 6, 7, 9].first(where: { rest.hasPrefix("\($0)") })
            {
                rest = rest.dropFirst("\(number)".count)
                if word == "sus" {
                    suspended.insert(number)
                } else if word == "no" || word == "omit" {
                    missing.insert(number)
                } else if let size = natural[number] {
                    if number == 7 {
                        degrees[6] = isMajorWord ? 11 : has("dim") || has("°") ? 9 : 10
                    } else {
                        degrees[(number - 1) % 7] = (size + sign) % 12
                        if number >= 9, sign == 0, word != "add", degrees[5] == nil || number > 9 {
                            highest = max(highest, number)
                        }
                    }
                }
                sign = 0
                continue
            }
            if next == "b" || next == "#" {
                sign = next == "b" ? -1 : 1
                rest = rest.dropFirst()
            } else if let found = ["sus", "add", "no", "omit"].first(where: { rest.hasPrefix($0) })
            {
                word = found
                rest = rest.dropFirst(found.count)
                if found == "sus", rest.first?.isNumber != true { suspended.insert(4) }
            } else {
                if next == ")" || next == "," { word = "" }
                rest = rest.dropFirst()
            }
        }
        // A 9th, 11th or 13th has the 7th under it, and those above the 9th have that.
        if highest >= 9, degrees[6] == nil { degrees[6] = isMajorWord ? 11 : 10 }
        if highest >= 11, degrees[1] == nil { degrees[1] = 2 }
        if has("ø"), degrees[6] == nil { degrees[6] = 10 }

        let isPower = kind.hasPrefix("5")
        if !suspended.isEmpty {
            for number in suspended { degrees[number - 1] = number == 2 ? 2 : 5 }
        } else if !isPower, !missing.contains(3) {
            degrees[2] = isMinorLike ? 3 : 4
        }
        if degrees[4] == nil, !missing.contains(5) {
            degrees[4] = isDiminished ? 6 : isAugmented ? 8 : 7
        }
        hasMinorSeventh = degrees[6] == 10
        hasMajorSeventh = degrees[6] == 11
        isMajorTriad = degrees[2] == 4 && degrees[4] == 7
        let all = degrees.sorted { $0.key < $1.key }.map { root.up($0.key, $0.value) }
        triad = [root] + [2, 4].compactMap { step in degrees[step].map { root.up(step, $0) } }
        notes = triad
        for note in all + [bass].compactMap(\.self)
        where !notes.contains(where: { $0.pitchClass == note.pitchClass }) {
            notes.append(note)
        }
    }
}

extension StaffKey {
    fileprivate var tonic: NoteName {
        // Seven letters in fifths from F; C has no sharps.
        let fifths = sharps + (isMinor ? 3 : 0)
        let letter = ((fifths * 4) % 7 + 7) % 7
        return NoteName(
            letter: letter, alteration: Int((Double(fifths + 1) / 7).rounded(.down)))
    }

    /// "A flat major".
    fileprivate var words: String { "\(tonic.words) \(isMinor ? "minor" : "major")" }

    fileprivate func has(_ note: NoteName) -> Bool {
        (0..<7).contains {
            NoteName(letter: $0, alteration: alteration(ofLetter: $0)).pitchClass
                == note.pitchClass
        }
    }

    /// The minor or major key on the same keynote.
    fileprivate var parallel: StaffKey {
        StaffKey(sharps: sharps + (isMinor ? 3 : -3), isMinor: !isMinor)
    }

    /// With the fewest signs.
    fileprivate func raised(by semitones: Int) -> StaffKey {
        var sharps = (sharps + semitones * 7) % 12
        if sharps > 6 { sharps -= 12 }
        if sharps < -5 { sharps += 12 }
        return StaffKey(sharps: sharps, isMinor: isMinor)
    }

    /// The key's own chord on a note of its scale, if that is major or minor: "Am".
    fileprivate func triadName(on pitchClass: Int) -> String? {
        let scale = (0..<7).map { step in
            let letter = (tonic.letter + step) % 7
            return NoteName(letter: letter, alteration: alteration(ofLetter: letter))
        }
        guard let place = scale.firstIndex(where: { $0.pitchClass == pitchClass }) else {
            return nil
        }
        let root = scale[place]
        let third = (scale[(place + 2) % 7].pitchClass - root.pitchClass + 12) % 12
        let fifth = (scale[(place + 4) % 7].pitchClass - root.pitchClass + 12) % 12
        guard fifth == 7 else { return nil }
        return root.plainName + (third == 3 ? "m" : "")
    }
}

extension WrittenPitch {
    fileprivate var midi: Int { 12 * (octave + 1) + Self.semitones[letter] + alteration }

    fileprivate func isSameNote(as other: WrittenPitch) -> Bool {
        letter == other.letter && alteration == other.alteration
    }

    fileprivate var bassName: String {
        NoteName(letter: letter, alteration: alteration).plainName
    }
}

extension ClosedRange<Int> {
    /// nil when no part of it is within `limits`.
    fileprivate func clamped(within limits: ClosedRange<Int>) -> ClosedRange<Int>? {
        overlaps(limits) ? clamped(to: limits) : nil
    }
}
