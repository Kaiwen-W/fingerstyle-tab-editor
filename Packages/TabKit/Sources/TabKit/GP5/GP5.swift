/// Reading and writing GP5 files.
public enum GP5 {
    /// The song header plus how many bars and tracks follow it.
    public struct HeaderRead: Equatable, Sendable {
        public var header: SongHeader
        public var measureCount: Int32
        public var trackCount: Int32
    }

    public static func readHeader(_ bytes: [UInt8]) throws(GP5Error) -> HeaderRead {
        var input = ByteReader(bytes)
        return try GP5HeaderCodec.read(&input)
    }

    public static func writeHeader(
        _ header: SongHeader,
        measureCount: Int32,
        trackCount: Int32
    ) throws(GP5Error) -> [UInt8] {
        var output = ByteWriter()
        try GP5HeaderCodec.write(
            header, measureCount: measureCount, trackCount: trackCount, to: &output)
        return output.bytes
    }
}
