import Foundation

/// The two things the assistant can do to a copy of the song (S9.2): `edit_song`, a list of
/// commands, and `rewrite_bars`. Neither touches the song it is given, nor any file.
public enum AssistantTools {
    public struct Answer: Equatable, Sendable {
        /// The copy as it is now.
        public var song: Song
        /// What the assistant is told: what was done or refused, then the changed bars.
        public var text: String
    }

    private static let mostCommands = 500
    /// How many changed bars are sent back: all of a long song would cost more than it tells.
    private static let mostBars = 8

    private struct Commands: Decodable { var commands: [AssistantCommand] }
    private struct Rewrites: Decodable { var bars: [BarRewrite] }

    /// `arguments` is JSON, as the model wrote it.
    public static func run(
        _ name: String, arguments: String, on song: Song, track: Int
    ) -> Answer {
        do throws(AssistantRefusal) {
            guard BarText.isGuitar(track, in: song) else {
                throw AssistantRefusal("only a six-string guitar track can be changed")
            }
            switch name {
            case "edit_song":
                let commands = try read(Commands.self, from: arguments).commands
                guard commands.count <= mostCommands else {
                    throw AssistantRefusal(
                        "\(commands.count) commands are too many: at most \(mostCommands) in one "
                            + "call. One command can cover many bars.")
                }
                var runner = AssistantCommandRunner(song: song, track: track)
                let lines = commands.enumerated().map { "\($0 + 1). \(runner.run($1))" }
                let after = runner.editor.song
                return answer(
                    lines + lostWords(from: song, to: after, track: track), after, from: song,
                    track: track)
            case "rewrite_bars":
                let bars = try read(Rewrites.self, from: arguments).bars
                let result = try BarText.rewrite(bars, in: song, track: track)
                return answer(result.lost, result.song, from: song, track: track)
            default: throw AssistantRefusal("there is no tool called \(name)")
            }
        } catch { return Answer(song: song, text: "REFUSED, nothing changed: \(error)") }
    }

    /// Why an edited copy can't be offered to the player; nil when it can. A bar has to be full
    /// (or be as it was), only this track may have changed, and the file has to come back equal.
    public static func problem(
        with after: Song, madeFrom before: Song, track: Int
    ) -> String? {
        var rest = after
        rest.header.lyrics = before.header.lyrics
        guard before.tracks.indices.contains(track), after.tracks.indices.contains(track) else {
            return "The track isn't there."
        }
        rest.tracks[track].measures = before.tracks[track].measures
        guard rest == before else { return "Something outside this track's notes changed." }
        let unfilled = unfilledBars(after, from: before, track: track)
        guard unfilled.isEmpty else { return unfilled.joined(separator: " ") }
        guard let bytes = try? GP5.write(after), (try? GP5.read(bytes)) == after else {
            return "The edited song can't be saved as a GP5 file."
        }
        return nil
    }

    // MARK: The answer

    private static func answer(
        _ lines: [String], _ after: Song, from before: Song, track: Int
    ) -> Answer {
        guard after != before else {
            let nothing = "NOTHING CHANGED: the song is exactly as it was before this call."
            return Answer(song: before, text: (lines + [nothing]).joined(separator: "\n"))
        }
        let (old, new) = (before.tracks[track].measures, after.tracks[track].measures)
        let changed = new.indices.filter { !old.indices.contains($0) || old[$0] != new[$0] }
        var lines = lines + unfilledBars(after, from: before, track: track)
        lines += changed.prefix(mostBars).map {
            SongText.bars(($0 + 1)...($0 + 1), of: after, track: track)
        }
        let more = changed.dropFirst(mostBars)
        if !more.isEmpty {
            lines.append(
                "\(more.count) more \(more.count == 1 ? "bar" : "bars") changed: "
                    + "\(ranges(Array(more)))")
        }
        return Answer(song: after, text: lines.joined(separator: "\n"))
    }

    private static func unfilledBars(_ after: Song, from before: Song, track: Int) -> [String] {
        let old = BarCheck(song: before, track: track).problems
        let new = BarCheck(song: after, track: track).problems
        return new.sorted { $0.key < $1.key }.flatMap { bar, problems in
            problems.filter { old[bar]?.contains($0) != true }.map {
                "NOT RIGHT YET: bar \(bar + 1) \(BarText.voices[$0.voice]): \($0.text)."
            }
        }
    }

    /// A word goes when its note does. The words are in the song's lyrics, not in its bars.
    private static func lostWords(from before: Song, to after: Song, track: Int) -> [String] {
        let old = before.lyricWords(track: track)
        let new = after.lyricWords(track: track).map(\.text)
        return new.difference(from: old.map(\.text)).removals.compactMap { change in
            guard case .remove(let offset, let word, _) = change else { return nil }
            let note = old[offset].note
            let signature = before.timeSignature(ofBar: note.bar)
            let place = WrittenBeat.place(note.tick * BarCheck.parts, in: signature)
            return "bar \(note.bar + 1) beat \(place): the word “\(word)” went with its note"
        }
    }

    /// "bar 7", "bars 7, 20, 33–35", from indexes.
    static func barList(_ bars: [Int]) -> String {
        (bars.count == 1 ? "bar " : "bars ") + ranges(bars)
    }

    private static func ranges(_ bars: [Int]) -> String {
        var runs: [ClosedRange<Int>] = []
        for bar in bars {
            if let last = runs.last, last.upperBound == bar - 1 {
                runs[runs.count - 1] = last.lowerBound...bar
            } else {
                runs.append(bar...bar)
            }
        }
        return runs.map { run in
            run.count == 1 ? "\(run.lowerBound + 1)" : "\(run.lowerBound + 1)–\(run.upperBound + 1)"
        }.joined(separator: ", ")
    }

    // MARK: Reading the call

    private static func read<Value: Decodable>(
        _ type: Value.Type, from arguments: String
    ) throws(AssistantRefusal) -> Value {
        do {
            return try JSONDecoder().decode(type, from: Data(arguments.utf8))
        } catch let error as DecodingError {
            throw AssistantRefusal(message(for: error))
        } catch { throw AssistantRefusal("the arguments can't be read as JSON") }
    }

    private static func message(for error: DecodingError) -> String {
        func place(_ path: [any CodingKey]) -> String {
            path.map { $0.intValue.map { "\($0 + 1)" } ?? $0.stringValue }.joined(separator: " ")
        }
        switch error {
        case .keyNotFound(let key, let context):
            let name = place(context.codingPath)
            return "\(key.stringValue) is missing" + (name.isEmpty ? "" : " in \(name)")
        case .typeMismatch(_, let context), .valueNotFound(_, let context):
            return "\(place(context.codingPath)) has the wrong kind of value"
        default: return "the arguments can't be read as JSON"
        }
    }
}
