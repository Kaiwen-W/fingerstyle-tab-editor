import Foundation
import TabKit

let usage = """
    usage: tabtool dump <file.gp5>   what the file contains, in plain text
           tabtool json <file.gp5>   our reading as JSON (compare with `scripts/pygp json`)
    """

func fail(_ message: String, code: Int32) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count == 2, ["dump", "json"].contains(arguments[0]) else {
    fail(usage, code: 2)
}
let (command, path) = (arguments[0], arguments[1])

let bytes: [UInt8]
do {
    bytes = Array(try Data(contentsOf: URL(fileURLWithPath: path)))
} catch {
    fail("error: can't open \(path): \(error.localizedDescription)", code: 1)
}

do {
    let read = try GP5.readHeader(bytes)
    switch command {
    case "dump": print(TextDump.header(read))
    default: print(ReferenceJSON.document(read).prettyPrinted())
    }
} catch {
    fail("error: \(path): \(error)", code: 1)
}
