import Foundation

/// The list in words (S9.3): one line for what belongs together, and the full details of a
/// change that stands alone.
extension SongChanges {
    /// Changes of the same group share a line.
    enum Group: Hashable {
        case note(NoteChange.Kind)
        /// "accent", "added".
        case noteMark(String, String)
        case louder, softer
        case hit(GuitarHit, String)
        case chord(String)
        case text(String)
        case beatMark(Technique, String)
        case word(String)
        case other(String)
    }

    struct Item {
        var group: Group
        /// 0-based, in the new song.
        var bar: Int
        /// "2.5"; nil: the whole bar.
        var place: String?
        var text: String
        var note: SoundingNote?
        /// How much longer or shorter, in beats.
        var amount = 0.0
        /// A chord's name, for a short list of them.
        var name: String?

        var sentence: String {
            "Bar \(bar + 1)" + (place.map { ", beat \($0)" } ?? "") + ": \(text)"
        }
    }

    struct Lines {
        private var order: [Group] = []
        private var items: [Group: [Item]] = [:]

        mutating func add(_ item: Item) {
            if items[item.group] == nil { order.append(item.group) }
            items[item.group, default: []].append(item)
        }

        var sentences: [String] {
            order.compactMap { group in
                guard let all = items[group], let first = all.first else { return nil }
                if all.count == 1 { return first.sentence }
                return "\(SongChanges.barList(all.map(\.bar))): \(Self.together(group, all))"
            }
        }

        private static func together(_ group: Group, _ items: [Item]) -> String {
            let count = items.count
            let notes = SongChanges.count(items.compactMap(\.note))
            switch group {
            case .note(.added): return "\(notes) added"
            case .note(.removed): return "\(notes) removed"
            case .note(.moved): return "\(notes) moved"
            case .note(.fret): return "\(notes) have another fret"
            case .note(.longer): return "\(notes) ring longer, by up to \(most(items))"
            case .note(.shorter): return "\(notes) are shorter, by up to \(most(items))"
            case .note(.fingering): return "fingering changed on \(notes)"
            case .note(.marks), .note(.loudness): return "\(notes) changed"
            case .noteMark(let name, let verb):
                return "\(name) \(verb) \(SongChanges.preposition(verb)) \(notes)"
            case .louder: return "\(notes) are louder"
            case .softer: return "\(notes) are softer"
            case .hit(let hit, let verb):
                return "\(count) \(hit.title.lowercased())s \(verb)" + places(items)
            case .chord(let verb):
                let names = items.compactMap(\.name)
                let list = names.count <= 4 ? ": " + names.joined(separator: ", ") : ""
                return "\(count) chord names \(verb)\(list)"
            case .text(let verb): return "\(count) texts \(verb)"
            case .beatMark(let mark, let verb):
                return "\(mark.title.lowercased()) \(verb) "
                    + "\(SongChanges.preposition(verb)) \(count) beats"
            case .word(let verb): return "\(count) words of the lyrics \(verb)"
            case .other(let text): return text
            }
        }

        /// ", on beats 2 and 4"; nothing when they are all over the place.
        private static func places(_ items: [Item]) -> String {
            let places = Set(items.compactMap(\.place)).sorted {
                (Double($0) ?? 0) < (Double($1) ?? 0)
            }
            guard let last = places.last, places.count <= 3 else { return "" }
            guard places.count > 1 else { return ", on beat \(last)" }
            return ", on beats \(places.dropLast().joined(separator: ", ")) and \(last)"
        }

        private static func most(_ items: [Item]) -> String {
            let most = items.map(\.amount).max() ?? 0
            return "\(SongChanges.number(most)) \(most > 1 ? "beats" : "beat")"
        }
    }

    // MARK: Bars, numbers and lengths

    /// "Bars 2–6", "Bars 3, 9", "45 bars from 1 to 89", from indexes.
    static func barList(_ bars: [Int]) -> String {
        let all = Set(bars).sorted()
        guard let first = all.first, let last = all.last else { return "" }
        let runs = all.count { !all.contains($0 - 1) }
        guard runs <= 6 else { return "\(all.count) bars from \(first + 1) to \(last + 1)" }
        return (all.count == 1 ? "Bar " : "Bars ") + AssistantTools.ranges(all)
    }

    /// "2½", "⅓", "0.14".
    static func number(_ value: Double) -> String {
        let fractions: [(Double, String)] = [
            (0, ""), (0.125, "⅛"), (0.25, "¼"), (1.0 / 3, "⅓"), (0.375, "⅜"), (0.5, "½"),
            (0.625, "⅝"), (2.0 / 3, "⅔"), (0.75, "¾"), (0.875, "⅞"),
        ]
        let whole = (value + 1e-6).rounded(.down)
        guard let sign = fractions.first(where: { abs(value - whole - $0.0) < 1e-5 })?.1 else {
            return "\((value * 100).rounded() / 100)"
        }
        return (whole > 0 || sign.isEmpty ? "\(Int(whole))" : "") + sign
    }

    /// "crotchet", "dotted minim", "2½ crotchets".
    static func lengthName(_ crotchets: Double) -> String {
        let kinds: [(part: Double, name: String)] = [
            (1, ""), (1.5, "dotted "), (2.0 / 3, "triplet "),
        ]
        for (part, kind) in kinds {
            for (duration, name) in NoteLength.all {
                let length = 4 / Double(1 << (Int(duration) + 2)) * part
                // Three notes in the time of two semibreves are more easily counted.
                guard abs(length - crotchets) < 1e-6, part > 1 || length < 2 || part == 1 else {
                    continue
                }
                return kind + name.lowercased()
            }
        }
        return "\(number(crotchets)) \(crotchets == 1 ? "crotchet" : "crotchets")"
    }

    /// "13 bass notes", "4 melody notes".
    fileprivate static func count(_ notes: [SoundingNote]) -> String {
        let kind =
            notes.allSatisfy { $0.voice == 0 }
            ? "melody " : notes.allSatisfy { $0.voice == 1 && $0.string >= 4 } ? "bass " : ""
        return "\(notes.count) \(kind)\(notes.count == 1 ? "note" : "notes")"
    }

    fileprivate static func preposition(_ verb: String) -> String {
        verb == "added" ? "to" : verb == "removed" ? "from" : "on"
    }

    // MARK: Beats

    static func item(
        _ kind: BeatChange.Kind, named name: String?, bar: Int, place: String
    ) -> Item {
        func item(_ group: Group, _ text: String, _ name: String? = nil) -> Item {
            Item(group: group, bar: bar, place: place, text: text, name: name)
        }
        func replaced(
            _ from: String?, _ to: String?, _ what: String, quotes: Bool,
            _ group: (String) -> Group
        ) -> Item {
            let names = [from, to].map { $0.map { quotes ? "“\($0)”" : $0 } }
            if let was = names[0], let now = names[1] {
                return item(group("changed"), "\(what) \(was) → \(now)", "\(was) → \(now)")
            }
            let verb = from == nil ? "added" : "removed"
            let name = names.compactMap { $0 }.first ?? ""
            return item(group(verb), "\(what) \(name) \(verb)", name)
        }
        switch kind {
        case .hit(let hit, let isAdded):
            let verb = isAdded ? "added" : "removed"
            return item(.hit(hit, verb), "\(hit.title.lowercased()) \(verb)")
        case .chord(let from, let to):
            return replaced(from, to, "chord name", quotes: false) { .chord($0) }
        case .text(let from, let to): return replaced(from, to, "text", quotes: true) { .text($0) }
        case .word(let from, let to): return replaced(from, to, "word", quotes: true) { .word($0) }
        case .mark(let mark, let isAdded):
            let verb = isAdded ? "added" : "removed"
            return item(.beatMark(mark, verb), "\(mark.title.lowercased()) \(verb)")
        case .other:
            guard let name else {
                let text = "written differently"
                return Item(group: .other(text), bar: bar, text: text)
            }
            return item(.other(name), name)
        }
    }
}

/// One note's change in words.
struct NoteWording {
    private(set) var change: SongChanges.NoteChange
    private(set) var items: [SongChanges.Item] = []
    private let bar: Int
    private let place: String

    /// `bar`: its index in the new song.
    init(
        _ before: SongChanges.SoundingNote?, _ after: SongChanges.SoundingNote?, bar: Int,
        old: SongChanges.Reading, new: SongChanges.Reading
    ) {
        change = .init(kinds: [], before: before, after: after, text: "")
        self.bar = bar
        place =
            before.map { old.place($0.start, inBar: $0.bar) }
            ?? after.map { new.place($0.start, inBar: $0.bar) } ?? "1"
        if let before, let after {
            compare(before, after, in: new)
        } else if let after {
            let length = SongChanges.lengthName(after.length)
            add(.added, .note(.added), "\(Self.name(after)) added (\(length))")
        } else if let before {
            add(.removed, .note(.removed), "\(Self.name(before)) removed")
        }
        change.text =
            "Bar \(bar + 1), beat \(place): " + items.map(\.text).joined(separator: "; ")
    }

    private mutating func add(
        _ kind: SongChanges.NoteChange.Kind, _ group: SongChanges.Group, _ text: String,
        amount: Double = 0
    ) {
        if !change.kinds.contains(kind) { change.kinds.append(kind) }
        items.append(
            .init(
                group: group, bar: bar, place: place, text: text,
                note: change.after ?? change.before, amount: amount))
    }

    /// "fret 5 on the e string".
    private static func name(_ note: SongChanges.SoundingNote) -> String {
        "fret \(note.fret) on \(string(note.string))"
    }

    private static func string(_ string: Int) -> String {
        WrittenBeat.strings.indices.contains(string - 1)
            ? "the \(WrittenBeat.name(string)) string" : "string \(string)"
    }

    private mutating func compare(
        _ before: SongChanges.SoundingNote, _ after: SongChanges.SoundingNote,
        in new: SongChanges.Reading
    ) {
        let name = Self.name(after)
        let places = [
            before.string != after.string ? Self.name(after) : nil,
            before.start != after.start ? "beat \(new.place(after.start, inBar: after.bar))" : nil,
            before.voice != after.voice ? "the \(BarText.voices[after.voice])" : nil,
        ].compactMap { $0 }
        if !places.isEmpty {
            add(
                .moved, .note(.moved),
                "\(Self.name(before)) moved to \(places.joined(separator: ", "))")
        } else if before.fret != after.fret {
            add(
                .fret, .note(.fret),
                "fret \(before.fret) → \(after.fret) on \(Self.string(after.string))")
        }
        if before.units != after.units {
            let isLonger = after.units > before.units
            let signature = new.song.timeSignature(ofBar: after.bar)
            let lengths = [before, after].map { SongChanges.lengthName($0.length) }
            add(
                isLonger ? .longer : .shorter, .note(isLonger ? .longer : .shorter),
                "\(name) \(isLonger ? "rings longer" : "is shorter"): \(lengths[0]) → \(lengths[1])",
                amount: abs(after.length - before.length) * 960 / Double(signature.beatTicks))
        }
        for (mark, verb) in marks(before, after) {
            add(
                .marks, .noteMark(mark, verb),
                "\(mark) \(verb) \(SongChanges.preposition(verb)) \(name)")
        }
        if before.level != after.level {
            let isLouder = after.level.rawValue > before.level.rawValue
            add(
                .loudness, isLouder ? .louder : .softer,
                "\(name) is \(isLouder ? "louder" : "softer"): "
                    + "\(before.level.label) → \(after.level.label)")
        }
        compareFingers(before, after, name)
    }

    private func marks(
        _ before: SongChanges.SoundingNote, _ after: SongChanges.SoundingNote
    ) -> [(name: String, verb: String)] {
        let changed = before.marks.symmetricDifference(after.marks)
        var found = Technique.allCases.filter(changed.contains).map { mark in
            (Self.name(mark), after.marks.contains(mark) ? "added" : "removed")
        }
        // The same mark in another size, or one that isn't among the techniques.
        let (old, new) = (before.details, after.details)
        let details: [(String, String?, Set<Technique>)] = [
            ("bend", SongChanges.verb(old.bends, new.bends), [.bend, .bendRelease]),
            ("grace note", SongChanges.verb(old.graces, new.graces), [.grace]),
            (
                "harmonic", SongChanges.verb(old.harmonics, new.harmonics),
                [.naturalHarmonic, .artificialHarmonic, .tappedHarmonic]
            ),
            ("trill", SongChanges.verb(old.trills, new.trills), []),
            ("tremolo picking", SongChanges.verb(old.tremolos, new.tremolos), []),
            ("played length", old.playedLength == new.playedLength ? nil : "changed", []),
        ]
        for (name, verb, techniques) in details where changed.isDisjoint(with: techniques) {
            if let verb { found.append((name, verb)) }
        }
        return found
    }

    private static func name(_ mark: Technique) -> String {
        switch mark {
        case .dead: "dead-note mark"
        case .ghost: "ghost-note mark"
        default: mark.title.lowercased()
        }
    }

    private mutating func compareFingers(
        _ before: SongChanges.SoundingNote, _ after: SongChanges.SoundingNote, _ name: String
    ) {
        for hand in Technique.Hand.allCases {
            let labels = [before, after].map { $0.fingers[hand]?.label }
            guard labels[0] != labels[1] else { continue }
            let finger = hand == .left ? "fretting finger" : "picking finger"
            let text =
                if let was = labels[0], let now = labels[1] {
                    "\(finger) \(was) → \(now) on \(name)"
                } else if let now = labels[1] {
                    "\(finger) \(now) added to \(name)"
                } else {
                    "\(finger) \(labels[0] ?? "") removed from \(name)"
                }
            // Both hands of one note count once.
            if let last = items.indices.last, items[last].group == .note(.fingering) {
                items[last].text += ", " + text
            } else {
                add(.fingering, .note(.fingering), text)
            }
        }
    }
}
