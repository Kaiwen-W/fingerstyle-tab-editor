import Foundation

/// Bars and song structure (S3.5): inserting and deleting bars, signatures, tempo, repeats,
/// endings, directions and double bars. Tracks share their bars, so all of it applies to every
/// track. Notes stay in their bars; `BarCheck` reports the bars that no longer add up.
extension NoteEditor {
    /// Nil when there is no such bar (0-based).
    public func barSettings(at bar: Int) -> BarSettings? {
        guard song.measureHeaders.indices.contains(bar) else { return nil }
        let header = song.measureHeaders[bar]
        let signature = song.timeSignature(ofBar: bar)
        let key = song.key(ofBar: bar)
        let number = bar + 1
        return BarSettings(
            bar: bar, barCount: song.measureHeaders.count,
            trackCount: song.tracks.count,
            sectionName: header.marker.map(SongOverview.sectionName),
            beatsPerBar: Int(signature.numerator), beatUnit: Int(signature.denominator),
            timeSignatureChangesHere: bar > 0 && signature != song.timeSignature(ofBar: bar - 1),
            keySharps: Int(key.root), keyIsMinor: key.type == 1,
            keyChangesHere: bar > 0 && key != song.key(ofBar: bar - 1),
            tempo: Int(song.tempo(atStartOf: bar)),
            tempoChangesHere: bar > 0 && !song.tempoChanges(atStartOf: bar).isEmpty,
            feel: song.feel(ofBar: bar),
            feelChangesHere: bar > 0 && song.feel(ofBar: bar) != song.feel(ofBar: bar - 1),
            repeatStarts: header.isRepeatOpen, repeatTimes: header.repeatClose.map(Int.init),
            endings: Set((1...8).filter { (header.repeatAlternative ?? 0) & (1 << ($0 - 1)) != 0 }),
            directions: SongDirection.allCases.filter {
                song.header.directions.indices.contains($0.rawValue)
                    && Int(song.header.directions[$0.rawValue]) == number
            },
            hasDoubleBar: header.hasDoubleBar)
    }

    // MARK: Inserting and deleting

    /// Adds a bar after or before the cursor's, holding a rest that fills it. The cursor goes to it.
    public mutating func insertBar(after: Bool, at cursor: TabCursor) -> EditOutcome {
        guard song.measureHeaders.indices.contains(cursor.bar) else { return noBar(cursor) }
        // Directions store bar numbers in two bytes.
        guard song.measureHeaders.count < Int(Int16.max) else {
            return refuse("This song can't hold any more bars.", at: cursor)
        }
        let index = cursor.bar + (after ? 1 : 0)
        var changed = song
        changed.insertBar(at: index)
        let after = Self.start(ofBar: index, for: cursor, in: changed, track: track)
        record("Insert Bar", after: changed, cursorBefore: cursor, cursorAfter: after)
        return EditOutcome(
            song: song, cursor: after, changed: true,
            message: "Inserted bar \(index + 1)\(everyTrack). ⌘Z takes it out.")
    }

    /// Removes the cursor's bar from every track, with everything set on it. The song still
    /// starts with the same signature and key when bar 1 goes.
    public mutating func deleteBar(at cursor: TabCursor) -> EditOutcome {
        let index = cursor.bar
        guard song.measureHeaders.indices.contains(index) else { return noBar(cursor) }
        guard song.measureHeaders.count > 1 else {
            return refuse("A song needs at least one bar.", at: cursor)
        }
        var changed = song
        changed.removeBar(at: index)
        let after = Self.start(
            ofBar: min(index, changed.measureHeaders.count - 1), for: cursor, in: changed,
            track: track)
        record("Delete Bar", after: changed, cursorBefore: cursor, cursorAfter: after)
        return EditOutcome(
            song: song, cursor: after, changed: true,
            message: "Deleted bar \(index + 1)\(everyTrack). ⌘Z brings it back.")
    }

    // MARK: Section name

    /// Names the section that starts at this bar (S4.2); an empty name takes it away. .gp5 calls
    /// it a marker, and one that was there keeps its colour.
    public mutating func setSectionName(_ name: String, at cursor: TabCursor) -> EditOutcome {
        // One byte for each character, so an accent typed on its own joins its letter.
        let name = name.precomposedStringWithCanonicalMapping.trimmed
        if name.unicodeScalars.contains(
            where: CharacterSet.newlines.union(.controlCharacters).contains)
        {
            return refuse("A section name is a single line.", at: cursor)
        }
        if let character = name.first(where: { (try? CP1252.encode(String($0))) == nil }) {
            return refuse(
                "“\(character)” can't be saved in a GP5 file. The name was not changed.", at: cursor
            )
        }
        guard name.unicodeScalars.count <= Int(UInt8.max) else {
            return refuse("A section name can have at most 255 characters.", at: cursor)
        }
        let old = barSettings(at: cursor.bar)?.sectionName
        let action = old == nil ? "Add" : name.isEmpty ? "Remove" : "Change"
        return change("\(action) Section Name", at: cursor) { song, bar in
            guard name != old else { return }
            // Guitar Pro's red for a new one.
            let color = song.measureHeaders[bar].marker?.color ?? Color(red: 255, green: 0, blue: 0)
            song.measureHeaders[bar].marker =
                name.isEmpty ? nil : Marker(title: name, color: color)
        }
    }

    // MARK: Signatures and tempo

    /// From this bar until the next change. Notes stay; a bar with only rests that filled it is
    /// filled again.
    public mutating func setTimeSignature(
        beats: Int, unit: Int, at cursor: TabCursor
    ) -> EditOutcome {
        guard (1...32).contains(beats), [1, 2, 4, 8, 16, 32].contains(unit) else {
            return refuse(
                "A time signature is 1 to 32 over 1, 2, 4, 8, 16 or 32, such as 3/4.", at: cursor)
        }
        let new = TimeSignature(numerator: Int8(beats), denominator: Int8(unit))
        return change("Change Time Signature", at: cursor) { song, bar in
            let inEffect = song.measureHeaders.indices.map(song.timeSignature(ofBar:))
            guard inEffect[bar] != new else { return }
            let end = inEffect[bar...].firstIndex { $0 != inEffect[bar] } ?? inEffect.count
            for index in bar..<end {
                song.measureHeaders[index].store(nil)
                for track in song.tracks.indices
                where song.tracks[track].measures.indices.contains(index) {
                    song.tracks[track].measures[index].refillRests(from: inEffect[bar], to: new)
                }
            }
            if bar == 0 || inEffect[bar - 1] != new { song.measureHeaders[bar].store(new) }
            // The next change may have stored only the half that differed.
            if end < inEffect.count, song.timeSignature(ofBar: end) != inEffect[end] {
                let beams = song.measureHeaders[end].beams
                song.measureHeaders[end].store(inEffect[end])
                if beams.count == 4 { song.measureHeaders[end].beams = beams }
            }
        }
    }

    /// From this bar until the next change. Frets stay as they are.
    public mutating func setKey(
        sharps: Int, isMinor: Bool, at cursor: TabCursor
    ) -> EditOutcome {
        guard (-7...7).contains(sharps) else {
            return refuse("A key has at most 7 sharps or flats.", at: cursor)
        }
        let new = KeyChange(root: Int8(sharps), type: isMinor ? 1 : 0)
        return change("Change Key", at: cursor) { song, bar in
            let inEffect = song.measureHeaders.indices.map(song.key(ofBar:))
            guard inEffect[bar] != new else { return }
            let end = inEffect[bar...].firstIndex { $0 != inEffect[bar] } ?? inEffect.count
            for index in bar..<end { song.measureHeaders[index].keyChange = nil }
            if bar == 0 || inEffect[bar - 1] != new { song.measureHeaders[bar].keyChange = new }
            if end < inEffect.count { song.measureHeaders[end].keyChange = inEffect[end] }
            if bar == 0 { song.header.key = new.root }
        }
    }

    /// Straight or swung (S8.2, B with 1a): with whole bars selected, those; otherwise from this
    /// bar as far as asked. Bars that have it already are left as they are stored.
    public mutating func setFeel(
        _ feel: Feel, _ reach: FeelReach, at cursor: TabCursor, in selection: TabSelection? = nil
    ) -> EditOutcome {
        change("Change Feel", at: cursor) { song, bar in
            let last = song.measureHeaders.count - 1
            var bars = bar...bar
            if let selection, selection.isWholeBars {
                bars = selection.bars.clamped(to: 0...last)
            } else {
                let after = (bar + 1)..<(last + 1)
                let old = song.feel(ofBar: bar)
                switch reach {
                case .untilNextChange:
                    bars = bar...((after.first { song.feel(ofBar: $0) != old } ?? last + 1) - 1)
                case .endOfSection:
                    let next = after.first { song.measureHeaders[$0].marker != nil }
                    bars = bar...((next ?? last + 1) - 1)
                case .thisBar: break
                }
            }
            for index in bars where song.feel(ofBar: index) != feel {
                song.measureHeaders[index].tripletFeel = feel.rawValue
            }
        }
    }

    /// Crotchets a minute from the start of this bar until the next change; nil takes this bar's
    /// change away. In bar 1 it's the song's tempo. Later it is stored on a beat, as GP5 does.
    public mutating func setTempo(_ tempo: Int?, at cursor: TabCursor) -> EditOutcome {
        guard tempo.map({ (20...400).contains($0) }) ?? (cursor.bar > 0) else {
            return refuse("A tempo is from 20 to 400.", at: cursor)
        }
        let bar = cursor.bar
        guard song.measureHeaders.indices.contains(bar) else { return noBar(cursor) }
        let changes = song.tempoChanges(atStartOf: bar)
        let before = bar == 0 ? nil : song.tempo(before: bar)
        let isBack = tempo == nil || tempo.map { Int32($0) } == before
        var place: Song.BeatPlace?
        if changes.isEmpty, !isBack, bar > 0 {
            place = song.firstBeat(ofBar: bar, preferring: track)
            guard place != nil else {
                return refuse(
                    "This bar has no beat to carry a tempo. Press I to add a rest first.",
                    at: cursor)
            }
        }
        return change("Change Tempo", at: cursor) { song, _ in
            if bar == 0, let tempo { song.header.tempo = Int32(tempo) }
            for change in changes {
                song.setTempo(isBack ? nil : tempo.map { Int32($0) }, on: change)
            }
            if let place, let tempo { song.setTempo(Int32(tempo), on: place) }
        }
    }

    // MARK: Repeats, endings, directions, double bar

    public mutating func setRepeatStart(_ isOn: Bool, at cursor: TabCursor) -> EditOutcome {
        change("Repeat Start", at: cursor) { $0.measureHeaders[$1].isRepeatOpen = isOn }
    }

    /// `times` is how often the passage is played; nil takes the repeat end away.
    public mutating func setRepeatEnd(times: Int?, at cursor: TabCursor) -> EditOutcome {
        guard times.map({ (2...99).contains($0) }) ?? true else {
            return refuse("A repeated passage is played 2 to 99 times.", at: cursor)
        }
        return change("Repeat End", at: cursor) {
            $0.measureHeaders[$1].repeatClose = times.map { Int8($0) }
        }
    }

    /// Puts the bar in the 1st, 2nd… ending, or takes it out.
    public mutating func setEnding(
        _ number: Int, _ isOn: Bool, at cursor: TabCursor
    ) -> EditOutcome {
        guard (1...8).contains(number) else {
            return refuse("Endings are numbered 1 to 8.", at: cursor)
        }
        return change("Change Ending", at: cursor) { song, bar in
            var endings = song.measureHeaders[bar].repeatAlternative ?? 0
            let bit: UInt8 = 1 << (number - 1)
            if isOn { endings |= bit } else { endings &= ~bit }
            song.measureHeaders[bar].repeatAlternative = endings == 0 ? nil : endings
            // The file keeps a filler byte only for bars without an ending.
            if endings != 0 { song.measureHeaders[bar].blankAfter = 0 }
        }
    }

    /// A song has each direction once: choosing it here takes it from where it was.
    public mutating func setDirection(
        _ direction: SongDirection, _ isOn: Bool, at cursor: TabCursor
    ) -> EditOutcome {
        let place = direction.rawValue
        guard song.header.directions.indices.contains(place) else {
            return refuse("This song can't store directions.", at: cursor)
        }
        let old = Int(song.header.directions[place])
        let number = cursor.bar + 1
        guard isOn || old == number else {
            return EditOutcome(song: song, cursor: cursor, changed: false)
        }
        var outcome = change("Change Directions", at: cursor) { song, _ in
            song.header.directions[place] = isOn ? Int16(number) : -1
        }
        if outcome.changed, isOn, song.measureHeaders.indices.contains(old - 1) {
            outcome.message = "\(direction.title) moved here from bar \(old)."
        }
        return outcome
    }

    public mutating func setDoubleBar(_ isOn: Bool, at cursor: TabCursor) -> EditOutcome {
        change("Double Bar", at: cursor) { $0.measureHeaders[$1].hasDoubleBar = isOn }
    }

    // MARK: Helpers

    private var everyTrack: String { song.tracks.count > 1 ? " in every track" : "" }

    private func noBar(_ cursor: TabCursor) -> EditOutcome {
        refuse("There is no bar here.", at: cursor)
    }

    /// Changes the settings of the cursor's bar; the cursor stays.
    private mutating func change(
        _ name: String, at cursor: TabCursor, _ edit: (inout Song, Int) -> Void
    ) -> EditOutcome {
        stopTyping()
        guard song.measureHeaders.indices.contains(cursor.bar) else { return noBar(cursor) }
        var changed = song
        edit(&changed, cursor.bar)
        guard changed != song else {
            return EditOutcome(song: song, cursor: cursor, changed: false)
        }
        // Refilled rests may have taken the cursor's beat away.
        var after = cursor
        if case .failure = Self.locate(cursor, in: changed, track: track) {
            after = Self.start(ofBar: cursor.bar, for: cursor, in: changed, track: track)
        }
        record(name, after: changed, cursorBefore: cursor, cursorAfter: after)
        return EditOutcome(song: song, cursor: after, changed: true)
    }

    /// The start of a bar on the cursor's string, in its voice.
    static func start(
        ofBar bar: Int, for cursor: TabCursor, in song: Song, track: Int
    ) -> TabCursor {
        guard song.tracks.indices.contains(track),
            song.tracks[track].measures.indices.contains(bar)
        else { return TabCursor(bar: bar, tick: 0, string: cursor.string, voice: 0, beat: nil) }
        let voices = song.tracks[track].measures[bar].voices
        let beat =
            voices.indices.contains(cursor.voice)
            ? voices[cursor.voice].beats.firstIndex { $0.status != 0 } : nil
        return TabCursor(
            bar: bar, tick: 0, string: cursor.string, voice: cursor.voice, beat: beat)
    }
}

// MARK: - What the edits need from the song

extension Beat {
    /// A rest with nothing else stored on it.
    fileprivate var isPlainRest: Bool {
        self
            == Beat(
                isDotted: isDotted, status: 2, duration: duration, tuplet: tuplet,
                displayFlags: displayFlags, breakSecondary: breakSecondary)
    }

    /// Rests that fill a bar exactly, longest first: a dotted minim in 3/4, a semibreve and a
    /// crotchet in 5/4.
    static func rests(filling signature: TimeSignature) -> [Beat] {
        var left = Int(signature.numerator) * 3840 / max(1, Int(signature.denominator))
        var rests: [Beat] = []
        for duration in Int8(-2)...4 {
            for isDotted in [true, false] {
                let rest = Beat(isDotted: isDotted, status: 2, duration: duration)
                while rest.ticks <= left {
                    rests.append(rest)
                    left -= rest.ticks
                }
            }
        }
        return rests
    }
}

extension Measure {
    /// Voices holding only rests that filled the old signature exactly get rests that fill the
    /// new one. The first rest keeps what is stored on it (text, a tempo change).
    fileprivate mutating func refillRests(from old: TimeSignature, to new: TimeSignature) {
        for voice in voices.indices {
            let beats = voices[voice].beats
            guard let first = beats.first, beats.allSatisfy({ $0.status == 2 }),
                beats.dropFirst().allSatisfy({ $0.isPlainRest }),
                beats.reduce(0, { $0 + $1.ticks })
                    == Int(old.numerator) * 3840 / max(1, Int(old.denominator))
            else { continue }
            var rests = Beat.rests(filling: new)
            guard let length = rests.first else { continue }
            rests[0] = first
            rests[0].duration = length.duration
            rests[0].isDotted = length.isDotted
            rests[0].tuplet = nil
            voices[voice].beats = rests
        }
    }
}

extension MeasureHeader {
    /// Stores a time signature, or none (carried over from the bar before).
    fileprivate mutating func store(_ signature: TimeSignature?) {
        numerator = signature?.numerator
        denominator = signature?.denominator
        beams = signature.map(Self.beams) ?? []
    }

    /// The signature and key a song starts with, where this bar has none of its own.
    fileprivate mutating func copyStart(from song: Song) {
        let start = song.timeSignature(ofBar: 0)
        let first = song.measureHeaders[0]
        if numerator == nil || denominator == nil {
            let own = (numerator, denominator)
            store(
                TimeSignature(
                    numerator: own.0 ?? start.numerator, denominator: own.1 ?? start.denominator))
            if own.0 == nil, own.1 == nil, first.beams.count == 4 { beams = first.beams }
        }
        if keyChange == nil { keyChange = first.keyChange }
    }

    /// Quavers in each beam group, as Guitar Pro stores them: 2 2 2 2 in 4/4, 3 3 0 0 in 6/8.
    private static func beams(_ signature: TimeSignature) -> [UInt8] {
        let quavers = Int(signature.numerator) * 8 / max(1, Int(signature.denominator))
        let size =
            switch signature.denominator {
            case 8 where signature.numerator % 3 == 0: 3
            case 1, 2: 4
            default: 2
            }
        var left = quavers
        return (0..<4).map { group in
            let quavers = group == 3 ? left : min(size, left)
            left -= quavers
            return UInt8(clamping: quavers)
        }
    }
}

extension Song {
    /// Where a beat is stored.
    struct BeatPlace: Equatable, Sendable {
        var track: Int
        var bar: Int
        var voice: Int
        var beat: Int
    }

    /// Puts in a bar holding a rest that fills it, in every track. Nothing held rings across it.
    mutating func insertBar(at index: Int) {
        let old = measureHeaders
        var header = MeasureHeader()
        if index == 0 {
            // The new bar 1 starts the song as the old one did.
            header.copyStart(from: self)
        }
        header.tripletFeel = old[max(index - 1, 0)].tripletFeel
        if index > 0, index < old.count,
            let ending = old[index].repeatAlternative, ending == old[index - 1].repeatAlternative
        {
            header.repeatAlternative = ending
        }
        measureHeaders.insert(header, at: index)
        let signature = timeSignature(ofBar: index)
        for track in tracks.indices {
            tracks[track].playHeldNotes(inBar: index)
            tracks[track].measures.insert(
                Measure(
                    voices: [Voice(beats: Beat.rests(filling: signature)), Voice(beats: [])],
                    lineBreak: 0),
                at: min(index, tracks[track].measures.count))
        }
        moveBarNumbers { $0 > index ? $0 + 1 : $0 }
        completeLineBreaks()
    }

    /// Takes a bar out of every track, with everything set on it. The song still starts with the
    /// same signature and key when bar 1 goes.
    mutating func removeBar(at index: Int) {
        let before = self
        measureHeaders.remove(at: index)
        if index == 0 {
            measureHeaders[0].blankBefore = 0  // bar 1 stores none
            measureHeaders[0].copyStart(from: before)
        }
        for track in tracks.indices where tracks[track].measures.indices.contains(index) {
            tracks[track].removeBar(index)
        }
        for (place, target) in header.directions.enumerated() where Int(target) == index + 1 {
            header.directions[place] = -1
        }
        moveBarNumbers { $0 > index + 1 ? $0 - 1 : $0 }
        completeLineBreaks()
    }

    /// Makes a bar count this way, from here until the next change.
    mutating func setSignature(_ signature: TimeSignature, ofBar index: Int) {
        guard measureHeaders.indices.contains(index), timeSignature(ofBar: index) != signature
        else { return }
        measureHeaders[index].store(signature)
    }

    /// The key in effect in a bar.
    func key(ofBar index: Int) -> KeyChange {
        measureHeaders.prefix(index + 1).last { $0.keyChange != nil }?.keyChange
            ?? KeyChange(root: header.key, type: 0)
    }

    /// The beats at a bar's very start that change the tempo (each track can store one).
    fileprivate func tempoChanges(atStartOf bar: Int) -> [BeatPlace] {
        firstBeats(ofBar: bar).filter { (self[$0].mixTableChange?.tempo ?? -1) >= 0 }
    }

    /// The tempo a bar starts at.
    fileprivate func tempo(atStartOf bar: Int) -> Int32 {
        tempoChanges(atStartOf: bar).first.flatMap { self[$0].mixTableChange?.tempo }
            ?? tempo(before: bar)
    }

    /// The tempo reached at the end of the bar before.
    fileprivate func tempo(before bar: Int) -> Int32 {
        for index in stride(from: bar - 1, through: 0, by: -1) {
            var latest: (tick: Int, tempo: Int32)?
            for track in tracks where track.measures.indices.contains(index) {
                for voice in track.measures[index].voices {
                    var tick = 0
                    for beat in voice.beats where beat.status != 0 {
                        if let tempo = beat.mixTableChange?.tempo, tempo >= 0,
                            tick > latest?.tick ?? -1
                        {
                            latest = (tick, tempo)
                        }
                        tick += beat.ticks
                    }
                }
            }
            if let latest { return latest.tempo }
        }
        return header.tempo
    }

    private func firstBeats(ofBar bar: Int) -> [BeatPlace] {
        tracks.indices.flatMap { track -> [BeatPlace] in
            guard tracks[track].measures.indices.contains(bar) else { return [] }
            let voices = tracks[track].measures[bar].voices
            return voices.indices.compactMap { voice in
                voices[voice].beats.firstIndex { $0.status != 0 }.map {
                    BeatPlace(track: track, bar: bar, voice: voice, beat: $0)
                }
            }
        }
    }

    /// The beat to store a new tempo on: this track's if it has one, else another's.
    fileprivate func firstBeat(ofBar bar: Int, preferring track: Int) -> BeatPlace? {
        let all = firstBeats(ofBar: bar)
        return all.first { $0.track == track } ?? all.first
    }

    private subscript(place: BeatPlace) -> Beat {
        get { tracks[place.track].measures[place.bar].voices[place.voice].beats[place.beat] }
        set {
            tracks[place.track].measures[place.bar].voices[place.voice].beats[place.beat] = newValue
        }
    }

    /// Stores a tempo on a beat, or takes it away and keeps any other sound change there.
    fileprivate mutating func setTempo(_ tempo: Int32?, on place: BeatPlace) {
        guard let tempo else {
            guard var mix = self[place].mixTableChange, mix.tempo >= 0 else { return }
            mix.tempo = -1
            mix.tempoName = ""
            mix.hideTempo = false
            if !mix.transitions.isEmpty { mix.transitions.removeLast() }  // the tempo's own
            var none = MixTableChange.none
            none.blank = mix.blank
            self[place].mixTableChange = mix == none ? nil : mix
            return
        }
        var mix = self[place].mixTableChange ?? .none
        if mix.tempo < 0 { mix.transitions.append(0) }
        mix.tempo = tempo
        self[place].mixTableChange = mix
    }

    /// Directions and lyrics store bar numbers (1-based); they follow their bars.
    fileprivate mutating func moveBarNumbers(_ move: (Int) -> Int) {
        for index in header.directions.indices where header.directions[index] > 0 {
            header.directions[index] = Int16(clamping: move(Int(header.directions[index])))
        }
        for index in header.lyrics.lines.indices where !header.lyrics.lines[index].text.isEmpty {
            header.lyrics.lines[index].startingMeasure = Int32(
                clamping: move(Int(header.lyrics.lines[index].startingMeasure)))
        }
    }

    /// Every bar stores a line-break byte; a file may leave out only the very last one.
    fileprivate mutating func completeLineBreaks() {
        for track in tracks.indices {
            for bar in tracks[track].measures.indices
            where tracks[track].measures[bar].lineBreak == nil {
                tracks[track].measures[bar].lineBreak = 0
            }
        }
    }
}

extension MixTableChange {
    /// Changes nothing.
    fileprivate static let none = MixTableChange(
        instrument: -1,
        rseInstrument: RSEInstrument(
            instrument: -1, unknown: -1, soundBank: -1, effectNumber: -1),
        levels: Array(repeating: -1, count: 6), tempoName: "", tempo: -1, transitions: [],
        flags: 0, wah: -1)
}

extension Track {
    /// Takes a bar out. A later note held on from one in it is played instead, at the same fret,
    /// so the bars that stay lose nothing.
    fileprivate mutating func removeBar(_ bar: Int) {
        let frets = resolvedFrets()
        for voice in measures[bar].voices.indices {
            let struck = measures[bar].voices[voice].beats.filter { $0.status != 0 }
                .flatMap(\.notes).filter { $0.value?.isTie != true }.map(\.string)
            for string in Set(struck) {
                playNextNote(on: string, voice: voice, from: bar + 1, frets: frets)
            }
        }
        measures.remove(at: bar)
    }

    /// If the next note on a string after a beat is held on from before, it is played.
    mutating func playNextNote(on string: Int, voice: Int, after place: (bar: Int, beat: Int)) {
        let frets = resolvedFrets()
        let beats = measures[place.bar].voices[voice].beats
        for (beat, stored) in beats.enumerated().dropFirst(place.beat + 1) {
            guard let note = stored.notes.firstIndex(where: { $0.string == string }) else {
                continue
            }
            if stored.notes[note].value?.isTie == true {
                play(note, bar: place.bar, voice: voice, beat: beat, frets: frets)
            }
            return
        }
        playNextNote(on: string, voice: voice, from: place.bar + 1, frets: frets)
    }

    /// If the next note on a string is held on from before, it is played.
    private mutating func playNextNote(
        on string: Int, voice: Int, from start: Int, frets: [[[[Int]]]]
    ) {
        for bar in measures.indices.dropFirst(start)
        where measures[bar].voices.indices.contains(voice) {
            for (beat, stored) in measures[bar].voices[voice].beats.enumerated()
            where stored.status != 0 {
                guard let note = stored.notes.firstIndex(where: { $0.string == string }) else {
                    continue
                }
                if stored.notes[note].value?.isTie == true {
                    play(note, bar: bar, voice: voice, beat: beat, frets: frets)
                }
                return
            }
        }
    }

    /// Plays every note that is held on across the start of a bar, in both voices.
    mutating func playNotesHeld(across bar: Int) {
        let frets = resolvedFrets()
        for voice in 0..<2 {
            for string in 1...7 { playNextNote(on: string, voice: voice, from: bar, frets: frets) }
        }
    }

    /// Plays the notes at the start of a bar that are held on from the bar before.
    mutating func playHeldNotes(inBar bar: Int, voice only: Int? = nil) {
        guard measures.indices.contains(bar) else { return }
        let frets = resolvedFrets()
        for voice in measures[bar].voices.indices where only == nil || voice == only {
            let beats = measures[bar].voices[voice].beats
            guard let first = beats.firstIndex(where: { $0.status != 0 }) else { continue }
            for note in beats[first].notes.indices
            where beats[first].notes[note].value?.isTie == true {
                play(note, bar: bar, voice: voice, beat: first, frets: frets)
            }
        }
    }

    private mutating func play(
        _ note: Int, bar: Int, voice: Int, beat: Int, frets: [[[[Int]]]]
    ) {
        measures[bar].voices[voice].beats[beat].notes[note].value = NoteValue(
            kind: 1, fret: Int8(frets[bar][voice][beat][note]))
    }
}
