import Foundation

/// Windows-1252, the single-byte text encoding inside GP5 files.
///
/// The five byte values Windows-1252 leaves undefined (0x81, 0x8D, 0x8F, 0x90, 0x9D) map to the
/// matching control characters, as web browsers do, so every byte value reads and writes back unchanged.
public enum CP1252 {
    /// Characters for bytes 0x80–0x9F; every other byte is the Unicode scalar of the same value.
    private static let range80to9F: [UInt32] = [
        0x20AC, 0x0081, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021,
        0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x008D, 0x017D, 0x008F,
        0x0090, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
        0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x009D, 0x017E, 0x0178,
    ]

    private static let byteFor80to9F: [UInt32: UInt8] = Dictionary(
        uniqueKeysWithValues: range80to9F.enumerated().map { ($0.element, UInt8(0x80 + $0.offset)) }
    )

    public static func decode(_ bytes: some Sequence<UInt8>) -> String {
        var scalars = String.UnicodeScalarView()
        for byte in bytes {
            let value = (0x80...0x9F).contains(byte) ? range80to9F[Int(byte) - 0x80] : UInt32(byte)
            // Every table entry is a valid scalar, so this never falls back.
            scalars.append(Unicode.Scalar(value) ?? "?")
        }
        return String(scalars)
    }

    /// Refuses text containing characters Windows-1252 can't represent instead of altering it.
    public static func encode(_ text: String) throws(GP5Error) -> [UInt8] {
        var bytes: [UInt8] = []
        for scalar in text.precomposedStringWithCanonicalMapping.unicodeScalars {
            guard let byte = byte(for: scalar.value) else { throw .unencodableText(text) }
            bytes.append(byte)
        }
        return bytes
    }

    private static func byte(for value: UInt32) -> UInt8? {
        if value < 0x80 || (0xA0...0xFF).contains(value) {
            return UInt8(value)
        }
        return byteFor80to9F[value]
    }
}
