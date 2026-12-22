/// The bars in the order they are played: repeats, endings, D.S., D.C., Coda and Fine (S5.2).
///
/// After a jump back, repeats aren't played again and only the last ending is, up to the bar the
/// jump came from or the Coda; music heard for the first time after that repeats as usual.
public enum PlaybackOrder {
    /// The most bars ever played, so that a damaged file cannot ask for an endless song.
    static let limit = 20_000

    /// 0-based bar numbers.
    public static func bars(of song: Song) -> [Int] {
        var walk = Walk(song)
        return walk.run()
    }

    /// Bar numbers from 1, as they are played: "1 2 3 2 4".
    public static func text(_ song: Song) -> String {
        bars(of: song).map { "\($0 + 1)" }.joined(separator: " ")
    }
}

private struct Walk {
    private let headers: [MeasureHeader]
    private let signs: [SongDirection: Int]
    /// For a bar that begins an ending, the ending's last bar.
    private let endingEnds: [Int]

    private var bar = 0
    /// Where the repeated passage starts, and which time it is being played.
    private var start = 0
    private var pass = 1
    /// The last bar of the ending being played.
    private var endingEnd = -1
    /// After a jump back: the bar it came from, until it is reached again.
    private var replayEnd: Int?
    private var hasJumped = false
    /// After "al Coda": the bar to leave from and the bar to go to.
    private var coda: (from: Int, to: Int)?
    private var jumpsDone: Set<SongDirection> = []

    init(_ song: Song) {
        headers = song.measureHeaders
        var signs: [SongDirection: Int] = [:]
        for (sign, number) in zip(SongDirection.allCases, song.header.directions)
        where song.measureHeaders.indices.contains(Int(number) - 1) {
            signs[sign] = Int(number) - 1
        }
        self.signs = signs
        endingEnds = Self.endingEnds(song.measureHeaders)
    }

    /// An ending is a run of bars with the same numbers. When a file numbers only its first bar,
    /// it goes on to its repeat sign, unless something else begins before that.
    private static func endingEnds(_ headers: [MeasureHeader]) -> [Int] {
        var runEnds = Array(headers.indices)
        var signs = [Int?](repeating: nil, count: headers.count)
        for bar in headers.indices.reversed() {
            guard headers[bar].repeatClose == nil else {
                signs[bar] = bar
                continue
            }
            guard bar + 1 < headers.count, !headers[bar + 1].isRepeatOpen else { continue }
            let next = headers[bar + 1].repeatAlternative ?? 0
            if next == headers[bar].repeatAlternative ?? 0 { runEnds[bar] = runEnds[bar + 1] }
            if next == 0 { signs[bar] = signs[bar + 1] }
        }
        return runEnds.map { signs[$0] ?? $0 }
    }

    mutating func run() -> [Int] {
        var played: [Int] = []
        while bar < headers.count, played.count < PlaybackOrder.limit {
            if replayEnd == nil, headers[bar].isRepeatOpen, bar != start { beginPassage(at: bar) }
            if bar > endingEnd, isEnding(bar) {
                guard isEndingPlayed else {
                    bar = endingEnds[bar] + 1
                    continue
                }
                endingEnd = endingEnds[bar]
            }
            played.append(bar)
            if hasJumped, coda == nil, signs[.fine] == bar { break }
            if repeats() || goesToCoda() || jumps() { continue }
            if let end = replayEnd, bar >= end {
                (replayEnd, coda) = (nil, nil)
                beginPassage(at: bar + 1)
            }
            bar += 1
        }
        return played
    }

    private mutating func beginPassage(at bar: Int) { (start, pass, endingEnd) = (bar, 1, -1) }

    // MARK: Repeats and endings

    private func isEnding(_ bar: Int) -> Bool { (headers[bar].repeatAlternative ?? 0) != 0 }

    /// Another ending straight after the one that ends in `bar`.
    private func nextEnding(after bar: Int) -> Int? {
        let next = bar + 1
        guard next < headers.count, isEnding(next), !headers[next].isRepeatOpen else { return nil }
        return next
    }

    private func ending(_ bar: Int, isForPass pass: Int) -> Bool {
        pass <= 8 && (headers[bar].repeatAlternative ?? 0) & (1 << (pass - 1)) != 0
    }

    private var isEndingPlayed: Bool {
        replayEnd == nil
            ? ending(bar, isForPass: pass) : nextEnding(after: endingEnds[bar]) == nil
    }

    /// Goes back to the start of the passage, or leaves it when it has been played often enough.
    private mutating func repeats() -> Bool {
        guard replayEnd == nil else { return false }
        guard let count = headers[bar].repeatClose else {
            if bar == endingEnd { beginPassage(at: bar + 1) }
            return false
        }
        var later = nextEnding(after: bar)
        while let next = later, !ending(next, isForPass: pass + 1) {
            later = nextEnding(after: endingEnds[next])
        }
        guard pass < max(2, Int(count)) || later != nil else {
            beginPassage(at: bar + 1)
            return false
        }
        (bar, pass, endingEnd) = (start, pass + 1, -1)
        return true
    }

    // MARK: Jumps

    private mutating func goesToCoda() -> Bool {
        guard let coda, coda.from == bar else { return false }
        (self.coda, replayEnd, bar) = (nil, nil, coda.to)
        beginPassage(at: bar)
        return true
    }

    /// Each D.C. and D.S. is followed once.
    private mutating func jumps() -> Bool {
        for (sign, target, leave, land) in Self.jumpSigns
        where signs[sign] == bar && !jumpsDone.contains(sign) {
            guard let goal = target == nil ? 0 : target.flatMap({ signs[$0] }) else { continue }
            jumpsDone.insert(sign)
            hasJumped = true
            replayEnd = bar
            coda = nil
            if let from = leave.flatMap({ signs[$0] }), let to = land.flatMap({ signs[$0] }) {
                coda = (from, to)
            }
            bar = goal
            beginPassage(at: goal)
            return true
        }
        return false
    }

    /// The instruction, the sign it goes back to (nil: the beginning), and for "al Coda" the sign
    /// to leave from and the one to go to.
    private static let jumpSigns:
        [(SongDirection, target: SongDirection?, leave: SongDirection?, land: SongDirection?)] = [
            (.daCapo, nil, nil, nil), (.daCapoAlFine, nil, nil, nil),
            (.daCapoAlCoda, nil, .toCoda, .coda),
            (.daCapoAlDoubleCoda, nil, .toDoubleCoda, .doubleCoda),
            (.dalSegno, .segno, nil, nil), (.dalSegnoAlFine, .segno, nil, nil),
            (.dalSegnoAlCoda, .segno, .toCoda, .coda),
            (.dalSegnoAlDoubleCoda, .segno, .toDoubleCoda, .doubleCoda),
            (.dalSegnoSegno, .segnoSegno, nil, nil), (.dalSegnoSegnoAlFine, .segnoSegno, nil, nil),
            (.dalSegnoSegnoAlCoda, .segnoSegno, .toCoda, .coda),
            (.dalSegnoSegnoAlDoubleCoda, .segnoSegno, .toDoubleCoda, .doubleCoda),
        ]
}
