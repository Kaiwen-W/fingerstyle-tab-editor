import Foundation
import Testing

@testable import TabKit

@Suite struct ByteIOTests {
    // MARK: Numbers

    @Test(arguments: [UInt8.min, 1, 127, UInt8.max])
    func unsignedByteRoundTrips(value: UInt8) throws {
        var writer = ByteWriter()
        writer.writeU8(value)
        var reader = ByteReader(writer.bytes)
        #expect(try reader.readU8() == value)
        #expect(reader.isAtEnd)
    }

    @Test(arguments: [Int8.min, -1, 0, Int8.max])
    func signedByteRoundTrips(value: Int8) throws {
        var writer = ByteWriter()
        writer.writeI8(value)
        var reader = ByteReader(writer.bytes)
        #expect(try reader.readI8() == value)
    }

    @Test(arguments: [Int16.min, -1, 0, 300, Int16.max])
    func shortRoundTrips(value: Int16) throws {
        var writer = ByteWriter()
        writer.writeI16(value)
        var reader = ByteReader(writer.bytes)
        #expect(try reader.readI16() == value)
    }

    @Test(arguments: [Int32.min, -1, 0, 70_000, Int32.max])
    func intRoundTrips(value: Int32) throws {
        var writer = ByteWriter()
        writer.writeI32(value)
        var reader = ByteReader(writer.bytes)
        #expect(try reader.readI32() == value)
    }

    @Test(arguments: [0.0, -1.5, 1e300])
    func doubleRoundTrips(value: Double) throws {
        var writer = ByteWriter()
        writer.writeF64(value)
        var reader = ByteReader(writer.bytes)
        #expect(try reader.readF64() == value)
    }

    @Test func numbersAreLittleEndian() {
        var writer = ByteWriter()
        writer.writeI16(0x0102)
        writer.writeI32(1)
        #expect(writer.bytes == [0x02, 0x01, 0x01, 0x00, 0x00, 0x00])
    }

    @Test func boolsAreOneByteAndAnyNonZeroByteIsTrue() throws {
        var writer = ByteWriter()
        writer.writeBool(true)
        writer.writeBool(false)
        #expect(writer.bytes == [1, 0])
        var reader = ByteReader([2, 0])
        #expect(try reader.readBool() == true)
        #expect(try reader.readBool() == false)
    }

    // MARK: The three string layouts

    @Test func byteSizeStringIsLengthThenPaddedBox() throws {
        var writer = ByteWriter()
        try writer.writeByteSizeString("abc", count: 5)
        #expect(writer.bytes == [3, 0x61, 0x62, 0x63, 0, 0])
        var reader = ByteReader(writer.bytes)
        #expect(try reader.readByteSizeString(count: 5) == "abc")
        #expect(reader.isAtEnd)
    }

    @Test func byteSizeStringIgnoresWhateverFillsThePadding() throws {
        var reader = ByteReader([3, 0x61, 0x62, 0x63, 0xFF, 0x7E, 0x99])
        #expect(try reader.readByteSizeString(count: 5) == "abc")
        #expect(reader.offset == 6)
    }

    @Test func intSizeStringIsIntLengthThenText() throws {
        var writer = ByteWriter()
        try writer.writeIntSizeString("hello")
        #expect(writer.bytes == [5, 0, 0, 0, 0x68, 0x65, 0x6C, 0x6C, 0x6F])
        var reader = ByteReader(writer.bytes)
        #expect(try reader.readIntSizeString() == "hello")
        #expect(reader.isAtEnd)
    }

    @Test func intByteSizeStringIsSizeThenLengthThenText() throws {
        var writer = ByteWriter()
        try writer.writeIntByteSizeString("hi")
        try writer.writeIntByteSizeString("")
        #expect(writer.bytes == [3, 0, 0, 0, 2, 0x68, 0x69, 1, 0, 0, 0, 0])
        var reader = ByteReader(writer.bytes)
        #expect(try reader.readIntByteSizeString() == "hi")
        #expect(try reader.readIntByteSizeString() == "")
        #expect(reader.isAtEnd)
    }

    @Test(arguments: RepoFiles.realExamples)
    func readsTheVersionStringOfTheRealFiles(path: String) throws {
        var reader = ByteReader(Array(try RepoFiles.data(path)))
        let version = try reader.readByteSizeString(count: 30)
        #expect(["FICHIER GUITAR PRO v5.00", "FICHIER GUITAR PRO v5.10"].contains(version))
        #expect(reader.offset == 31)
    }

    // MARK: Text encoding (cp1252)

    @Test func textUsesWindows1252() throws {
        var writer = ByteWriter()
        try writer.writeIntSizeString("Café – €’")
        #expect(
            Array(writer.bytes.dropFirst(4)) == [
                0x43, 0x61, 0x66, 0xE9, 0x20, 0x96, 0x20, 0x80, 0x92,
            ])
        var reader = ByteReader(writer.bytes)
        #expect(try reader.readIntSizeString() == "Café – €’")
    }

    @Test func everyByteValueSurvivesDecodeAndEncode() throws {
        let all = (0...255).map { UInt8($0) }
        #expect(try CP1252.encode(CP1252.decode(all)) == all)
    }

    @Test func decomposedAccentsAreStoredAsOneCharacter() throws {
        #expect(try CP1252.encode("e\u{301}") == [0xE9])
    }

    // MARK: Errors, never crashes

    @Test func readingPastTheEndThrowsWithTheOffset() {
        var reader = ByteReader([1, 2])
        #expect(throws: GP5Error.unexpectedEnd(offset: 0, needed: 4)) {
            try reader.readI32()
        }
    }

    @Test func skippingPastTheEndThrows() {
        var reader = ByteReader([1, 2, 3])
        #expect(throws: GP5Error.unexpectedEnd(offset: 0, needed: 10)) {
            try reader.skip(10)
        }
    }

    @Test func stringLongerThanTheRemainingDataThrows() {
        var reader = ByteReader([0xE8, 0x03, 0, 0, 0x61, 0x62, 0x63])  // claims 1,000 bytes
        #expect(throws: GP5Error.unexpectedEnd(offset: 4, needed: 1_000)) {
            try reader.readIntSizeString()
        }
    }

    @Test func absurdLengthThrowsWithoutAllocating() {
        var reader = ByteReader([0xFF, 0xFF, 0xFF, 0x7F])  // claims 2,147,483,647 bytes
        #expect(throws: GP5Error.unexpectedEnd(offset: 4, needed: Int(Int32.max))) {
            try reader.readIntSizeString()
        }
    }

    @Test func negativeLengthThrows() {
        var reader = ByteReader([0xFF, 0xFF, 0xFF, 0xFF])  // -1
        #expect(throws: GP5Error.invalidLength(offset: 0, length: -1)) {
            try reader.readIntSizeString()
        }
    }

    @Test func intByteSizeStringWithZeroSizeThrows() {
        var reader = ByteReader([0, 0, 0, 0, 0])
        #expect(throws: GP5Error.invalidLength(offset: 0, length: 0)) {
            try reader.readIntByteSizeString()
        }
    }

    @Test func textThatCannotBeStoredIsRefused() {
        var writer = ByteWriter()
        #expect(throws: GP5Error.unencodableText("F♯m")) {
            try writer.writeIntSizeString("F♯m")
        }
        #expect(writer.bytes.isEmpty)
    }

    @Test func textTooLongForItsBoxIsRefusedNotCut() {
        var writer = ByteWriter()
        #expect(throws: GP5Error.textTooLong("abcdef", limit: 5)) {
            try writer.writeByteSizeString("abcdef", count: 5)
        }
        #expect(throws: GP5Error.textTooLong(String(repeating: "x", count: 256), limit: 255)) {
            try writer.writeIntByteSizeString(String(repeating: "x", count: 256))
        }
        #expect(writer.bytes.isEmpty)
    }

    @Test func errorsReadClearly() {
        #expect(
            GP5Error.unexpectedEnd(offset: 1234, needed: 4).description
                == "file ends too early: needed 4 more bytes at byte 1234"
        )
    }
}
