/// Finding what changed inside a bar, and in the song's settings (S9.3).
extension SongChanges {
    typealias NotePair = (before: SoundingNote?, after: SoundingNote?)
    /// Where in the bar, what, and what `.other` is called.
    typealias FoundBeat = (start: Int, kind: BeatChange.Kind, name: String?)

    // MARK: Notes

    /// A minim. The same fret farther away is more likely another note.
    private static let farthestMove = 2 * 960 * BarCheck.parts

    /// Notes that are the same but for something, then those with nothing to match.
    static func notes(_ old: [SoundingNote], _ new: [SoundingNote]) -> [NotePair] {
        var (left, right) = (old, new)
        var pairs: [NotePair] = []
        /// Pairs the closest first; `distance` is nil when two notes can't be the same one.
        func match(_ distance: (SoundingNote, SoundingNote) -> Int?) {
            while true {
                var best: (left: Int, right: Int, distance: Int)?
                for (from, before) in left.enumerated() {
                    for (to, after) in right.enumerated() {
                        guard let distance = distance(before, after),
                            distance < best?.distance ?? .max
                        else { continue }
                        best = (from, to, distance)
                    }
                }
                guard let best else { return }
                pairs.append((left.remove(at: best.left), right.remove(at: best.right)))
            }
        }
        // Most are where they were.
        let places = Dictionary(
            new.map { ([$0.start, $0.voice, $0.string, $0.fret], $0) }, uniquingKeysWith: { $1 })
        for before in old {
            guard let after = places[[before.start, before.voice, before.string, before.fret]],
                let from = left.firstIndex(of: before), let to = right.firstIndex(of: after)
            else { continue }
            pairs.append((left.remove(at: from), right.remove(at: to)))
        }
        // The other voice; another string for the same sound; earlier or later; another fret.
        match { $0.start == $1.start && $0.string == $1.string && $0.fret == $1.fret ? 0 : nil }
        match { $0.start == $1.start && $0.pitch == $1.pitch ? abs($0.voice - $1.voice) : nil }
        match {
            let distance = abs($0.start - $1.start)
            return $0.voice == $1.voice && $0.string == $1.string && $0.fret == $1.fret
                && distance <= farthestMove ? distance : nil
        }
        match { $0.start == $1.start && $0.voice == $1.voice && $0.string == $1.string ? 0 : nil }
        pairs += left.map { ($0, nil) } + right.map { (nil, $0) }
        func order(_ pair: NotePair) -> (Int, Int, Int) {
            guard let note = pair.before ?? pair.after else { return (0, 0, 0) }
            return (note.start, note.voice, note.string)
        }
        return pairs.filter { !isSame($0.before, $0.after) }.sorted { order($0) < order($1) }
    }

    /// The same but for its bar's number and its place among the stored beats.
    private static func isSame(_ before: SoundingNote?, _ after: SoundingNote?) -> Bool {
        guard var before, let after else { return false }
        (before.bar, before.beat, before.pitch) = (after.bar, after.beat, after.pitch)
        return before == after
    }

    // MARK: Beats

    static func beats(_ old: [Int: Reading.Moment], _ new: [Int: Reading.Moment]) -> [FoundBeat] {
        var found: [FoundBeat] = []
        for start in Set(old.keys).union(new.keys).sorted() {
            let before = old[start] ?? .init()
            let after = new[start] ?? .init()
            for hit in GuitarHit.allCases
            where before.hits.contains(hit) != after.hits.contains(hit) {
                found.append((start, .hit(hit, isAdded: after.hits.contains(hit)), nil))
            }
            let chords = replacements(before.chords, after.chords)
            found += chords.map { (start, .chord(from: $0, to: $1), nil) }
            found += replacements(before.texts, after.texts).map {
                (start, .text(from: $0, to: $1), nil)
            }
            for mark in Technique.allCases
            where before.marks.contains(mark) != after.marks.contains(mark) {
                found.append((start, .mark(mark, isAdded: after.marks.contains(mark)), nil))
            }
            var others: [String?] = [
                verb(before.tremoloBars, after.tremoloBars).map { "tremolo bar \($0)" },
                verb(before.pickStrokes, after.pickStrokes).map { "pick stroke \($0)" },
                verb(before.fadesIn ? [1] : [], after.fadesIn ? [1] : []).map { "fade-in \($0)" },
            ]
            if chords.isEmpty, !before.diagrams.isEmpty, !after.diagrams.isEmpty,
                before.diagrams != after.diagrams
            {
                others.append("chord diagram changed")
            }
            found += others.compactMap { $0 }.map { (start, .other, $0) }
        }
        return found
    }

    /// What went and what came, side by side; what stays isn't in it.
    private static func replacements(_ old: [String], _ new: [String]) -> [(String?, String?)] {
        let gone = old.filter { !new.contains($0) }
        let come = new.filter { !old.contains($0) }
        return (0..<max(gone.count, come.count)).map {
            (gone.indices.contains($0) ? gone[$0] : nil, come.indices.contains($0) ? come[$0] : nil)
        }
    }

    /// "added", "removed", "changed"; nil when nothing is.
    static func verb<Value: Equatable>(_ old: [Value], _ new: [Value]) -> String? {
        guard old != new else { return nil }
        return old.isEmpty ? "added" : new.isEmpty ? "removed" : "changed"
    }

    /// Changes of tempo and sound are written on a beat, but they are the song's.
    static func storedChanges(
        _ old: [Int: Reading.Moment], _ new: [Int: Reading.Moment]
    ) -> [(start: Int, text: String)] {
        var found: [(start: Int, text: String)] = []
        for start in Set(old.keys).union(new.keys).sorted() {
            let (before, after) = (old[start], new[start])
            switch (before?.tempo, after?.tempo) {
            case (nil, let tempo?): found.append((start, "tempo change to \(tempo) bpm added"))
            case (let tempo?, nil): found.append((start, "tempo change to \(tempo) bpm removed"))
            case (let from?, let to?) where from != to:
                found.append((start, "tempo change: \(from) → \(to) bpm"))
            default: break
            }
            let sounds = [before?.sound, after?.sound].map { $0.map { [$0] } ?? [] }
            if let verb = verb(sounds[0], sounds[1]) {
                found.append((start, "change of sound \(verb)"))
            }
        }
        return found
    }

    // MARK: Lyrics

    /// By bar of the new song. Words in added and deleted bars go with them.
    static func words(_ old: Reading, _ new: Reading, pairs: [BarPair]) -> [Int: [FoundBeat]] {
        func byBar(_ reading: Reading) -> [Int: [Int: String]] {
            var result: [Int: [Int: String]] = [:]
            for word in reading.song.lyricWords(track: reading.track) {
                result[word.note.bar, default: [:]][word.note.tick] = word.text
            }
            return result
        }
        let (before, after) = (byBar(old), byBar(new))
        var found: [Int: [FoundBeat]] = [:]
        for pair in pairs {
            guard let from = pair.before, let to = pair.after else { continue }
            let (was, now) = (before[from] ?? [:], after[to] ?? [:])
            let changed = Set(was.keys).union(now.keys).filter { was[$0] != now[$0] }.sorted()
            if changed.isEmpty { continue }
            found[to] = changed.map {
                ($0 * BarCheck.parts, .word(from: was[$0], to: now[$0]), nil)
            }
        }
        return found
    }

    /// The text of the lyrics counts notes, so it changes when notes do though every word stays
    /// where it was.
    static func lyricsNeedALine(_ old: Reading, _ new: Reading) -> Bool {
        let (before, after) = (old.song.header.lyrics, new.song.header.lyrics)
        return before.trackChoice != after.trackChoice
            || before.lines.dropFirst() != after.lines.dropFirst()
            || old.song.lyricWords(track: old.track).isEmpty || old.measures == new.measures
    }

    // MARK: Settings

    /// Of the song and the track.
    static func songSettings(_ old: Reading, _ new: Reading, pairs: [BarPair]) -> [String] {
        let (before, after) = (old.song.header, new.song.header)
        var lines: [String] = []
        let texts: [(String, WritableKeyPath<SongHeader, String>)] = [
            ("Title", \.title), ("Subtitle", \.subtitle), ("Artist", \.artist),
            ("Album", \.album), ("Words by", \.words), ("Music by", \.music),
            ("Copyright", \.copyright), ("Tab by", \.tab), ("Instructions", \.instructions),
        ]
        var rest = before
        for (name, path) in texts {
            if before[keyPath: path] != after[keyPath: path] {
                lines.append("\(name): “\(before[keyPath: path])” → “\(after[keyPath: path])”")
            }
            rest[keyPath: path] = after[keyPath: path]
        }
        if before.tempo != after.tempo {
            lines.append("Tempo: \(before.tempo) → \(after.tempo) bpm")
        }

        let (track, other) = (old.song.tracks[old.track], new.song.tracks[new.track])
        var restOfTrack = track
        if track.name != other.name {
            lines.append("Track name: “\(track.name)” → “\(other.name)”")
        }
        if track.tuning != other.tuning {
            let names = [track, other].map {
                $0.openStrings.map { SongOverview.noteName(Int($0)) }.joined(separator: " ")
            }
            lines.append("Tuning: \(names[0]) → \(names[1])")
        }
        if track.capo != other.capo { lines.append("Capo: \(track.capo) → \(other.capo)") }
        (restOfTrack.name, restOfTrack.tuning) = (other.name, other.tuning)
        (restOfTrack.capo, restOfTrack.measures) = (other.capo, other.measures)
        if restOfTrack != other { lines.append("The track's sound or look changed") }

        lines += directions(old, new, pairs: pairs)
        (rest.tempo, rest.lyrics, rest.directions) = (after.tempo, after.lyrics, after.directions)
        if rest != after { lines.append("The song's page or sound settings changed") }
        return lines + otherTracks(old, new, pairs: pairs)
    }

    /// Coda, Segno… A sign that only moved along with its bar hasn't changed.
    private static func directions(
        _ old: Reading, _ new: Reading, pairs: [BarPair]
    ) -> [String] {
        let (before, after) = (old.song.header.directions, new.song.header.directions)
        return SongDirection.allCases.compactMap { sign in
            guard before.indices.contains(sign.rawValue), after.indices.contains(sign.rawValue)
            else { return nil }
            let (was, now) = (Int(before[sign.rawValue]), Int(after[sign.rawValue]))
            let moved = pairs.first { $0.before == was - 1 }.map { $0.after.map { $0 + 1 } ?? -1 }
            guard now != moved ?? was else { return nil }
            if was < 1 { return "\(sign.title): added at bar \(now)" }
            if now < 1 { return "\(sign.title): removed from bar \(was)" }
            return "\(sign.title): bar \(was) → bar \(now)"
        }
    }

    private static func otherTracks(
        _ old: Reading, _ new: Reading, pairs: [BarPair]
    ) -> [String] {
        let (before, after) = (old.song.tracks, new.song.tracks)
        guard before.count == after.count else {
            return ["Tracks: \(before.count) → \(after.count)"]
        }
        return before.indices.filter { $0 != old.track }.compactMap { index in
            var rest = before[index]
            rest.measures = after[index].measures
            let hasOtherBars = pairs.contains {
                guard let from = $0.before, let to = $0.after else { return false }
                let (from2, to2) = (before[index].measures, after[index].measures)
                return from2.indices.contains(from) && to2.indices.contains(to)
                    && from2[from] != to2[to]
            }
            guard rest != after[index] || hasOtherBars else { return nil }
            return "Track \(index + 1) (“\(after[index].name)”) changed"
        }
    }

    /// Of the bars, with those that change alike in one line. Also the bars to show for them: the
    /// first of a run, as the others only carry on.
    static func barSettings(
        _ old: Reading, _ new: Reading, pairs: [BarPair]
    ) -> (lines: [String], bars: Set<Int>) {
        var order: [String] = []
        var bars: [String: [Int]] = [:]
        for pair in pairs {
            guard let from = pair.before, let to = pair.after else { continue }
            for text in barSettings(old.song, from, new.song, to) {
                if bars[text] == nil { order.append(text) }
                bars[text, default: []].append(to)
            }
        }
        var shown: Set<Int> = []
        for all in bars.values { shown.formUnion(all.filter { !all.contains($0 - 1) }) }
        return (order.map { "\(barList(bars[$0] ?? [])): \($0)" }, shown)
    }

    private static func barSettings(
        _ old: Song, _ from: Int, _ new: Song, _ to: Int
    ) -> [String] {
        let (before, after) = (old.measureHeaders[from], new.measureHeaders[to])
        var lines: [String] = []
        switch (before.marker, after.marker) {
        case (nil, let marker?):
            lines.append("section “\(SongOverview.sectionName(marker))” added")
        case (let marker?, nil):
            lines.append("section “\(SongOverview.sectionName(marker))” removed")
        case (let was?, let now?) where was.title != now.title:
            let names = [was, now].map(SongOverview.sectionName)
            lines.append("section “\(names[0])” → “\(names[1])”")
        case (let was, let now) where was != now: lines.append("section colour changed")
        default: break
        }
        func add(_ name: String, _ values: [String]) {
            if values[0] != values[1] { lines.append("\(name)\(values[0]) → \(values[1])") }
        }
        add(
            "time signature ",
            [old.timeSignature(ofBar: from), new.timeSignature(ofBar: to)].map {
                "\($0.numerator)/\($0.denominator)"
            })
        add(
            "key ",
            [old.key(ofBar: from), new.key(ofBar: to)].map {
                SongOverview.keyName(sharps: Int($0.root), minor: $0.type == 1)
            })
        add("", [old.feel(ofBar: from), new.feel(ofBar: to)].map { $0.title.lowercased() })
        let signs: [(String, String?)] = [
            (
                "repeat start",
                verb(before.isRepeatOpen ? [1] : [], after.isRepeatOpen ? [1] : [])
            ),
            (
                "repeat end",
                verb([before.repeatClose].compactMap { $0 }, [after.repeatClose].compactMap { $0 })
            ),
            ("ending", before.repeatAlternative == after.repeatAlternative ? nil : "changed"),
            (
                "double bar",
                verb(before.hasDoubleBar ? [1] : [], after.hasDoubleBar ? [1] : [])
            ),
        ]
        return lines + signs.compactMap { name, verb in verb.map { "\(name) \($0)" } }
    }
}
