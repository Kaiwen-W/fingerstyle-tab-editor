import Foundation

/// A note that can have a word: a newly played beat of the melody (S4.4).
public struct LyricNote: Equatable, Hashable, Sendable {
    /// 0-based.
    public var bar: Int
    /// Ticks from the bar's start.
    public var tick: Int
    /// The beat's highest string.
    public var string: Int
}

/// A word, or a part of a split one, under its note.
public struct LyricWord: Equatable, Sendable {
    public var text: String
    public var note: LyricNote
    /// A hyphen joins it to the next word.
    public var isJoined: Bool
    /// It is the first word of a line of the text.
    public var startsLine: Bool
}

/// Lyrics as GP5 stores them, one text for the song: each space, line break or `-` goes on to the
/// next note. (Which notes count, and what other apps misread: plan.md, S4.4.)
///
/// Places in the text are counted in UTF-16 units, as text views do.
public enum LyricText {
    /// What one note gets; an empty text is a skipped note.
    struct Syllable {
        var text = ""
        /// What stands between it and the last word before it.
        var gap = ""
        /// `-` follows it, and there is a word later on for it to join.
        var isJoined = false
    }

    private static func isSeparator(_ scalar: Unicode.Scalar) -> Bool {
        scalar == " " || scalar == "-" || scalar == "\n" || scalar == "\r"
    }

    private static func isSeparator(_ unit: UInt16) -> Bool {
        Unicode.Scalar(unit).map(isSeparator) == true
    }

    /// The first `skipped` notes come before the text's start.
    static func syllables(in text: String, skipping skipped: Int = 0) -> [Syllable] {
        var result = [Syllable](repeating: Syllable(), count: skipped)
        var word = String.UnicodeScalarView()
        var gap = String.UnicodeScalarView(repeatElement(" ", count: skipped))
        var lastWord: Int?
        func finish() {
            if !word.isEmpty {
                // Known only now: a hyphen joins a word only if another one follows.
                if let lastWord { result[lastWord].isJoined = gap.first == "-" }
                lastWord = result.count
                result.append(Syllable(text: String(word), gap: String(gap)))
                word = .init()
                gap = .init()
            } else {
                result.append(Syllable())
            }
        }
        for scalar in text.unicodeScalars {
            if isSeparator(scalar) {
                finish()
                gap.append(scalar)
            } else {
                word.append(scalar)
            }
        }
        finish()
        while result.last?.text.isEmpty == true { result.removeLast() }
        return result
    }

    /// The text for these notes' words. Never a hyphen before a space or at the end: MuseScore
    /// would repeat the word to the end of the song.
    static func text(for syllables: [Syllable]) -> String {
        var text = ""
        var last: Int?
        for (index, syllable) in syllables.enumerated() where !syllable.text.isEmpty {
            let count = index - (last ?? 0)
            let gap = String.UnicodeScalarView(
                syllable.gap.unicodeScalars.map { $0 == "-" ? " " : $0 == "\r" ? "\n" : $0 })
            if let last, syllables[last].isJoined, syllable.gap.hasPrefix("-") {
                text += String(repeating: "-", count: count)
            } else if gap.count == count {
                text += String(gap)
            } else if count > 0 {
                text += String(repeating: " ", count: count - 1) + (gap.contains("\n") ? "\n" : " ")
            }
            text += syllable.text
            last = index
        }
        return text
    }

    // MARK: Places in the text

    /// Which note (from 0) the word at a place in the text goes to.
    public static func noteIndex(in text: String, at offset: Int) -> Int {
        text.utf16.prefix(max(0, offset)).count(where: isSeparator)
    }

    /// Where that note's word starts; nil when the text ends before it.
    public static func offset(ofNote index: Int, in text: String) -> Int? {
        guard index > 0 else { return 0 }
        var left = index
        for (offset, unit) in text.utf16.enumerated() where isSeparator(unit) {
            left -= 1
            if left == 0 { return offset + 1 }
        }
        return nil
    }

    /// The word around a place in the text; empty between two spaces.
    public static func wordRange(in text: String, at offset: Int) -> Range<Int> {
        let units = Array(text.utf16)
        var (start, end) = (min(max(0, offset), units.count), min(max(0, offset), units.count))
        while start > 0, !isSeparator(units[start - 1]) { start -= 1 }
        while end < units.count, !isSeparator(units[end]) { end += 1 }
        return start..<end
    }

    // MARK: Typing and pasting

    /// The characters a GP5 file can't store, each once.
    public static func unstorable(in text: String) -> [Character] {
        var found: [Character] = []
        for character in text.precomposedStringWithCanonicalMapping
        where !found.contains(character) && (try? CP1252.encode(String(character))) == nil {
            found.append(character)
        }
        return found
    }

    /// Text from elsewhere, tidied so that its layout doesn't skip notes: one space between words,
    /// one break between lines, no lone dashes, and "re- mem-" at a line's end joined up.
    public static func cleaned(_ pasted: String) -> String {
        let lines = pasted.split(whereSeparator: \.isNewline).map { line in
            line.split(whereSeparator: \.isWhitespace).filter { !$0.allSatisfy { $0 == "-" } }
                .joined(separator: " ")
        }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
            .replacing("- ", with: "-").replacing("-\n", with: "-")
    }
}

// MARK: Reading

extension Song {
    /// The 0-based track the stored lyrics belong to; nil when there is none.
    var lyricTrack: Int? {
        let index = Int(header.lyrics.trackChoice) - 1
        return tracks.indices.contains(index) ? index : nil
    }

    var lyricLine: LyricLine {
        header.lyrics.lines.first ?? LyricLine(startingMeasure: 1, text: "")
    }

    /// The notes that words go under, in order: voice 1's beats whose notes are all newly played.
    public func lyricNotes(track: Int) -> [LyricNote] {
        var notes: [LyricNote] = []
        guard tracks.indices.contains(track) else { return notes }
        for (bar, measure) in tracks[track].measures.enumerated() {
            var tick = 0
            for beat in measure.voices.first?.beats ?? [] {
                if beat.takesWord {
                    let string = beat.notes.map(\.string).min() ?? 1
                    notes.append(LyricNote(bar: bar, tick: tick, string: string))
                }
                if beat.status != 0 { tick += beat.ticks }
            }
        }
        return notes
    }

    /// The first line of lyrics, one entry for each note that has a word.
    public func lyricWords(track: Int) -> [LyricWord] {
        guard track == lyricTrack, !lyricLine.text.isEmpty else { return [] }
        let notes = lyricNotes(track: track)
        return zip(syllables(notes: notes), notes).compactMap { syllable, note in
            guard !syllable.text.isEmpty else { return nil }
            return LyricWord(
                text: syllable.text, note: note, isJoined: syllable.isJoined,
                startsLine: syllable.gap.contains { $0.isNewline })
        }
    }

    /// The stored bar is where the text starts.
    func syllables(notes: [LyricNote]) -> [LyricText.Syllable] {
        let line = lyricLine
        guard !line.text.isEmpty else { return [] }
        let start = Int(line.startingMeasure) - 1
        return LyricText.syllables(
            in: line.text, skipping: notes.prefix { $0.bar < start }.count)
    }
}

extension Beat {
    var takesWord: Bool {
        status != 0 && status != 2 && !notes.isEmpty
            && notes.allSatisfy { $0.value?.isTie != true }
    }
}

// MARK: Words stay under their notes (1a)

/// While a song is edited, each melody beat carries its word along, so that it moves, is copied and
/// is deleted with the beat. The file has only the text, so this never makes two beats different.
struct CarriedWord: Equatable, Sendable {
    /// nil: a new note, which no word was given to yet. An empty text: a note without a word.
    var syllable: LyricText.Syllable?

    static func == (_: CarriedWord, _: CarriedWord) -> Bool { true }
}

extension Song {
    /// Puts the stored words on their beats, and takes them off every other beat.
    mutating func attachWords() {
        let owner = lyricLine.text.isEmpty ? nil : lyricTrack
        let syllables = owner.map { self.syllables(notes: lyricNotes(track: $0)) } ?? []
        var next = 0
        forEachBeat { track, voice, beat in
            guard track == owner, voice == 0, beat.takesWord else { return nil }
            defer { next += 1 }
            return next < syllables.count ? syllables[next] : LyricText.Syllable()
        }
    }

    /// Gives each beat the word `word` returns, writing only where something changes.
    private mutating func forEachBeat(
        _ word: (_ track: Int, _ voice: Int, _ beat: Beat) -> LyricText.Syllable?
    ) {
        for track in tracks.indices {
            for bar in tracks[track].measures.indices {
                for voice in tracks[track].measures[bar].voices.indices {
                    for index in tracks[track].measures[bar].voices[voice].beats.indices {
                        let beat = tracks[track].measures[bar].voices[voice].beats[index]
                        let new = word(track, voice, beat)
                        if new == nil && beat.word.syllable == nil { continue }
                        tracks[track].measures[bar].voices[voice].beats[index].word.syllable = new
                    }
                }
            }
        }
    }

    /// After an edit in `track`: rewrites the text if its words would no longer be under the beats
    /// that carry them. `before` is the song before the edit.
    mutating func keepWordsWithNotes(from before: Song, editing track: Int) {
        // Pasted notes can bring words to a song that has none.
        let isEmpty = header.lyrics.lines.allSatisfy(\.text.isEmpty)
        guard let owner = isEmpty ? track : lyricTrack, tracks.indices.contains(owner) else {
            return
        }
        let beats = tracks[owner].measures.flatMap { $0.voices.first?.beats ?? [] }
            .filter(\.takesWord)
        if lyricLine.text.isEmpty,
            beats.allSatisfy({ $0.word.syllable?.text.isEmpty ?? true })
        {
            attachWords()
            return
        }
        var wanted = beats.map { $0.word.syllable ?? LyricText.Syllable() }
        // Words that had no note go to new notes after all the others.
        let waiting = before.syllables(notes: before.lyricNotes(track: owner))
            .dropFirst(before.lyricNotes(track: owner).count)
        if !waiting.isEmpty {
            wanted.removeLast(beats.reversed().prefix { $0.word.syllable == nil }.count)
            wanted += waiting
        }
        let text = LyricText.text(for: wanted)
        if text != LyricText.text(for: syllables(notes: lyricNotes(track: owner))) {
            storeLyrics(text, track: owner)
        }
        attachWords()
    }

    /// Always from bar 1: MuseScore starts in the wrong place otherwise.
    mutating func storeLyrics(_ text: String, track: Int) {
        guard !header.lyrics.lines.isEmpty else { return }
        header.lyrics.lines[0] = LyricLine(startingMeasure: 1, text: text)
        if !text.isEmpty { header.lyrics.trackChoice = Int32(track + 1) }
    }
}

// MARK: The lyrics box

extension NoteEditor {
    /// Why the lyrics can't be written here.
    public func lyricsRefusal() -> String? {
        if let owner = song.lyricTrack, owner != track,
            song.header.lyrics.lines.contains(where: { !$0.text.isEmpty })
        {
            return "The words of this song are under the track “\(song.tracks[owner].name)”. "
                + "Choose that track to change them."
        }
        return song.lyricNotes(track: track).isEmpty
            ? "There are no melody notes to put words under yet." : nil
    }

    /// The song's words, and the place in them of the cursor's note (the next one when it isn't on
    /// a melody note). Spaces are added when the words end before it.
    public func lyricsText(at cursor: TabCursor) -> (text: String, offset: Int) {
        let notes = song.lyricNotes(track: track)
        var text = boxText(notes: notes)
        let index =
            notes.firstIndex { ($0.bar, $0.tick) >= (cursor.bar, cursor.tick) }
            ?? max(0, notes.count - 1)
        let missing = index - LyricText.noteIndex(in: text, at: text.utf16.count)
        if missing > 0 { text += String(repeating: " ", count: missing) }
        return (text, LyricText.offset(ofNote: index, in: text) ?? text.utf16.count)
    }

    private func boxText(notes: [LyricNote]) -> String {
        let line = song.lyricLine
        guard !line.text.isEmpty else { return "" }
        let skipped = notes.prefix { $0.bar < Int(line.startingMeasure) - 1 }.count
        // One line break for each character that goes to the next note.
        let breaks = line.text.unicodeScalars.map { $0 == "\r" ? "\n" : $0 }
        return String(repeating: " ", count: skipped) + String(String.UnicodeScalarView(breaks))
    }

    /// The song as it would be with these words, for showing them while they are typed.
    public func songWithLyrics(_ text: String) -> Song {
        let new = LyricText.text(
            for: LyricText.syllables(in: text.precomposedStringWithCanonicalMapping))
        let notes = song.lyricNotes(track: track)
        let old = LyricText.text(for: song.syllables(notes: notes))
        let isHere = new.isEmpty || song.lyricTrack == track
        guard new != old || !isHere else { return song }
        var changed = song
        changed.storeLyrics(new, track: track)
        changed.attachWords()
        return changed
    }

    /// How many words come after the last melody note.
    public func wordsWithoutNotes(in text: String) -> Int {
        LyricText.syllables(in: text).dropFirst(song.lyricNotes(track: track).count)
            .count { !$0.text.isEmpty }
    }

    /// Saves the box's text as one step. `before` is where the cursor was when the box was opened.
    public mutating func setLyrics(
        _ text: String, from before: TabCursor, at cursor: TabCursor
    ) -> EditOutcome {
        stopTyping()
        if let message = lyricsRefusal() { return refuse(message, at: before) }
        let letters = LyricText.unstorable(in: text)
        guard letters.isEmpty else {
            return refuse(LyricText.cannotStore(letters), at: cursor)
        }
        let changed = songWithLyrics(text)
        guard changed.header != song.header else {
            return EditOutcome(song: song, cursor: cursor, changed: false)
        }
        let action =
            song.lyricLine.text.isEmpty
            ? "Add" : changed.lyricLine.text.isEmpty ? "Remove" : "Change"
        store("\(action) Lyrics", after: changed, cursorBefore: before, cursorAfter: cursor)
        return EditOutcome(song: song, cursor: cursor, changed: true)
    }
}

extension LyricText {
    /// "A GP5 file can’t store “和” or “弦”."
    public static func cannotStore(_ letters: [Character]) -> String {
        "A GP5 file can’t store \(letters.map { "“\($0)”" }.joined(separator: " or "))."
    }
}
