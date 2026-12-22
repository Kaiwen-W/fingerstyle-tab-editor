import Foundation

/// The Go to box (⌘F): a number goes to a bar, words find sections and lyrics.
public struct GoTo: Sendable {
    public enum Kind: Sendable, Equatable {
        case all, bars, sections, lyrics
    }

    public struct Result: Sendable, Equatable {
        public enum Kind: Sendable, Equatable {
            case bar, section, lyric
        }

        public var kind: Kind
        public var title: String
        /// Shown under the title: a bar's section.
        public var detail: String?
        /// 1-based.
        public var bar: Int
        /// The note a found word belongs to.
        public var note: LyricNote?

        public init(
            kind: Kind, title: String, detail: String?, bar: Int, note: LyricNote? = nil
        ) {
            self.kind = kind
            self.title = title
            self.detail = detail
            self.bar = bar
            self.note = note
        }
    }

    public struct Message: Sendable, Equatable {
        public var text: String
        /// A problem (nothing found) rather than a hint.
        public var isProblem: Bool

        public init(text: String, isProblem: Bool) {
            self.text = text
            self.isProblem = isProblem
        }
    }

    public struct Outcome: Sendable, Equatable {
        public var results: [Result]
        public var message: Message?

        public init(results: [Result], message: Message? = nil) {
            self.results = results
            self.message = message
        }
    }

    private let title: String
    private let barCount: Int
    /// In song order, with their 1-based bar.
    private let sections: [(name: String, bar: Int)]
    /// The lyrics' whole words ("re-mem-ber" is one), each with its first note.
    private let words: [(text: String, note: LyricNote)]
    /// The words as they are searched, with a space before each, and where each one starts.
    private let searchable: (text: String, starts: [Int])

    /// `title` names the song in messages ("Soft Spot has 89 bars").
    public init(song: Song, title: String) {
        self.title = title
        barCount = song.measureHeaders.count
        sections = song.measureHeaders.enumerated().compactMap { index, header in
            header.marker.map { (SongOverview.sectionName($0), index + 1) }
        }
        var words: [(text: String, note: LyricNote)] = []
        var isJoined = false
        for word in song.lyricTrack.map(song.lyricWords(track:)) ?? [] {
            if isJoined {
                words[words.count - 1].text += word.text
            } else {
                words.append((word.text, word.note))
            }
            isJoined = word.isJoined
        }
        self.words = words
        var text = ""
        var starts: [Int] = []
        for word in words {
            text += " "
            starts.append(text.count)
            text += Self.plain(word.text)
        }
        searchable = (text, starts)
    }

    /// What `query` finds. A plain number (or "bar 12") means a bar, except in sections only;
    /// words must all appear in a section's name, and names starting with the search come first.
    public func search(_ query: String, in kind: Kind) -> Outcome {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        let text = words.joined(separator: " ")
        let shown = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if kind == .lyrics {
            return lyrics(matching: query, shown: shown)
        }
        if text.isEmpty && kind != .sections {
            let hint =
                kind == .bars
                ? "Type a bar number from 1 to \(barCount)."
                : "Type a bar number or a section name."
            return Outcome(results: [], message: .init(text: hint, isProblem: false))
        }
        let number = Self.barNumber(words)
        if kind == .bars && number == nil {
            return Outcome(
                results: [],
                message: .init(text: "Type a bar number from 1 to \(barCount).", isProblem: true))
        }
        if let number, kind != .sections {
            guard (1...max(1, barCount)).contains(number), barCount > 0 else {
                let text = "\(title) has \(barCount) bars. Try a number from 1 to \(barCount)."
                return Outcome(results: [], message: .init(text: text, isProblem: true))
            }
            let section = sections.last { $0.bar <= number }?.name
            return Outcome(results: [
                .init(kind: .bar, title: "Bar \(number)", detail: section, bar: number)
            ])
        }
        let matches = sections.enumerated()
            .filter { _, section in words.allSatisfy { section.name.lowercased().contains($0) } }
            .sorted { first, second in
                let firstStarts = first.element.name.lowercased().hasPrefix(text)
                let secondStarts = second.element.name.lowercased().hasPrefix(text)
                return firstStarts != secondStarts ? firstStarts : first.offset < second.offset
            }
            .map {
                Result(kind: .section, title: $0.element.name, detail: nil, bar: $0.element.bar)
            }
        let sung = kind == .all ? lyrics(matching: query, shown: shown).results : []
        guard matches.isEmpty && sung.isEmpty else { return Outcome(results: matches + sung) }
        let message =
            kind == .sections
            ? "No sections match “\(shown)”."
            : "Nothing matches “\(shown)”. Try a bar number or a section name."
        return Outcome(results: [], message: .init(text: message, isProblem: true))
    }

    /// Every place these words are sung, in song order.
    private func lyrics(matching query: String, shown: String) -> Outcome {
        guard !words.isEmpty else {
            return Outcome(
                results: [], message: .init(text: "This song has no lyrics.", isProblem: false))
        }
        let wanted = query.split(whereSeparator: \.isWhitespace).map { Self.plain(String($0)) }
            .filter { !$0.isEmpty }.joined(separator: " ")
        guard !wanted.isEmpty else {
            return Outcome(
                results: [], message: .init(text: "Type words from the lyrics.", isProblem: false))
        }
        var found: [Int] = []
        for range in searchable.text.ranges(of: wanted) {
            let place = searchable.text.distance(
                from: searchable.text.startIndex, to: range.lowerBound)
            let word = (searchable.starts.firstIndex { $0 > place } ?? words.count) - 1
            if word >= 0, found.last != word { found.append(word) }
        }
        guard !found.isEmpty else {
            return Outcome(
                results: [], message: .init(text: "No lyrics match “\(shown)”.", isProblem: true))
        }
        return Outcome(
            results: found.map { index in
                Result(
                    kind: .lyric, title: context(from: index), detail: nil,
                    bar: words[index].note.bar + 1, note: words[index].note)
            })
    }

    /// The word and what is sung next, enough to tell one place from another.
    private func context(from index: Int) -> String {
        var text = words[index].text
        for word in words[(index + 1)...] {
            guard text.count + 1 + word.text.count <= 28 else { break }
            text += " " + word.text
        }
        return text
    }

    /// Without capitals, accents and the punctuation around a word.
    private static func plain(_ word: String) -> String {
        word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacing("’", with: "'")
            .trimmingCharacters(in: .alphanumerics.inverted)
    }

    /// "12" or "bar 12" (also "bar12").
    private static func barNumber(_ words: [String]) -> Int? {
        var joined = words.joined()
        if joined.hasPrefix("bar") { joined.removeFirst(3) }
        guard !joined.isEmpty, joined.allSatisfy(\.isASCII), joined.allSatisfy(\.isNumber) else {
            return nil
        }
        return Int(joined)
    }
}
