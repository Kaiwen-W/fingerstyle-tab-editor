import Foundation

/// A small JSON value used to compare our reading of a file with PyGuitarPro's.
public enum JSONValue: Equatable, Sendable, Codable {
    case null
    case bool(Bool)
    case number(Int)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public subscript(key: String) -> JSONValue {
        if case .object(let members) = self, let value = members[key] { value } else { .null }
    }

    /// One line per difference, e.g. `pageSetup.width: ours 210, reference 216`.
    public func differences(from reference: JSONValue, path: String = "") -> [String] {
        switch (self, reference) {
        case (.object(let ours), .object(let theirs)):
            return Set(ours.keys).union(theirs.keys).sorted().flatMap { key -> [String] in
                let location = path.isEmpty ? key : "\(path).\(key)"
                switch (ours[key], theirs[key]) {
                case (let a?, let b?): return a.differences(from: b, path: location)
                case (.some, nil): return ["\(location): only in ours"]
                default: return ["\(location): only in reference"]
                }
            }
        case (.array(let ours), .array(let theirs)):
            let count =
                ours.count == theirs.count
                ? [] : ["\(path): \(ours.count) items in ours, \(theirs.count) in reference"]
            return count
                + zip(ours, theirs).enumerated().flatMap { index, pair in
                    pair.0.differences(from: pair.1, path: "\(path)[\(index)]")
                }
        default:
            return self == reference
                ? [] : ["\(path): ours \(self.brief), reference \(reference.brief)"]
        }
    }

    private var brief: String {
        switch self {
        case .null: "null"
        case .bool(let value): "\(value)"
        case .number(let value): "\(value)"
        case .string(let value): value.debugDescription
        case .array(let items): "[\(items.count) items]"
        case .object(let members): "{\(members.count) keys}"
        }
    }

    /// Indented JSON with sorted keys.
    public func prettyPrinted() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self) else { return "null" }
        return String(decoding: data, as: UTF8.self)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let items): try container.encode(items)
        case .object(let members): try container.encode(members)
        }
    }
}
