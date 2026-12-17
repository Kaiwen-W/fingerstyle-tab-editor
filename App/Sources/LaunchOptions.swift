import Foundation

/// Command-line flags the app understands. Anything else (Xcode and macOS add their own) is ignored.
///
///     --screenshot <path.png>   draw a window into a PNG, then quit
///     --appearance light|dark   force light or dark mode
///     --open <file.gp5>         with --screenshot: that song's window (or its error alert)
///     --recent <file.gp5>       with --screenshot: list this file in the Recent window
///                               instead of the real recent files (repeatable)
struct LaunchOptions: Equatable {
    enum Appearance: String {
        case light, dark
    }

    enum ParseError: Error, Equatable, CustomStringConvertible {
        case missingValue(String)
        case badAppearance(String)

        var description: String {
            switch self {
            case .missingValue(let flag): "\(flag) needs a value"
            case .badAppearance(let value): "unknown appearance '\(value)' (use light or dark)"
            }
        }
    }

    var screenshotURL: URL?
    var appearance: Appearance?
    var openURL: URL?
    var recentURLs: [URL] = []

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
            default:
                break
            }
            index += 1
        }
        return options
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
