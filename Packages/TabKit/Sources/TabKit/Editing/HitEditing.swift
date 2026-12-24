/// The hand hitting the guitar: a wrist thump (S4.1), a knock on the body, a golpe or a nail snare
/// (S8.3). .gp5 has no such marks, so each is stored as a code at the start of the beat's text, in
/// this order; other text on the beat stays after them. Other apps show the codes as text.
public enum GuitarHit: String, CaseIterable, Sendable {
    case thump, knock, golpe, nailSnare

    var code: String {
        switch self {
        case .thump: "(T)"
        case .knock: "(knock)"
        case .golpe: "(golpe)"
        case .nailSnare: "(nail)"
        }
    }

    /// Its name in the app.
    public var title: String {
        switch self {
        case .thump: "Wrist thump"
        case .knock: "Knock"
        case .golpe: "Golpe"
        case .nailSnare: "Nail snare"
        }
    }

    /// Within a sentence: "too long to add a knock to".
    fileprivate var phrase: String { self == .thump ? "a thump" : "a \(title.lowercased())" }

    /// In Edit › Undo.
    fileprivate var editName: String {
        switch self {
        case .thump: "Wrist Thump"
        case .nailSnare: "Nail Snare"
        case .knock, .golpe: title
        }
    }
}

extension Beat {
    /// The hits stored on this beat, and the text beside their codes; nil when there is none.
    private var hitsAndText: (hits: Set<GuitarHit>, text: String?) {
        guard let text else { return ([], nil) }
        var hits: Set<GuitarHit> = []
        var rest = text[...]
        while let hit = GuitarHit.allCases.first(where: {
            !hits.contains($0) && rest.hasPrefix($0.code)
        }) {
            hits.insert(hit)
            rest = rest.dropFirst(hit.code.count)
            if rest.first == " " { rest = rest.dropFirst() }
        }
        if hits.isEmpty { return ([], text) }
        return (hits, rest.isEmpty ? nil : String(rest))
    }

    /// In the order they are stored and drawn, from the strings up.
    public var hits: [GuitarHit] {
        let hits = hitsAndText.hits
        return GuitarHit.allCases.filter(hits.contains)
    }

    public var hasThump: Bool { hits.contains(.thump) }

    var textBesideHits: String? { hitsAndText.text }

    mutating func removeTextBesideHits() {
        let codes = hits.map(\.code)
        text = codes.isEmpty ? nil : codes.joined(separator: " ")
    }

    /// Stores these hits and this text beside them, and nothing else.
    mutating func setText(hits: Set<GuitarHit>, beside words: String?) {
        let parts = GuitarHit.allCases.filter(hits.contains).map(\.code) + [words].compactMap { $0 }
        text = parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// Returns false, and changes nothing, when the text would be too long for the file.
    fileprivate mutating func set(_ hit: GuitarHit, _ isOn: Bool) -> Bool {
        var (hits, rest) = hitsAndText
        guard isOn != hits.contains(hit) else { return true }
        if isOn { hits.insert(hit) } else { hits.remove(hit) }
        var parts = GuitarHit.allCases.filter(hits.contains).map(\.code)
        if let rest, !rest.isEmpty { parts.append(rest) }
        let new = parts.joined(separator: " ")
        // One byte for each character, and one byte holds the length.
        guard !isOn || new.unicodeScalars.count <= Int(UInt8.max) else { return false }
        text = parts.isEmpty ? nil : new
        return true
    }
}

/// Putting hits on beats and taking them off (S4.1, choices 1a 2a 3b; S8.3). There is one of each
/// kind for a moment, whichever voice's beat holds it. Each call is one undo step.
extension NoteEditor {
    struct Moment: Hashable {
        var bar: Int
        var tick: Int

        init(bar: Int, tick: Int) { (self.bar, self.tick) = (bar, tick) }
        init(_ cursor: TabCursor) { self.init(bar: cursor.bar, tick: cursor.tick) }
    }

    /// What either voice's beat at the cursor's moment has.
    public func hits(at cursor: TabCursor) -> [GuitarHit] {
        let found = beats(at: Moment(cursor)).flatMap { beat(at: $0).hits }
        return GuitarHit.allCases.filter(found.contains)
    }

    public func hasThump(at cursor: TabCursor) -> Bool { hits(at: cursor).contains(.thump) }

    public mutating func toggleThump(
        at cursor: TabCursor, in selection: TabSelection? = nil
    ) -> EditOutcome { toggleHit(.thump, at: cursor, in: selection) }

    /// Adds or removes the hit at the cursor; others there stay. With a selection: every selected
    /// beat gets one, or all of them lose it when they all have one.
    public mutating func toggleHit(
        _ hit: GuitarHit, at cursor: TabCursor, in selection: TabSelection? = nil
    ) -> EditOutcome {
        stopTyping()
        if let selection { return toggle(hit, in: selection, at: cursor) }
        let moment = Moment(cursor)
        var changed = song
        var after = cursor
        if beats(at: moment).isEmpty {
            // Nothing starts here: a rest is written for it.
            if case .failure(let message) = Self.locate(cursor, in: song, track: track) {
                return refuse(message, at: cursor)
            }
            switch placing(nil, at: cursor) {
            case .refused(let message): return refuse(message, at: cursor)
            case .placed(let song, let beat):
                changed = song
                after.beat = beat
                let isSet = changed.tracks[track].measures[cursor.bar].voices[cursor.voice]
                    .beats[beat].set(hit, true)
                guard isSet else {
                    return refuse(Self.tooLong("this beat", for: hit), at: cursor)
                }
            }
        } else if !set(
            hit, !hits(at: cursor).contains(hit), at: moment, voice: cursor.voice, in: &changed)
        {
            return refuse(Self.tooLong("this beat", for: hit), at: cursor)
        }
        record(hit.editName, after: changed, cursorBefore: cursor, cursorAfter: after)
        return EditOutcome(song: song, cursor: after, changed: true)
    }

    private mutating func toggle(
        _ hit: GuitarHit, in selection: TabSelection, at cursor: TabCursor
    ) -> EditOutcome {
        guard song.tracks.indices.contains(track) else {
            return refuse("There is nothing to edit here.", at: cursor)
        }
        let selected = CursorMap(song: song, track: track).beats(in: selection)
        let moments = Set(selected.map { Moment(bar: $0.bar, tick: $0.tick) })
        guard !moments.isEmpty else { return refuse("There are no beats selected.", at: cursor) }
        let isOn = !moments.allSatisfy { moment in
            beats(at: moment).contains { beat(at: $0).hits.contains(hit) }
        }
        var changed = song
        for moment in moments.sorted(by: { ($0.bar, $0.tick) < ($1.bar, $1.tick) }) {
            guard set(hit, isOn, at: moment, voice: selection.head.voice, in: &changed) else {
                return refuse(
                    Self.tooLong("a beat in bar \(moment.bar + 1)", for: hit), at: cursor)
            }
        }
        record(
            hit.editName + (moments.count == 1 ? "" : "s"), after: changed, cursorBefore: cursor,
            cursorAfter: cursor)
        return EditOutcome(song: song, cursor: cursor, changed: true)
    }

    private static func tooLong(_ place: String, for hit: GuitarHit) -> String {
        "The text on \(place) is too long to add \(hit.phrase) to."
    }

    /// Off: from both voices. On: on `voice`'s beat, or the other's where it has none, unless
    /// either has one already. Returns false when it can't be stored.
    private func set(
        _ hit: GuitarHit, _ isOn: Bool, at moment: Moment, voice: Int, in song: inout Song
    ) -> Bool {
        var places = beats(at: moment)
        if isOn {
            if places.contains(where: { beat(at: $0).hits.contains(hit) }) { return true }
            places = [places.first { $0.voice == voice } ?? places.first].compactMap { $0 }
        }
        for place in places {
            let isSet = song.tracks[track].measures[place.bar].voices[place.voice]
                .beats[place.beat].set(hit, isOn)
            guard isSet else { return false }
        }
        return true
    }

    /// The beats that start at a moment, at most one in each voice.
    func beats(at moment: Moment) -> [SelectedBeat] {
        guard song.tracks.indices.contains(track),
            song.tracks[track].measures.indices.contains(moment.bar)
        else { return [] }
        let voices = song.tracks[track].measures[moment.bar].voices
        return voices.indices.compactMap { voice in
            var tick = 0
            for (index, beat) in voices[voice].beats.enumerated() where beat.status != 0 {
                if tick == moment.tick {
                    return SelectedBeat(bar: moment.bar, voice: voice, beat: index, tick: tick)
                }
                tick += beat.ticks
            }
            return nil
        }
    }

    func beat(at place: SelectedBeat) -> Beat {
        song.tracks[track].measures[place.bar].voices[place.voice].beats[place.beat]
    }
}
