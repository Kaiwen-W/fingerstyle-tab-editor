import Foundation

/// The Go to box (⌘F): a number goes to a bar, words find sections.
public struct GoTo: Sendable {
    public enum Kind: Sendable, Equatable {
        case all, bars, sections, lyrics
    }

    public struct Result: Sendable, Equatable {
        public enum Kind: Sendable, Equatable {
            case bar, section
        }

        public var kind: Kind
        public var title: String
        /// Shown under the title: a bar's section.
        public var detail: String?
        /// 1-based.
        public var bar: Int

        public init(kind: Kind, title: String, detail: String?, bar: Int) {
            self.kind = kind
            self.title = title
            self.detail = detail
            self.bar = bar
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

    /// `title` names the song in messages ("Soft Spot has 89 bars").
    public init(song: Song, title: String) {
        self.title = title
        barCount = song.measureHeaders.count
        sections = song.measureHeaders.enumerated().compactMap { index, header in
            header.marker.map { (SongOverview.sectionName($0), index + 1) }
        }
    }

    /// What `query` finds. A plain number (or "bar 12") means a bar, except in sections only;
    /// words must all appear in a section's name, and names starting with the search come first.
    public func search(_ query: String, in kind: Kind) -> Outcome {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        let text = words.joined(separator: " ")
        let shown = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if kind == .lyrics {
            return Outcome(
                results: [],
                message: .init(text: "Searching lyrics isn’t available yet.", isProblem: false))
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
        guard matches.isEmpty else { return Outcome(results: matches) }
        let message =
            kind == .sections
            ? "No sections match “\(shown)”."
            : "Nothing matches “\(shown)”. Try a bar number or a section name."
        return Outcome(results: [], message: .init(text: message, isProblem: true))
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
