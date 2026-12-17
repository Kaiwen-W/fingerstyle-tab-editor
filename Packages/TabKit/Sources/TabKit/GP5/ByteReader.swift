/// Reads GP5's building blocks from bytes. Every read checks the remaining length first,
/// so damaged files throw `GP5Error` instead of crashing, and absurd lengths never allocate.
public struct ByteReader {
    private let bytes: [UInt8]
    public private(set) var offset = 0

    public init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    public var isAtEnd: Bool { offset >= bytes.count }
    public var remaining: Int { bytes.count - offset }

    // MARK: Raw bytes

    public mutating func skip(_ count: Int) throws(GP5Error) {
        _ = try take(count)
    }

    public mutating func readBytes(_ count: Int) throws(GP5Error) -> [UInt8] {
        Array(try take(count))
    }

    private mutating func take(_ count: Int) throws(GP5Error) -> ArraySlice<UInt8> {
        guard count >= 0 else { throw .invalidLength(offset: offset, length: count) }
        guard count <= remaining else { throw .unexpectedEnd(offset: offset, needed: count) }
        defer { offset += count }
        return bytes[offset..<offset + count]
    }

    // MARK: Numbers (little-endian)

    public mutating func readU8() throws(GP5Error) -> UInt8 {
        try readLittleEndian(UInt8.self)
    }

    public mutating func readI8() throws(GP5Error) -> Int8 {
        Int8(bitPattern: try readU8())
    }

    /// Any non-zero byte is true, as Guitar Pro and PyGuitarPro read it.
    public mutating func readBool() throws(GP5Error) -> Bool {
        try readU8() != 0
    }

    public mutating func readI16() throws(GP5Error) -> Int16 {
        Int16(bitPattern: try readLittleEndian(UInt16.self))
    }

    public mutating func readI32() throws(GP5Error) -> Int32 {
        Int32(bitPattern: try readLittleEndian(UInt32.self))
    }

    public mutating func readF64() throws(GP5Error) -> Double {
        Double(bitPattern: try readLittleEndian(UInt64.self))
    }

    private mutating func readLittleEndian<T: FixedWidthInteger & UnsignedInteger>(
        _: T.Type
    ) throws(GP5Error) -> T {
        var value: T = 0
        for (index, byte) in try take(MemoryLayout<T>.size).enumerated() {
            value |= T(byte) << (8 * index)
        }
        return value
    }

    // MARK: Counts

    /// A 4-byte count of items that follow. Refused (before anything is allocated) when negative,
    /// or when the remaining bytes couldn't hold that many items of at least `minimumItemSize`.
    public mutating func readCount(minimumItemSize: Int) throws(GP5Error) -> Int {
        let start = offset
        let count = Int(try readI32())
        guard count >= 0, count <= remaining / max(minimumItemSize, 1) else {
            throw .invalidLength(offset: start, length: count)
        }
        return count
    }

    // MARK: Strings

    /// A 1-byte length, then a box of `count` bytes; the text is the first `length` of them.
    /// Whatever fills the rest of the box is padding and is ignored.
    public mutating func readByteSizeString(count: Int) throws(GP5Error) -> String {
        let length = Int(try readU8())
        return CP1252.decode(try take(count).prefix(length))
    }

    /// A 4-byte length, then that many bytes of text.
    public mutating func readIntSizeString() throws(GP5Error) -> String {
        let start = offset
        let count = Int(try readI32())
        guard count >= 0 else { throw .invalidLength(offset: start, length: count) }
        return CP1252.decode(try take(count))
    }

    /// A 4-byte size (1 + box size), then a byte-size string filling that box.
    public mutating func readIntByteSizeString() throws(GP5Error) -> String {
        let start = offset
        let size = Int(try readI32())
        guard size >= 1 else { throw .invalidLength(offset: start, length: size) }
        return try readByteSizeString(count: size - 1)
    }
}
