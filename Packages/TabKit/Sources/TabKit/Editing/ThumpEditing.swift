/// A wrist thump (S4.1): the picking hand's wrist hits the guitar's top. .gp5 has no such mark, so
/// it is stored as "(T)" at the start of the beat's text; other text on the beat stays after it.
extension Beat {
    private static let thumpCode = "(T)"

    public var hasThump: Bool { text?.hasPrefix(Self.thumpCode) == true }

    /// The beat's text without the code; nil when there is none.
    var textBesideThump: String? {
        guard let text, hasThump else { return text }
        let rest = text.dropFirst(Self.thumpCode.count)
        let words = rest.first == " " ? rest.dropFirst() : rest
        return words.isEmpty ? nil : String(words)
    }

    mutating func removeTextBesideThump() {
        text = hasThump ? Self.thumpCode : nil
    }

    /// Returns false, and changes nothing, when the text would be too long for the file.
    fileprivate mutating func setThump(_ isOn: Bool) -> Bool {
        guard isOn != hasThump else { return true }
        guard isOn else {
            text = textBesideThump
            return true
        }
        let new = text.map { $0.isEmpty ? Self.thumpCode : Self.thumpCode + " " + $0 }
        // One byte for each character, and one byte holds the length.
        guard (new ?? "").unicodeScalars.count <= Int(UInt8.max) else { return false }
        text = new ?? Self.thumpCode
        return true
    }
}

/// Putting wrist thumps on beats and taking them off (S4.1, choices 1a 2a 3b). There is one for
/// each moment, whichever voice's beat holds it. Each call is one undo step.
extension NoteEditor {
    struct Moment: Hashable {
        var bar: Int
        var tick: Int

        init(bar: Int, tick: Int) { (self.bar, self.tick) = (bar, tick) }
        init(_ cursor: TabCursor) { self.init(bar: cursor.bar, tick: cursor.tick) }
    }

    /// Whether either voice's beat at the cursor's moment has one.
    public func hasThump(at cursor: TabCursor) -> Bool {
        beats(at: Moment(cursor)).contains { beat(at: $0).hasThump }
    }

    /// Adds or removes the thump at the cursor. With a selection: every selected beat gets one,
    /// or all of them lose it when they all have one.
    public mutating func toggleThump(
        at cursor: TabCursor, in selection: TabSelection? = nil
    ) -> EditOutcome {
        stopTyping()
        if let selection { return toggleThumps(in: selection, at: cursor) }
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
                    .beats[beat].setThump(true)
                guard isSet else { return refuse(Self.tooLong("this beat"), at: cursor) }
            }
        } else if !set(!hasThump(at: cursor), at: moment, voice: cursor.voice, in: &changed) {
            return refuse(Self.tooLong("this beat"), at: cursor)
        }
        record("Wrist Thump", after: changed, cursorBefore: cursor, cursorAfter: after)
        return EditOutcome(song: song, cursor: after, changed: true)
    }

    private mutating func toggleThumps(
        in selection: TabSelection, at cursor: TabCursor
    ) -> EditOutcome {
        guard song.tracks.indices.contains(track) else {
            return refuse("There is nothing to edit here.", at: cursor)
        }
        let selected = CursorMap(song: song, track: track).beats(in: selection)
        let moments = Set(selected.map { Moment(bar: $0.bar, tick: $0.tick) })
        guard !moments.isEmpty else { return refuse("There are no beats selected.", at: cursor) }
        let isOn = !moments.allSatisfy { moment in
            beats(at: moment).contains { beat(at: $0).hasThump }
        }
        var changed = song
        for moment in moments.sorted(by: { ($0.bar, $0.tick) < ($1.bar, $1.tick) }) {
            guard set(isOn, at: moment, voice: selection.head.voice, in: &changed) else {
                return refuse(Self.tooLong("a beat in bar \(moment.bar + 1)"), at: cursor)
            }
        }
        let name = moments.count == 1 ? "Wrist Thump" : "Wrist Thumps"
        record(name, after: changed, cursorBefore: cursor, cursorAfter: cursor)
        return EditOutcome(song: song, cursor: cursor, changed: true)
    }

    private static func tooLong(_ place: String) -> String {
        "The text on \(place) is too long to add a thump to."
    }

    /// Off: from both voices. On: on `voice`'s beat, or the other's where it has none, unless
    /// either has one already. Returns false when it can't be stored.
    private func set(_ isOn: Bool, at moment: Moment, voice: Int, in song: inout Song) -> Bool {
        var places = beats(at: moment)
        if isOn {
            if places.contains(where: { beat(at: $0).hasThump }) { return true }
            places = [places.first { $0.voice == voice } ?? places.first].compactMap { $0 }
        }
        for place in places {
            let isSet = song.tracks[track].measures[place.bar].voices[place.voice]
                .beats[place.beat].setThump(isOn)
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
