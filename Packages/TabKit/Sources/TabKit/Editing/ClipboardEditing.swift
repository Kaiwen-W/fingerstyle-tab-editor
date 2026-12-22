/// What ⌘C keeps (S3.9). It stands on its own: every note that was held on from an earlier one that
/// didn't come along is played, and gaps are rests, so its beats follow each other.
public struct TabClip: Equatable, Sendable {
    struct Bar: Equatable, Sendable {
        var voices: [Voice]
        var signature: TimeSignature
    }

    enum Content: Equatable, Sendable {
        /// From one voice; they go into the cursor's.
        case beats([Beat])
        case bars([Bar])
        /// The notes on some strings, by voice. From whole bars they go back into both voices.
        case notes([Int: [Beat]], bothVoices: Bool)
    }

    var content: Content
    /// The open strings' pitches, highest first: harmonics are stored by what sounds.
    var openPitches: [Int]
}

/// Copying, cutting, deleting and pasting a selection (S3.9). Every edit is one undo step.
extension NoteEditor {
    private struct Refusal: Error {
        var message: String
    }

    private static let nothingSelected =
        "Nothing is selected. Hold ⇧ and press an arrow, or press ⌘B for the bar."

    private var stringCount: Int { song.tracks[track].openStrings.count }
    private var openPitches: [Int] { song.tracks[track].openStrings.reversed().map(Int.init) }

    // MARK: Copy

    public func copy(_ selection: TabSelection?) -> (clip: TabClip?, message: String) {
        guard let selection else { return (nil, Self.nothingSelected) }
        guard song.tracks.indices.contains(track) else { return (nil, "There is nothing to copy.") }
        let map = CursorMap(song: song, track: track)
        let selected = map.beats(in: selection)
        let content: TabClip.Content
        let what: String
        if let strings = selection.strings(of: stringCount) {
            let voices = Dictionary(grouping: selected, by: \.voice).mapValues {
                contiguous($0, strings: strings, fromBarStart: selection.isWholeBars)
            }
            guard voices.values.contains(where: { $0.contains { !$0.notes.isEmpty } }) else {
                return (nil, "There are no notes on these strings here.")
            }
            content = .notes(voices, bothVoices: selection.isWholeBars)
            what = "the notes on the \(map.stringWords(strings))"
        } else if selection.isWholeBars {
            content = .bars(bars(selection.bars))
            what = CursorMap.barWords(selection.bars).lowercased()
        } else {
            guard !selected.isEmpty else {
                return (nil, "This voice has nothing here to copy.")
            }
            content = .beats(contiguous(selected, strings: nil, fromBarStart: false))
            what = CursorMap.beatWords(selected.count)
        }
        return (TabClip(content: content, openPitches: openPitches), "Copied \(what).")
    }

    /// Turns stored beats into ones that stand on their own.
    private struct Detacher {
        let strings: ClosedRange<Int>?
        /// The strings that have had a note, so a held one can go on from it.
        var struck: Set<Int> = []

        mutating func detach(_ beat: Beat, frets: [Int]) -> Beat {
            var new = beat
            // Tempo and sound changes belong to their moment of the song.
            new.mixTableChange = nil
            new.unusedStringBits = 0
            new.notes = zip(beat.notes, frets).compactMap { note, fret in
                guard strings?.contains(note.string) != false else { return nil }
                var note = note
                if note.value?.isTie == true, !struck.contains(note.string) {
                    note.value = NoteValue(kind: 1, fret: Int8(fret))
                }
                struck.insert(note.string)
                return note
            }
            if strings != nil {
                (new.chord, new.text, new.effects) = (nil, nil, nil)
                new.word = CarriedWord()
                if new.notes.isEmpty { new.status = 2 }
            }
            return new
        }
    }

    private func contiguous(
        _ selected: [SelectedBeat], strings: ClosedRange<Int>?, fromBarStart: Bool
    ) -> [Beat] {
        guard let first = selected.first else { return [] }
        let measures = song.tracks[track].measures
        let frets = song.tracks[track].resolvedFrets()
        var detacher = Detacher(strings: strings)
        var beats: [Beat] = []
        var place = (bar: first.bar, tick: fromBarStart ? 0 : first.tick)
        for item in selected {
            // Rests where the voice has nothing until here.
            while place.bar < item.bar {
                let signature = song.timeSignature(ofBar: place.bar)
                beats += Beat.rests(from: place.tick, to: signature.ticks, in: signature).beats
                place = (place.bar + 1, 0)
            }
            let stored = measures[item.bar].voices[item.voice].beats[item.beat]
            beats.append(
                detacher.detach(stored, frets: frets[item.bar][item.voice][item.beat]))
            let voice = measures[item.bar].voices[item.voice].beats
            let isLast = voice[(item.beat + 1)...].allSatisfy { $0.status == 0 }
            let end = item.tick + stored.ticks
            // A voice that fills its bar in uneven tuplets is a few ticks short of whole ones.
            let length = song.timeSignature(ofBar: item.bar).ticks
            let isFull =
                voice.reduce(0) { $0 + BarCheck.units($1) } >= length * BarCheck.parts
            place = isLast && isFull ? (item.bar + 1, 0) : (item.bar, end)
        }
        return beats
    }

    private func bars(_ range: ClosedRange<Int>) -> [TabClip.Bar] {
        let frets = song.tracks[track].resolvedFrets()
        var detachers = [Detacher(strings: nil), Detacher(strings: nil)]
        return range.map { bar in
            let voices = song.tracks[track].measures[bar].voices
            return TabClip.Bar(
                voices: voices.indices.map { voice in
                    Voice(
                        beats: voices[voice].beats.indices.map { index in
                            let beat = voices[voice].beats[index]
                            guard beat.status != 0, detachers.indices.contains(voice) else {
                                return beat
                            }
                            return detachers[voice].detach(beat, frets: frets[bar][voice][index])
                        })
                },
                signature: song.timeSignature(ofBar: bar))
        }
    }

    // MARK: Cut and delete

    /// Copies, then takes away: beats leave rests of the same length, whole bars go entirely.
    public mutating func cut(
        _ selection: TabSelection?, at cursor: TabCursor
    ) -> (outcome: EditOutcome, clip: TabClip?) {
        stopTyping()
        let (clip, message) = copy(selection)
        guard let clip, let selection else { return (refuse(message, at: cursor), nil) }
        guard selection.isWholeBars, selection.strings(of: stringCount) == nil else {
            return (takeAway(selection, name: "Cut", at: cursor), clip)
        }
        let bars = selection.bars
        let hasSettings = bars.contains { hasSettings($0) }
        var changed = song
        for bar in bars.reversed() where changed.measureHeaders.count > 1 {
            changed.removeBar(at: bar)
        }
        if bars.count == song.measureHeaders.count {  // a song has at least one bar
            changed.emptyOnlyBar()
        }
        let after = Self.start(
            ofBar: min(bars.lowerBound, changed.measureHeaders.count - 1), for: cursor,
            in: changed, track: track)
        record("Cut", after: changed, cursorBefore: cursor, cursorAfter: after)
        let everywhere = song.tracks.count > 1 ? " in every track" : ""
        return (
            EditOutcome(
                song: song, cursor: after, changed: true,
                message: "Cut \(CursorMap.barWords(bars).lowercased())\(everywhere). "
                    + "⌘Z brings \(bars.count == 1 ? "it" : "them") back."
                    + (hasSettings
                        ? " Their section names, repeats, key and tempo changes are not copied."
                        : "")),
            clip
        )
    }

    /// Whether anything is set on a bar that a copy of it leaves out.
    private func hasSettings(_ bar: Int) -> Bool {
        let header = song.measureHeaders[bar]
        return header.marker != nil || header.isRepeatOpen || header.repeatClose != nil
            || header.repeatAlternative != nil || (bar > 0 && header.keyChange != nil)
            || song.header.directions.contains { Int($0) == bar + 1 }
            || song.tracks[track].measures[bar].voices.contains {
                $0.beats.contains { $0.mixTableChange != nil }
            }
    }

    /// ⌫: like cutting, but whole bars stay, empty, and nothing is copied.
    public mutating func delete(_ selection: TabSelection, at cursor: TabCursor) -> EditOutcome {
        stopTyping()
        return takeAway(selection, name: "Delete", at: cursor)
    }

    private mutating func takeAway(
        _ selection: TabSelection, name: String, at cursor: TabCursor
    ) -> EditOutcome {
        guard song.tracks.indices.contains(track) else {
            return refuse("There is nothing to edit here.", at: cursor)
        }
        let selected = CursorMap(song: song, track: track).beats(in: selection)
        let strings = selection.strings(of: stringCount)
        var changed = song
        for item in selected {
            let notes = changed.tracks[track].measures[item.bar].voices[item.voice]
                .beats[item.beat].notes.map(\.string)
            for string in notes where strings?.contains(string) != false {
                changed.tracks[track].measures[item.bar].voices[item.voice].beats[item.beat]
                    .notes.removeAll { $0.string == string }
                Self.forEachHeldNote(
                    after: (item.bar, item.beat), voice: item.voice, string: string,
                    in: &changed.tracks[track]
                ) { $0 = Self.removing(string, from: $0) }
            }
            let beat = changed.tracks[track].measures[item.bar].voices[item.voice].beats[item.beat]
            if strings == nil {
                var rest = Beat(
                    isDotted: beat.isDotted, status: 2, duration: beat.duration,
                    tuplet: beat.tuplet)
                rest.mixTableChange = beat.mixTableChange
                changed.tracks[track].measures[item.bar].voices[item.voice].beats[item.beat] = rest
            } else if beat.notes.isEmpty {
                changed.tracks[track].measures[item.bar].voices[item.voice].beats[item.beat]
                    .status = 2
            }
        }
        if selection.isWholeBars, strings == nil {
            for bar in selection.bars { changed.tidyEmptyBar(bar, track: track) }
        }
        let (first, _) = selection.ends
        var after =
            selection.isWholeBars
            ? Self.start(ofBar: first.bar, for: cursor, in: changed, track: track) : first
        after.string = cursor.string
        guard changed != song else {
            return EditOutcome(song: song, cursor: after, changed: false)
        }
        record(name, after: changed, cursorBefore: cursor, cursorAfter: after)
        return EditOutcome(song: song, cursor: after, changed: true)
    }

    // MARK: Paste

    /// Beats replace what the cursor's voice has for the same length of time; bars go in before the
    /// cursor's; notes from some strings are added to the beats there. The cursor goes just after.
    public mutating func paste(_ clip: TabClip?, at cursor: TabCursor) -> EditOutcome {
        stopTyping()
        guard let clip else {
            return refuse("There is nothing to paste. Copy something first.", at: cursor)
        }
        guard song.tracks.indices.contains(track),
            song.tracks[track].measures.indices.contains(cursor.bar)
        else { return refuse("There is nothing to edit here.", at: cursor) }
        do {
            let clip = try fitted(clip)
            var outcome: EditOutcome
            switch clip.content {
            case .bars(let bars): outcome = try pasting(bars, at: cursor)
            case .beats(let beats):
                outcome = try pasting(beats, voice: cursor.voice, at: cursor, in: song)
            case .notes(let voices, let bothVoices):
                outcome = try pasting(voices, bothVoices: bothVoices, at: cursor)
            }
            guard outcome.song != song else {
                outcome.changed = false
                return outcome
            }
            let added = outcome.song.measureHeaders.count - song.measureHeaders.count
            if outcome.message == nil, added > 0 {
                let count = song.measureHeaders.count
                outcome.message =
                    "Added \(CursorMap.barWords(count...(count + added - 1)).lowercased()) to make "
                    + "room. ⌘Z takes \(added == 1 ? "it" : "them") out."
            }
            record("Paste", after: outcome.song, cursorBefore: cursor, cursorAfter: outcome.cursor)
            return outcome
        } catch let refusal as Refusal {
            return refuse(refusal.message, at: cursor)
        } catch {
            return refuse("This can't be pasted here.", at: cursor)
        }
    }

    /// For this guitar: refused where it has too few frets or strings, harmonics retuned.
    private func fitted(_ clip: TabClip) throws -> TabClip {
        let target = openPitches
        var highest = 0
        var lowestString = 0
        func fit(_ beats: [Beat]) -> [Beat] {
            var beats = beats
            for beat in beats.indices {
                for index in beats[beat].notes.indices {
                    let note = beats[beat].notes[index]
                    if let value = note.value, value.kind == 1 {
                        highest = max(highest, Int(value.fret))
                    }
                    lowestString = max(lowestString, note.string)
                    let string = note.string - 1
                    if target.indices.contains(string), clip.openPitches.indices.contains(string) {
                        beats[beat].notes[index]
                            .moveArtificialHarmonic(by: target[string] - clip.openPitches[string])
                    }
                }
            }
            return beats
        }
        var new = clip
        switch clip.content {
        case .beats(let beats): new.content = .beats(fit(beats))
        case .notes(let voices, let bothVoices):
            new.content = .notes(voices.mapValues(fit), bothVoices: bothVoices)
        case .bars(let bars):
            new.content = .bars(
                bars.map { bar in
                    var bar = bar
                    for voice in bar.voices.indices {
                        bar.voices[voice].beats = fit(bar.voices[voice].beats)
                    }
                    return bar
                })
        }
        if lowestString > target.count {
            throw Refusal(
                message: "This guitar has only \(target.count) strings. Nothing was pasted.")
        }
        // A bar this guitar already has may go higher than it says it can.
        if highest > highestFret, clip.openPitches != target || !hasFret(highest) {
            throw Refusal(
                message: "Fret \(highest) is above this guitar's highest fret (\(highestFret)). "
                    + "Nothing was pasted.")
        }
        return new
    }

    private func hasFret(_ fret: Int) -> Bool {
        song.tracks[track].measures.contains { measure in
            measure.voices.contains { voice in
                voice.beats.contains { beat in
                    beat.notes.contains { $0.value?.kind == 1 && Int($0.value?.fret ?? 0) == fret }
                }
            }
        }
    }

    private func pasting(_ bars: [TabClip.Bar], at cursor: TabCursor) throws -> EditOutcome {
        guard song.measureHeaders.count + bars.count <= Int(Int16.max) else {
            throw Refusal(message: "This song can't hold any more bars.")
        }
        let index = cursor.bar
        var changed = song
        let following = song.timeSignature(ofBar: index)
        for other in changed.tracks.indices { changed.tracks[other].playNotesHeld(across: index) }
        for (offset, bar) in bars.enumerated() {
            let place = index + offset
            changed.insertBar(at: place)
            changed.setSignature(bar.signature, ofBar: place)
            for other in changed.tracks.indices where other != track {
                changed.tracks[other].measures[place].voices[0].beats = Beat.rests(
                    filling: bar.signature)
            }
            changed.tracks[track].measures[place].voices = bar.voices
        }
        changed.setSignature(following, ofBar: index + bars.count)
        let words = CursorMap.barWords(index...(index + bars.count - 1)).lowercased()
        let others = song.tracks.count > 1 ? " (empty in the other tracks)" : ""
        return EditOutcome(
            song: changed,
            cursor: Self.start(
                ofBar: index + bars.count, for: cursor, in: changed, track: track),
            changed: true,
            message: "Pasted \(words)\(others). ⌘Z takes \(bars.count == 1 ? "it" : "them") out.")
    }

    // MARK: Pasting beats

    /// Exact places in a bar, in `BarCheck` units.
    private static func starts(_ beats: [Beat]) -> [Int] {
        var place = 0
        return beats.map { beat in
            defer { place += BarCheck.units(beat) }
            return place
        }
    }

    /// Exactly where the cursor is in its voice's bar.
    private func exactStart(_ cursor: TabCursor, voice: Int, in song: Song) throws -> Int {
        var place = cursor
        if place.voice != voice {
            place.voice = voice
            place.beat = nil
        }
        let beats = song.tracks[track].measures[place.bar].voices[voice].beats
        switch Self.locate(place, in: song, track: track) {
        case .beat(let index): return Self.starts(beats)[index]
        case .emptyVoice: return place.tick * BarCheck.parts
        case .free:
            let end = beats.reduce(0) { $0 + BarCheck.units($1) }
            return place.tick <= beats.reduce(0) { $0 + $1.ticks }
                ? end : place.tick * BarCheck.parts
        case .holding(let index) where beats[index].status == 2: return place.tick * BarCheck.parts
        case .holding(let index):
            throw Refusal(
                message: "The \(voice == 0 ? "melody" : "thumb") is still holding "
                    + "\(NoteLength.phrase(for: beats[index])) here. Shorten it first.")
        case .failure(let message): throw Refusal(message: message)
        }
    }

    private static func exactRests(
        from start: Int, to end: Int, in signature: TimeSignature
    ) -> [Beat]? {
        guard end > start else { return [] }
        guard start % BarCheck.parts == 0, end % BarCheck.parts == 0 else { return nil }
        let rests = Beat.rests(
            from: start / BarCheck.parts, to: end / BarCheck.parts, in: signature)
        return rests.isExact ? rests.beats : nil
    }

    /// Puts `beats` into a voice from the cursor on, over as many bars as they need.
    private func pasting(
        _ beats: [Beat], voice: Int, at cursor: TabCursor, in song: Song
    ) throws -> EditOutcome {
        var changed = song
        var start = try exactStart(cursor, voice: voice, in: song)
        var bar = cursor.bar
        var left = beats[...]
        var struck = Set(beats.flatMap(\.notes).map(\.string))
        var last = (bar: bar, index: 0)
        var end = start
        while !left.isEmpty {
            if bar == changed.measureHeaders.count {
                guard bar < Int(Int16.max) else {
                    throw Refusal(message: "This song can't hold any more bars.")
                }
                changed.insertBar(at: bar)
            }
            let signature = changed.timeSignature(ofBar: bar)
            let limit = signature.ticks * BarCheck.parts
            guard start < limit else { throw Refusal(message: Self.noRoom) }
            var pieces: [Beat] = []
            end = start
            while let beat = left.first, end < limit {
                let length = BarCheck.units(beat)
                left = left.dropFirst()
                if end + length <= limit {
                    pieces.append(beat)
                    end += length
                    continue
                }
                // Over the bar line: the part before it, and the rest of it held on.
                let next = changed.timeSignature(ofBar: bar + 1)
                guard let before = Self.exactRests(from: end, to: limit, in: signature),
                    let after = Self.exactRests(from: 0, to: end + length - limit, in: next)
                else {
                    throw Refusal(
                        message: "A copied note would cross the bar line and can't be split there. "
                            + "Nothing was pasted.")
                }
                let parts = beat.split(into: before + after)
                pieces += parts[..<before.count]
                left = parts[before.count...] + left
                end = limit
            }
            let index = try overlay(
                pieces, from: start, to: end, bar: bar, voice: voice, in: &changed,
                replaced: &struck)
            last = (bar, index + pieces.count - 1)
            if !left.isEmpty {
                bar += 1
                start = 0
            }
        }
        release(struck, after: last, voice: voice, in: &changed, from: song)
        return EditOutcome(
            song: changed, cursor: place(after: last, voice: voice, like: cursor, in: changed),
            changed: true)
    }

    /// Replaces the time from `start` to `end` in a bar. Returns the first new beat's index.
    private func overlay(
        _ pieces: [Beat], from start: Int, to end: Int, bar: Int, voice: Int, in song: inout Song,
        replaced strings: inout Set<Int>
    ) throws -> Int {
        let signature = song.timeSignature(ofBar: bar)
        let limit = signature.ticks * BarCheck.parts
        let stored = song.tracks[track].measures[bar].voices[voice].beats.filter { $0.status != 0 }
        let places = zip(Self.starts(stored), stored).map {
            (start: $0, end: $0 + BarCheck.units($1), beat: $1)
        }
        let before = places.filter { $0.end <= start }
        let after = places.filter { $0.start >= end }
        let over = places.filter { $0.end > start && $0.start < end }
        for place in over { strings.formUnion(place.beat.notes.map(\.string)) }

        // Rests up to the first new beat: what is left of a rest it starts inside, or a gap.
        let from = over.first.map { min($0.start, start) } ?? before.last?.end ?? 0
        guard var lead = Self.exactRests(from: from, to: start, in: signature) else {
            throw Refusal(message: "No rest fits exactly before a note here.")
        }
        // And after the last one: what is left of the beat it ends inside, or an empty bar's end.
        var to = max(end, over.last?.end ?? end)
        if after.isEmpty { to = max(to, limit) }
        let tail = Self.exactRests(from: end, to: to, in: signature)
        if tail == nil, !after.isEmpty || (over.last?.end ?? end) > end {
            throw Refusal(message: "No rest fits exactly after the copied beats here.")
        }
        if let first = over.first, first.start < start, let length = lead.first {
            // What is stored on the rest stays where it was.
            lead[0] = first.beat
            (lead[0].isDotted, lead[0].duration, lead[0].tuplet) = (
                length.isDotted, length.duration, length.tuplet
            )
        }
        var new = pieces + (tail ?? [])
        // Tempo and sound changes stay at their moment, or go to the next beat there is.
        let starts = Self.starts(new).map { $0 + start }
        for place in over where place.start >= start {
            guard let change = place.beat.mixTableChange else { continue }
            let free = new.indices.filter { new[$0].mixTableChange == nil }
            if let index = free.first(where: { starts[$0] >= place.start }) ?? free.last {
                new[index].mixTableChange = change
            }
        }
        try checkOtherVoice(of: voice, bar: bar, new: zip(starts, new).map { ($0, $1) }, in: song)
        song.tracks[track].measures[bar].voices[voice].beats =
            before.map(\.beat) + lead + new + after.map(\.beat)
        return before.count + lead.count
    }

    /// The two voices can't both play a string at the same moment.
    private func checkOtherVoice(
        of voice: Int, bar: Int, new: [(start: Int, beat: Beat)], in song: Song
    ) throws {
        let voices = song.tracks[track].measures[bar].voices
        guard voices.indices.contains(1 - voice) else { return }
        let others = voices[1 - voice].beats
        for (start, other) in zip(Self.starts(others), others) where other.status != 0 {
            guard let beat = new.first(where: { $0.start == start })?.beat else { continue }
            let played = { (beat: Beat) in
                Set(beat.notes.filter { $0.value?.isTie != true }.map(\.string))
            }
            guard let string = played(beat).intersection(played(other)).min() else { continue }
            let name = CursorMap(song: song, track: track).stringWords(string...string)
            throw Refusal(
                message: "Bar \(bar + 1): voice \(2 - voice) already has a note on the \(name) "
                    + "where one would go.")
        }
    }

    /// Notes after the new beats that were held on from what they replaced are played, at the
    /// fret they had.
    private func release(
        _ strings: Set<Int>, after last: (bar: Int, index: Int), voice: Int, in song: inout Song,
        from old: Song
    ) {
        let frets = old.tracks[track].resolvedFrets()
        var waiting = strings
        for bar in song.tracks[track].measures.indices.dropFirst(last.bar) {
            let beats = song.tracks[track].measures[bar].voices[voice].beats
            let starts = Self.starts(beats)
            for index in beats.indices
            where (bar > last.bar || index > last.index) && beats[index].status != 0 {
                for note in beats[index].notes.indices {
                    let stored = beats[index].notes[note]
                    guard waiting.remove(stored.string) != nil, stored.value?.isTie == true,
                        old.tracks[track].measures.indices.contains(bar)
                    else { continue }
                    let oldBeats = old.tracks[track].measures[bar].voices[voice].beats
                    guard
                        let oldIndex = zip(Self.starts(oldBeats), oldBeats).enumerated().first(
                            where: {
                                $0.element.0 == starts[index] && $0.element.1.status != 0
                            })?.offset,
                        let oldNote = oldBeats[oldIndex].notes.firstIndex(where: {
                            $0.string == stored.string
                        })
                    else { continue }
                    song.tracks[track].measures[bar].voices[voice].beats[index].notes[note].value =
                        NoteValue(kind: 1, fret: Int8(frets[bar][voice][oldIndex][oldNote]))
                }
                if waiting.isEmpty { return }
            }
        }
    }

    /// The moment after a beat; the beat itself at the very end of the song.
    private func place(
        after last: (bar: Int, index: Int), voice: Int, like cursor: TabCursor, in song: Song
    ) -> TabCursor {
        let beats = song.tracks[track].measures[last.bar].voices[voice].beats
        let next = last.index + 1
        let exact = beats[..<next].reduce(0) { $0 + BarCheck.units($1) }
        let isFull = exact >= song.timeSignature(ofBar: last.bar).ticks * BarCheck.parts
        if !beats.indices.contains(next), isFull {
            if last.bar + 1 < song.measureHeaders.count {
                var start = cursor
                start.voice = voice
                return Self.start(ofBar: last.bar + 1, for: start, in: song, track: track)
            }
            return TabCursor(
                bar: last.bar, tick: beats[..<last.index].reduce(0) { $0 + $1.ticks },
                string: cursor.string, voice: voice, beat: last.index)
        }
        return TabCursor(
            bar: last.bar, tick: beats[..<next].reduce(0) { $0 + $1.ticks },
            string: cursor.string, voice: voice, beat: beats.indices.contains(next) ? next : nil)
    }

    // MARK: Pasting some strings' notes

    private func pasting(
        _ voices: [Int: [Beat]], bothVoices: Bool, at cursor: TabCursor
    ) throws -> EditOutcome {
        var changed = song
        var after = cursor
        for (source, beats) in voices.sorted(by: { $0.key < $1.key })
        where beats.contains(where: { !$0.notes.isEmpty }) {
            let voice = bothVoices ? source : cursor.voice
            var start = cursor
            if bothVoices {
                start = Self.start(ofBar: cursor.bar, for: cursor, in: changed, track: track)
                start.voice = voice
                start.beat = nil
            }
            let outcome =
                try adding(beats, voice: voice, at: start, to: changed)
                ?? pasting(beats, voice: voice, at: start, in: changed)
            changed = outcome.song
            if voice == cursor.voice || !bothVoices { after = outcome.cursor }
        }
        return EditOutcome(song: changed, cursor: after, changed: true)
    }

    /// Adds notes to beats that start at the same moments. Nil when there are only rests or
    /// nothing at all there: then they bring their own rhythm.
    private func adding(
        _ beats: [Beat], voice: Int, at cursor: TabCursor, to song: Song
    ) throws -> EditOutcome? {
        var changed = song
        var bar = cursor.bar
        var place = try exactStart(cursor, voice: voice, in: song)
        var fits = true
        var isBare = true
        var added: [(bar: Int, index: Int)] = []
        for beat in beats {
            while song.measureHeaders.indices.contains(bar),
                place >= song.timeSignature(ofBar: bar).ticks * BarCheck.parts
            {
                place -= song.timeSignature(ofBar: bar).ticks * BarCheck.parts
                bar += 1
            }
            guard song.measureHeaders.indices.contains(bar) else {
                fits = fits && beat.notes.isEmpty
                continue
            }
            let stored = song.tracks[track].measures[bar].voices[voice].beats
            let starts = Self.starts(stored)
            let end = place + BarCheck.units(beat)
            if zip(starts, stored).contains(where: {
                $0 < end && $0 + BarCheck.units($1) > place && !$1.notes.isEmpty
            }) {
                isBare = false
            }
            defer { place = end }
            guard !beat.notes.isEmpty else { continue }
            guard
                let index = stored.indices.first(where: {
                    starts[$0] == place && stored[$0].status != 0
                })
            else {
                fits = false
                continue
            }
            var target = changed.tracks[track].measures[bar].voices[voice].beats[index]
            let strings = Set(beat.notes.map(\.string))
            target.notes.removeAll { strings.contains($0.string) }
            target.notes = (target.notes + beat.notes).sorted { $0.string < $1.string }
            if target.status == 2 { target.status = nil }
            changed.tracks[track].measures[bar].voices[voice].beats[index] = target
            try checkOtherVoice(of: voice, bar: bar, new: [(starts[index], target)], in: changed)
            added.append((bar, index))
        }
        if isBare { return nil }
        guard fits, let last = added.last else {
            throw Refusal(
                message: "The beats here start at other times than the copied ones. "
                    + "Nothing was pasted.")
        }
        playCutOff(by: added, beats: beats, voice: voice, in: &changed, from: song)
        var after = TabCursor(
            bar: last.bar, tick: 0, string: cursor.string, voice: voice, beat: nil)
        after = self.place(after: last, voice: voice, like: after, in: changed)
        return EditOutcome(song: changed, cursor: after, changed: true)
    }

    /// After adding notes: a held note that now would go on from an added one is played, as is an
    /// added held note that would go on from one that was there.
    private func playCutOff(
        by added: [(bar: Int, index: Int)], beats: [Beat], voice: Int, in song: inout Song,
        from old: Song
    ) {
        let oldFrets = old.tracks[track].resolvedFrets()
        let newNotes = beats.filter { !$0.notes.isEmpty }.map(\.notes)
        /// On each string, whether the latest note came from the clip, and its fret.
        var latest: [Int: (isNew: Bool, fret: Int8)] = [:]
        guard let first = added.first else { return }
        for bar in song.tracks[track].measures.indices.dropFirst(first.bar) {
            for index in song.tracks[track].measures[bar].voices[voice].beats.indices {
                let position = added.firstIndex { $0.bar == bar && $0.index == index }
                let notes = song.tracks[track].measures[bar].voices[voice].beats[index].notes
                for (place, note) in notes.enumerated() {
                    let isNew =
                        position.map {
                            newNotes[$0].contains { $0.string == note.string }
                        } ?? false
                    guard note.value?.isTie == true else {
                        latest[note.string] = (isNew, note.value?.fret ?? 0)
                        continue
                    }
                    guard let source = latest[note.string], source.isNew != isNew else { continue }
                    let fret: Int8
                    if isNew {
                        let earlier = newNotes[..<(position ?? 0)].joined()
                        fret =
                            earlier.last {
                                $0.string == note.string && $0.value?.isTie != true
                            }?.value?.fret ?? source.fret
                    } else {
                        let oldNotes = old.tracks[track].measures[bar].voices[voice].beats[index]
                            .notes
                        fret =
                            oldNotes.firstIndex { $0.string == note.string }.map {
                                Int8(oldFrets[bar][voice][index][$0])
                            } ?? source.fret
                    }
                    song.tracks[track].measures[bar].voices[voice].beats[index].notes[place]
                        .value = NoteValue(kind: 1, fret: fret)
                    latest[note.string] = (isNew, fret)
                }
            }
        }
    }
}

extension Beat {
    /// The same notes held through these lengths. What is on the beat stays on the first part.
    fileprivate func split(into lengths: [Beat]) -> [Beat] {
        lengths.enumerated().map { index, length in
            var part = index == 0 ? self : Beat()
            if index > 0 {
                part.status = status
                part.notes = notes.map {
                    Note(
                        string: $0.string,
                        value: NoteValue(kind: 2, fret: $0.value?.fret ?? 0), dynamic: $0.dynamic)
                }
            }
            (part.isDotted, part.duration, part.tuplet) = (
                length.isDotted, length.duration, length.tuplet
            )
            return part
        }
    }
}

extension Song {
    /// The one bar left after everything was cut: a rest in every track.
    fileprivate mutating func emptyOnlyBar() {
        let signature = timeSignature(ofBar: 0)
        for track in tracks.indices where !tracks[track].measures.isEmpty {
            tracks[track].measures[0].voices = [
                Voice(beats: Beat.rests(filling: signature)), Voice(beats: []),
            ]
        }
        measureHeaders[0].marker = nil
    }

    /// A bar of only rests gets one that fills it, unless tempo or sound changes are stored there.
    fileprivate mutating func tidyEmptyBar(_ bar: Int, track: Int) {
        for voice in tracks[track].measures[bar].voices.indices {
            let beats = tracks[track].measures[bar].voices[voice].beats
            guard beats.allSatisfy({ $0.mixTableChange == nil }) else { continue }
            tracks[track].measures[bar].voices[voice].beats =
                voice == 0 ? Beat.rests(filling: timeSignature(ofBar: bar)) : []
        }
    }
}
