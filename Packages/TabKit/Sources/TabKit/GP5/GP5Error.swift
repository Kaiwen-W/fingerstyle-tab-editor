/// Everything that can go wrong reading or writing a GP5 file. Offsets are byte positions in the file.
public enum GP5Error: Error, Equatable, CustomStringConvertible {
    case unexpectedEnd(offset: Int, needed: Int)
    case invalidLength(offset: Int, length: Int)
    case unencodableText(String)
    case textTooLong(String, limit: Int)
    case unsupportedVersion(String)
    case wrongCount(String, expected: Int, actual: Int)
    case valueOutOfRange(String, value: Int)
    case invalidValue(String, value: Int, offset: Int)
    case invalidSong(String)

    public var description: String {
        switch self {
        case .invalidValue(let what, let value, let offset):
            "unknown \(what) \(value) at byte \(offset)"
        case .invalidSong(let problem):
            "can't save: \(problem)"
        case .valueOutOfRange(let what, let value):
            "can't save: \(what) \(value) doesn't fit in the GP5 format"
        case .unsupportedVersion(let found):
            found.isEmpty
                ? "not a Guitar Pro 5.00/5.10 file"
                : "not a Guitar Pro 5.00/5.10 file (it says \"\(found)\")"
        case .wrongCount(let what, let expected, let actual):
            "can't save: GP5 needs exactly \(expected) \(what), the song has \(actual)"
        case .unexpectedEnd(let offset, let needed):
            "file ends too early: needed \(needed) more bytes at byte \(offset)"
        case .invalidLength(let offset, let length):
            "impossible count or length \(length) at byte \(offset) (the file is damaged or cut short)"
        case .unencodableText(let text):
            "GP5 can't store some characters in \"\(text)\" (use # and b for sharp and flat)"
        case .textTooLong(let text, let limit):
            "text is longer than GP5 allows here (\(limit) bytes): \"\(text)\""
        }
    }
}
