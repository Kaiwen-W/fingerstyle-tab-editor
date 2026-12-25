import Foundation
import TabRender

/// Command-line flags the app understands. Anything else (Xcode and macOS add their own) is ignored.
///
///     --screenshot <path.png>   draw a window into a PNG, then quit
///     --appearance light|dark   force light or dark mode
///     --open <file.gp5>         with --screenshot: that song's window (or its error alert)
///     --recent <file.gp5>       with --screenshot: list this file in the Recent window
///                               instead of the real recent files (repeatable)
///     --zoom <percent>          with --open: zoom the tab (e.g. 150)
///     --jump <bar>              with --open: jump to this bar (1 = the first), as a section click does
///     --rhythm under|split|numbers  with --open: draw rhythm in that style (the saved setting
///                               is left alone)
///     --staff                   with --open or --new: the staff above the tab (the saved setting is
///                               left alone)
///     --sections newline|flow   with --open or --new: new sections on a new line (also without
///                               this) or running on (the saved setting is left alone)
///     --bar-lengths quiet|ruler with --open or --new: show bars that don't add up this way
///                               (the saved setting is left alone)
///     --new                     with --screenshot: a new song's window (as File › New makes)
///     --keys "right opt+right"  with --open or --new: press these keys in the song's window (after
///                               --zoom and --jump), then take the picture
///     --play <seconds>          with --open or --new: after the keys, as it looks while playing at
///                               this moment of the song, or of the loop (silently)
///     --practice                with --open or --new: with the practice controls open
///     --export                  with --open or --new: the Export as PDF box instead of the window
///                               (nothing is exported)
///     --ask <answers.json>      with --open or --new: Ask, after these questions got these saved
///                               answers (SavedAsk.swift; nothing goes online, no key is read)
struct LaunchOptions: Equatable {
    enum Appearance: String {
        case light, dark
    }

    enum ParseError: Error, Equatable, CustomStringConvertible {
        case missingValue(String)
        case badAppearance(String)
        case badNumber(String, String)
        case badRhythm(String)
        case badBarLengths(String)
        case badSections(String)
        case badKey(String)
        case badTime(String)

        var description: String {
            switch self {
            case .missingValue(let flag): "\(flag) needs a value"
            case .badAppearance(let value): "unknown appearance '\(value)' (use light or dark)"
            case .badNumber(let flag, let value):
                "\(flag) needs a whole number above 0, not '\(value)'"
            case .badRhythm(let value):
                "unknown rhythm style '\(value)' (use under, split or numbers)"
            case .badBarLengths(let value):
                "unknown bar length style '\(value)' (use quiet or ruler)"
            case .badSections(let value):
                "unknown sections style '\(value)' (use newline or flow)"
            case .badTime(let value): "--play needs a number of seconds, not '\(value)'"
            case .badKey(let name):
                "unknown key '\(name)' (use names like right, opt+left, cmd+down, tab or a "
                    + "single character)"
            }
        }
    }

    var screenshotURL: URL?
    var appearance: Appearance?
    var openURL: URL?
    var recentURLs: [URL] = []
    var zoomPercent: Int?
    var jumpBar: Int?
    var rhythm: RhythmStyle?
    var barLengths: BarLengthStyle?
    var showsStaff = false
    var sectionsRunOn = false
    var keys: [KeyStroke] = []
    var newSong = false
    var playSeconds: Double?
    var showsPracticeStrip = false
    var showsExportBox = false
    var askURL: URL?

    static func parse(_ arguments: [String]) throws(ParseError) -> LaunchOptions {
        var options = LaunchOptions()
        var index = arguments.startIndex
        while index < arguments.endIndex {
            let argument = arguments[index]
            switch argument {
            case "--screenshot":
                let path = try value(after: index, in: arguments, for: argument)
                options.screenshotURL = URL(fileURLWithPath: path)
                index += 1
            case "--appearance":
                let name = try value(after: index, in: arguments, for: argument)
                guard let appearance = Appearance(rawValue: name) else {
                    throw .badAppearance(name)
                }
                options.appearance = appearance
                index += 1
            case "--open":
                let path = try value(after: index, in: arguments, for: argument)
                options.openURL = URL(fileURLWithPath: path)
                index += 1
            case "--recent":
                let path = try value(after: index, in: arguments, for: argument)
                options.recentURLs.append(URL(fileURLWithPath: path))
                index += 1
            case "--zoom":
                options.zoomPercent = try number(after: index, in: arguments, for: argument)
                index += 1
            case "--jump":
                options.jumpBar = try number(after: index, in: arguments, for: argument)
                index += 1
            case "--rhythm":
                let name = try value(after: index, in: arguments, for: argument)
                guard let style = RhythmStyle(rawValue: name) else { throw .badRhythm(name) }
                options.rhythm = style
                index += 1
            case "--bar-lengths":
                let name = try value(after: index, in: arguments, for: argument)
                guard let style = BarLengthStyle(rawValue: name) else {
                    throw .badBarLengths(name)
                }
                options.barLengths = style
                index += 1
            case "--new":
                options.newSong = true
            case "--staff":
                options.showsStaff = true
            case "--sections":
                let name = try value(after: index, in: arguments, for: argument)
                guard ["newline", "flow"].contains(name) else { throw .badSections(name) }
                options.sectionsRunOn = name == "flow"
                index += 1
            case "--practice":
                options.showsPracticeStrip = true
            case "--export":
                options.showsExportBox = true
            case "--ask":
                let path = try value(after: index, in: arguments, for: argument)
                options.askURL = URL(fileURLWithPath: path)
                index += 1
            case "--play":
                let text = try value(after: index, in: arguments, for: argument)
                guard let seconds = Double(text), seconds >= 0, seconds.isFinite else {
                    throw .badTime(text)
                }
                options.playSeconds = seconds
                index += 1
            case "--keys":
                let text = try value(after: index, in: arguments, for: argument)
                let names = text.split(separator: " ").map(String.init)
                guard !names.isEmpty else { throw .missingValue(argument) }
                options.keys = try names.map { name throws(ParseError) in
                    guard let stroke = KeyStroke(name: name) else { throw .badKey(name) }
                    return stroke
                }
                index += 1
            default:
                break
            }
            index += 1
        }
        return options
    }

    /// A whole number above 0.
    private static func number(
        after index: Int,
        in arguments: [String],
        for flag: String
    ) throws(ParseError) -> Int {
        let text = try value(after: index, in: arguments, for: flag)
        guard let number = Int(text), number > 0 else { throw .badNumber(flag, text) }
        return number
    }

    private static func value(
        after index: Int,
        in arguments: [String],
        for flag: String
    ) throws(ParseError) -> String {
        let next = index + 1
        guard next < arguments.endIndex, !arguments[next].hasPrefix("--") else {
            throw .missingValue(flag)
        }
        return arguments[next]
    }
}
