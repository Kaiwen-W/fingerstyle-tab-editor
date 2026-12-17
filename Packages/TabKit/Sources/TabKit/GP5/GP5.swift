/// Reading and writing GP5 files.
public enum GP5 {
    /// Reads a whole GP5 file. Throws `GP5Error` (never crashes) on damaged or unsupported files.
    public static func read(_ bytes: [UInt8]) throws(GP5Error) -> Song {
        var input = ByteReader(bytes)
        let head = try GP5HeaderCodec.read(&input)
        let countsOffset = input.offset - 8
        guard head.measureCount >= 0 else {
            throw .invalidLength(offset: countsOffset, length: Int(head.measureCount))
        }
        guard head.trackCount >= 0 else {
            throw .invalidLength(offset: countsOffset + 4, length: Int(head.trackCount))
        }
        let measureHeaders = try GP5StructureCodec.readMeasureHeaders(
            count: Int(head.measureCount), &input)
        var (tracks, trailer) = try GP5StructureCodec.readTracks(
            count: Int(head.trackCount), version: head.header.version, &input)
        try GP5MeasureCodec.readMeasures(
            into: &tracks, barCount: measureHeaders.count, version: head.header.version, &input)
        return Song(
            header: head.header, measureHeaders: measureHeaders, tracks: tracks,
            trackListTrailer: trailer, trailingBytes: try input.readBytes(input.remaining))
    }

    public static func write(_ song: Song) throws(GP5Error) -> [UInt8] {
        var output = ByteWriter()
        try GP5HeaderCodec.write(
            song.header, measureCount: Int32(song.measureHeaders.count),
            trackCount: Int32(song.tracks.count), to: &output)
        try GP5StructureCodec.writeMeasureHeaders(song.measureHeaders, to: &output)
        try GP5StructureCodec.writeTracks(
            song.tracks, trailer: song.trackListTrailer, version: song.header.version, to: &output)
        try GP5MeasureCodec.writeMeasures(
            song.tracks, barCount: song.measureHeaders.count, version: song.header.version,
            to: &output)
        output.writeBytes(song.trailingBytes)
        return output.bytes
    }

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
