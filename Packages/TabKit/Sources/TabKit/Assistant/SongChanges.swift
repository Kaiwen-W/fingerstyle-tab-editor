/// What is different between two versions of a song (S9.3), worked out from the songs alone and
/// never from what the assistant says it did. For the comparison and its list in words.
public struct SongChanges: Equatable, Sendable {
    /// A bar that changed, by index in each song. One side is nil for an added or deleted bar.
    public struct BarPair: Hashable, Sendable {
        public var before: Int?
        public var after: Int?
    }

    /// A note as it sounds: struck once, with everything it is held for.
    public struct SoundingNote: Equatable, Sendable {
        /// 0-based, where it is struck.
        public var bar: Int
        /// 0 = melody, 1 = thumb.
        public var voice: Int
        /// Index into the voice's stored beats.
        public var beat: Int
        /// From the bar's start; a crotchet is 960.
        public var tick: Int
        /// 1 = highest.
        public var string: Int
        public var fret: Int
        /// In crotchets.
        public var length: Double
        /// Its own marks, not those of the whole beat.
        public var marks: Set<Technique>
        public var level: Dynamic
        public var fingers: [Technique.Hand: Finger]

        /// Exact places: ticks are rounded inside tuplets.
        var start = 0
        var units = 0
        var pitch = 0
        var details = Details()
    }

    /// Sizes and marks the set of techniques doesn't tell apart, part by part of a held note.
    struct Details: Equatable, Sendable {
        var bends: [Bend] = []
        var graces: [Grace] = []
        var harmonics: [Harmonic] = []
        var trills: [Trill] = []
        var tremolos: [Int8] = []
        var playedLength: Double?
    }

    public struct NoteChange: Equatable, Sendable {
        public enum Kind: Sendable {
            case added, removed, moved, fret, longer, shorter, marks, loudness, fingering
        }

        public var kinds: [Kind]
        /// nil for an added note.
        public var before: SoundingNote?
        /// nil for a removed one.
        public var after: SoundingNote?
        /// "Bar 4, beat 1: fret 0 on the E string rings longer: dotted crotchet → semibreve".
        public var text: String
    }

    public struct BeatChange: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case hit(GuitarHit, isAdded: Bool)
            case chord(from: String?, to: String?)
            case text(from: String?, to: String?)
            /// Of the whole beat: let ring, a strum…
            case mark(Technique, isAdded: Bool)
            /// Of the lyrics.
            case word(from: String?, to: String?)
            /// Something is stored differently that none of the others can name.
            case other
        }

        public var bar: BarPair
        public var tick: Int
        public var kind: Kind
        public var text: String
    }

    /// Those that changed, in the order of the song. Every change to a note or a beat is in one.
    public private(set) var bars: [BarPair] = []
    /// Not those of added and deleted bars.
    public private(set) var notes: [NoteChange] = []
    public private(set) var beats: [BeatChange] = []
    /// "Capo: 2 → 3", "Bar 9: section “Verse” added".
    public private(set) var settings: [String] = []
    /// All of it, with what belongs together in one line.
    public private(set) var words: [String] = []

    /// Only when the songs are equal.
    public var isEmpty: Bool { words.isEmpty }

    public init(before: Song, after: Song, track: Int) {
        guard before != after else { return }
        guard before.tracks.indices.contains(track), after.tracks.indices.contains(track) else {
            settings = [Self.unnamed]
            words = settings
            return
        }
        let old = Reading(before, track: track)
        let new = Reading(after, track: track)
        let pairs = BarMatching.pairs(old, new)
        var lines = Lines()

        settings = Self.songSettings(old, new, pairs: pairs)
        let (barSettings, changedBars) = Self.barSettings(old, new, pairs: pairs)
        settings += barSettings
        let sung = Self.words(old, new, pairs: pairs)
        if before.header.lyrics != after.header.lyrics, sung.isEmpty,
            Self.lyricsNeedALine(old, new)
        {
            settings.append("Lyrics changed")
        }

        for pair in pairs {
            guard let from = pair.before, let to = pair.after else {
                bars.append(pair)
                continue
            }
            let noteChanges = Self.notes(old.notes[from], new.notes[to]).map { change in
                NoteWording(change.before, change.after, bar: to, old: old, new: new)
            }
            var beatChanges =
                Self.beats(old.moments[from], new.moments[to]) + (sung[to] ?? [])
            let stored = Self.storedChanges(old.moments[from], new.moments[to])
            let isStoredTheSame = old.measures[from] == new.measures[to]
            if !isStoredTheSame, noteChanges.isEmpty, beatChanges.isEmpty, stored.isEmpty {
                beatChanges = [(0, .other, nil)]
            }
            for wording in noteChanges {
                notes.append(wording.change)
                for item in wording.items { lines.add(item) }
            }
            for (start, kind, name) in beatChanges {
                let item = Self.item(
                    kind, named: name, bar: to, place: new.place(start, inBar: to))
                beats.append(
                    BeatChange(
                        bar: pair, tick: start / BarCheck.parts, kind: kind, text: item.sentence))
                lines.add(item)
            }
            for (start, text) in stored {
                settings.append("Bar \(to + 1), beat \(new.place(start, inBar: to)): \(text)")
            }
            if !isStoredTheSame || !noteChanges.isEmpty || !beatChanges.isEmpty
                || changedBars.contains(to)
            {
                bars.append(pair)
            }
        }
        let added = pairs.filter { $0.before == nil }.compactMap(\.after)
        let deleted = pairs.filter { $0.after == nil }.compactMap(\.before)
        words = settings
        if !added.isEmpty { words.append(Self.barList(added) + " added") }
        if !deleted.isEmpty { words.append(Self.barList(deleted) + " deleted") }
        words += lines.sentences
        // Never "nothing changed" when something did.
        if words.isEmpty {
            settings = [Self.unnamed]
            words = settings
        }
    }

    private static let unnamed = "Something the tab doesn't show changed"
}
