import Foundation
import TabKit
import TabRender

let usage = """
    usage: tabtool dump <file.gp5>                          what the file contains, in plain text
           tabtool json <file.gp5>                          our reading as JSON (compare with `scripts/pygp json`)
           tabtool events <file.gp5>                        what playback plays, note by note
           tabtool events --bars <file.gp5>                 the bars in the order they are played
           tabtool events --played <file.gp5>               how the hands play them, with thumps and slaps
           tabtool sound <file.gp5> --out <out.wav> [--from <seconds>] [--seconds <n>]
                                                            what the app's guitar plays, without the
                                                            room (needs the SoundBanks folder)
           tabtool ai-text <file.gp5>                       the song as the AI assistant reads it
           tabtool ai-edit <file.gp5> --calls <calls.json> --out <out.gp5>
                                                            what the assistant's tool calls do to a copy:
                                                            [{"name": "edit_song", "arguments": {…}}]
           tabtool changes <before.gp5> <after.gp5> [--json]
                                                            what is different: in short, then one by one
           tabtool ask <file.gp5> "<question>" [--bar <n> | --bars <a>-<b>] [--out <out.gp5>]
                          [--model <name>] [--local [<address>]] [--json]
                                                            ask the AI. GOES ONLINE: sends the song to
                                                            OpenAI with the key in OPENAI_API_KEY, or with
                                                            --local to a model server on this Mac only
           tabtool roundtrip <file.gp5> --out <out.gp5>     open, save to <out>, report IDENTICAL or differences
           tabtool roundtrip <file.gp5> --out <out.gp5> --edit
                                                            same, after a fixed set of test edits
           tabtool render <file.gp5> --out <folder> [--width <points>] [--dark]
                          [--notation]                      with the staff above the tab
                          [--dynamics]                      with dynamic letters
                          [--hits shapes|letters|words]     how thumps, knocks, golpes and nail snares look
                          [--rhythm under|split|numbers]    the first guitar track's tab as a PNG
                                                            (width 760 = the window at 100%)
           tabtool pdf <file.gp5> --out <out.pdf> [--notation] [--dynamics] [--rhythm under|split|numbers]
                          [--hits shapes|letters|words] [--sections newline|flow]         the same track on pages; sections start
                                                            a new line (as in the window) or run on
    """

func fail(_ message: String, code: Int32) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

func readBytes(_ path: String) -> [UInt8] {
    do {
        return Array(try Data(contentsOf: URL(fileURLWithPath: path)))
    } catch {
        fail("error: can't open \(path): \(error.localizedDescription)", code: 1)
    }
}

func save(_ bytes: [UInt8], to path: String) {
    let url = URL(fileURLWithPath: path)
    do {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(bytes).write(to: url)
    } catch {
        fail("error: can't write \(path): \(error.localizedDescription)", code: 1)
    }
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first, arguments.count >= 2 else { fail(usage, code: 2) }
let onlyBars = command == "events" && arguments[1] == "--bars"
let asPlayed = command == "events" && arguments[1] == "--played"
let hasOption = onlyBars || asPlayed
guard !hasOption || arguments.count == 3 else { fail(usage, code: 2) }
let path = arguments[hasOption ? 2 : 1]

switch command {
case "dump", "json":
    guard arguments.count == 2 else { fail(usage, code: 2) }
    do {
        let song = try GP5.read(readBytes(path))
        print(
            command == "dump" ? TextDump.song(song) : ReferenceJSON.document(song).prettyPrinted())
    } catch {
        fail("error: \(path): \(error)", code: 1)
    }

case "events":
    guard hasOption || arguments.count == 2 else { fail(usage, code: 2) }
    do {
        let song = try GP5.read(readBytes(path))
        if onlyBars {
            print(PlaybackOrder.text(song))
            break
        }
        let track = SongOverview(song, fileName: path).guitarTracks.first?.trackIndex ?? 0
        print(
            asPlayed
                ? PlaybackPerformance.text(song, track: track)
                : PlaybackEvents.text(song, track: track))
    } catch {
        fail("error: \(path): \(error)", code: 1)
    }

case "ai-text":
    guard arguments.count == 2 else { fail(usage, code: 2) }
    do {
        let song = try GP5.read(readBytes(path))
        guard let guitar = SongOverview(song, fileName: "").guitarTracks.first else {
            fail("error: \(path): no six-string guitar track", code: 1)
        }
        print(SongText.song(song, track: guitar.trackIndex))
    } catch {
        fail("error: \(path): \(error)", code: 1)
    }

case "changes":
    let isJSON = arguments.count == 4 && arguments[3] == "--json"
    guard arguments.count == 3 || isJSON else { fail(usage, code: 2) }
    do {
        let before = try GP5.read(readBytes(path))
        let after = try GP5.read(readBytes(arguments[2]))
        guard let guitar = SongOverview(before, fileName: "").guitarTracks.first else {
            fail("error: \(path): no six-string guitar track", code: 1)
        }
        let changes = SongChanges(before: before, after: after, track: guitar.trackIndex)
        if isJSON {
            print(AskCommand.json(AskCommand.object(changes)))
        } else {
            print(changes.isEmpty ? "Nothing changed" : changes.words.joined(separator: "\n"))
            let details = changes.notes.map(\.text) + changes.beats.map(\.text)
            if !details.isEmpty { print("\nOne by one:\n" + details.joined(separator: "\n")) }
        }
    } catch {
        fail("error: \(error)", code: 1)
    }

case "ask":
    guard let ask = AskCommand(Array(arguments.dropFirst(2))) else { fail(usage, code: 2) }
    do {
        let song = try GP5.read(readBytes(path))
        guard let guitar = SongOverview(song, fileName: "").guitarTracks.first else {
            fail("error: \(path): no six-string guitar track", code: 1)
        }
        if let after = try await ask.run(on: song, track: guitar.trackIndex), let out = ask.out {
            save(try GP5.write(after), to: out)
            FileHandle.standardError.write(Data("saved \(out)\n".utf8))
        }
    } catch let problem as AssistantProblem {
        fail(problem.message, code: 1)
    } catch {
        fail("error: \(error)", code: 1)
    }

case "ai-edit":
    guard arguments.count == 6, arguments[2] == "--calls", arguments[4] == "--out" else {
        fail(usage, code: 2)
    }
    do {
        let song = try GP5.read(readBytes(path))
        guard let guitar = SongOverview(song, fileName: "").guitarTracks.first else {
            fail("error: \(path): no six-string guitar track", code: 1)
        }
        let parsed = try JSONSerialization.jsonObject(with: Data(readBytes(arguments[3])))
        guard let calls = parsed as? [[String: Any]] else {
            fail("error: \(arguments[3]): not a list of tool calls", code: 1)
        }
        var edited = song
        for call in calls {
            guard let name = call["name"] as? String,
                let values = call["arguments"] as? [String: Any]
            else { fail("error: a call needs a name and arguments", code: 1) }
            let json = try JSONSerialization.data(withJSONObject: values)
            let answer = AssistantTools.run(
                name, arguments: String(decoding: json, as: UTF8.self), on: edited,
                track: guitar.trackIndex)
            edited = answer.song
            print(answer.text + "\n")
        }
        if let problem = AssistantTools.problem(
            with: edited, madeFrom: song, track: guitar.trackIndex)
        {
            fail("NOT SAVED: \(problem)", code: 1)
        }
        save(try GP5.write(edited), to: arguments[5])
        print("saved \(arguments[5])")
    } catch {
        fail("error: \(path): \(error)", code: 1)
    }

case "sound":
    do {
        try SoundCommand.run(Array(arguments.dropFirst(1)))
    } catch {
        fail("error: \(path): \(error)", code: 1)
    }

case "roundtrip":
    let options = Array(arguments.dropFirst(2))
    guard let outIndex = options.firstIndex(of: "--out"), outIndex + 1 < options.count,
        options.allSatisfy({ ["--out", "--edit"].contains($0) || $0 == options[outIndex + 1] })
    else { fail(usage, code: 2) }
    let out = options[outIndex + 1]
    let original = readBytes(path)
    do {
        var song = try GP5.read(original)
        if options.contains("--edit") {
            try WriterExercise.apply(to: &song)
            let written = try GP5.write(song)
            save(written, to: out)
            guard try GP5.read(written) == song else {
                fail("PROBLEM: \(out) doesn't reopen exactly as edited", code: 1)
            }
            print("EDITED and saved to \(out); it reopens exactly as edited")
        } else {
            let report = RoundTrip.report(original)
            save(try GP5.write(song), to: out)
            print(report)
            if !report.hasPrefix("IDENTICAL") { exit(1) }
        }
    } catch {
        fail("error: \(path): \(error)", code: 1)
    }

case "render":
    var options = Array(arguments.dropFirst(2))
    var folder: String?
    var width: Double = 760
    var dark = false
    var rhythm: RhythmStyle?
    var style = TabStyle.standard
    while let option = options.first {
        options.removeFirst()
        switch option {
        case "--dark": dark = true
        case "--notation": style.showNotation = true
        case "--dynamics": style.showDynamics = true
        case "--hits" where HitLook(rawValue: options.first ?? "") != nil:
            style.hitLook = HitLook(rawValue: options.removeFirst()) ?? style.hitLook
        case "--out" where !options.isEmpty: folder = options.removeFirst()
        case "--rhythm" where RhythmStyle(rawValue: options.first ?? "") != nil:
            rhythm = RhythmStyle(rawValue: options.removeFirst())
        case "--width" where Double(options.first ?? "").map({ $0 >= 100 }) == true:
            width = Double(options.removeFirst()) ?? width
        default: fail(usage, code: 2)
        }
    }
    guard let folder else { fail(usage, code: 2) }
    do {
        let song = try GP5.read(readBytes(path))
        let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        let track = SongOverview(song, fileName: name).guitarTracks.first?.trackIndex ?? 0
        let layout = TabLayout(
            song: song, track: track, width: width, style: style, rhythm: rhythm)
        guard
            let image = TabImage.render(
                layout, colors: dark ? .dark : .light,
                background: dark ? TabColors.darkBackground : TabColors.lightBackground),
            let png = TabImage.png(image)
        else { fail("error: \(path): nothing to draw", code: 1) }
        let suffix =
            (style.showNotation ? "-notation" : "") + (rhythm.map { "-" + $0.rawValue } ?? "")
            + (style.showDynamics ? "-dynamics" : "")
            + (style.hitLook == .shapes ? "" : "-" + style.hitLook.rawValue)
            + (dark ? "-dark" : "")
        let out = (folder as NSString).appendingPathComponent(name + suffix + ".png")
        save(Array(png), to: out)
        let bars = layout.lines.map(\.bars.count).reduce(0, +)
        print(
            "Saved \(out) (\(image.width) × \(image.height) px): \(layout.lines.count) lines, \(bars) bars"
        )
    } catch {
        fail("error: \(path): \(error)", code: 1)
    }

case "pdf":
    var options = Array(arguments.dropFirst(2))
    var out: String?
    var style = TabStyle.standard
    var rhythm = RhythmStyle.aboveAndBelow
    while let option = options.first {
        options.removeFirst()
        switch option {
        case "--notation": style.showNotation = true
        case "--dynamics": style.showDynamics = true
        case "--hits" where HitLook(rawValue: options.first ?? "") != nil:
            style.hitLook = HitLook(rawValue: options.removeFirst()) ?? style.hitLook
        case "--out" where !options.isEmpty: out = options.removeFirst()
        case "--rhythm" where RhythmStyle(rawValue: options.first ?? "") != nil:
            rhythm = RhythmStyle(rawValue: options.removeFirst()) ?? rhythm
        case "--sections" where ["newline", "flow"].contains(options.first ?? ""):
            style.sectionsStartLines = options.removeFirst() == "newline"
        default: fail(usage, code: 2)
        }
    }
    guard let out else { fail(usage, code: 2) }
    do {
        let song = try GP5.read(readBytes(path))
        let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        let overview = SongOverview(song, fileName: name)
        let pages = PageLayout(
            song: song, track: overview.guitarTracks.first?.trackIndex ?? 0, fileName: name,
            style: style, rhythm: rhythm)
        guard let pdf = PageDrawing.pdf(pages, title: overview.windowTitle) else {
            fail("error: \(path): can't make a PDF", code: 1)
        }
        save(Array(pdf), to: out)
        print("Saved \(out): \(pages.pages.count) pages, \(pages.music.lines.count) lines")
    } catch {
        fail("error: \(path): \(error)", code: 1)
    }

default:
    fail(usage, code: 2)
}
