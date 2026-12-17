/// Writes GP5's building blocks. Text that GP5 can't hold (unknown characters, too long for its
/// field) is refused with `GP5Error` before anything is written, never silently altered.
public struct ByteWriter {
    public private(set) var bytes: [UInt8] = []

    public init() {}

    // MARK: Raw bytes

    public mutating func writeBytes(_ data: some Sequence<UInt8>) {
        bytes.append(contentsOf: data)
    }

    public mutating func writeZeros(_ count: Int) {
        bytes.append(contentsOf: repeatElement(0, count: count))
    }

    // MARK: Numbers (little-endian)

    public mutating func writeU8(_ value: UInt8) {
        bytes.append(value)
    }

    public mutating func writeI8(_ value: Int8) {
        writeU8(UInt8(bitPattern: value))
    }

    public mutating func writeBool(_ value: Bool) {
        writeU8(value ? 1 : 0)
    }

    public mutating func writeI16(_ value: Int16) {
        writeLittleEndian(UInt16(bitPattern: value))
    }

    public mutating func writeI32(_ value: Int32) {
        writeLittleEndian(UInt32(bitPattern: value))
    }

    public mutating func writeF64(_ value: Double) {
        writeLittleEndian(value.bitPattern)
    }

    private mutating func writeLittleEndian<T: FixedWidthInteger & UnsignedInteger>(_ value: T) {
        for index in 0..<MemoryLayout<T>.size {
            bytes.append(UInt8(truncatingIfNeeded: value >> (8 * index)))
        }
    }

    // MARK: Strings

    /// A 1-byte length, then the text zero-padded to a box of `count` bytes.
    public mutating func writeByteSizeString(_ text: String, count: Int) throws(GP5Error) {
        let encoded = try CP1252.encode(text)
        let limit = min(count, Int(UInt8.max))
        guard encoded.count <= limit else { throw .textTooLong(text, limit: limit) }
        writeU8(UInt8(encoded.count))
        writeBytes(encoded)
        writeZeros(count - encoded.count)
    }

    /// A 4-byte length, then the text.
    public mutating func writeIntSizeString(_ text: String) throws(GP5Error) {
        let encoded = try CP1252.encode(text)
        guard encoded.count <= Int(Int32.max) else {
            throw .textTooLong(text, limit: Int(Int32.max))
        }
        writeI32(Int32(encoded.count))
        writeBytes(encoded)
    }

    /// A 4-byte size (1 + text length), a 1-byte length, then the text.
    public mutating func writeIntByteSizeString(_ text: String) throws(GP5Error) {
        let encoded = try CP1252.encode(text)
        guard encoded.count <= Int(UInt8.max) else {
            throw .textTooLong(text, limit: Int(UInt8.max))
        }
        writeI32(Int32(encoded.count + 1))
        writeU8(UInt8(encoded.count))
        writeBytes(encoded)
    }
}
