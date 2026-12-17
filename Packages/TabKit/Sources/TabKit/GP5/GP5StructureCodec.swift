/// Reads and writes bar headers and tracks (between the song header and the notes).
/// Field order follows PyGuitarPro's GP5 reader (gp5.py `readMeasureHeader`, `readTrack`).
enum GP5StructureCodec {
    // MARK: Bar headers

    static func readMeasureHeaders(count: Int, _ input: inout ByteReader) throws(GP5Error)
        -> [MeasureHeader]
    {
        var headers: [MeasureHeader] = []
        for index in 0..<count {
            var header = MeasureHeader()
            if index > 0 {
                header.blankBefore = try input.readU8()
            }
            let flags = try input.readU8()
            if flags & 0x01 != 0 { header.numerator = try input.readI8() }
            if flags & 0x02 != 0 { header.denominator = try input.readI8() }
            header.isRepeatOpen = flags & 0x04 != 0
            if flags & 0x08 != 0 { header.repeatClose = try input.readI8() }
            if flags & 0x20 != 0 {
                header.marker = Marker(
                    title: try input.readIntByteSizeString(), color: try readColor(&input))
            }
            if flags & 0x40 != 0 {
                header.keyChange = KeyChange(root: try input.readI8(), type: try input.readI8())
            }
            if flags & 0x10 != 0 { header.repeatAlternative = try input.readU8() }
            header.hasDoubleBar = flags & 0x80 != 0
            if flags & 0x03 != 0 { header.beams = try input.readBytes(4) }
            if flags & 0x10 == 0 { header.blankAfter = try input.readU8() }
            header.tripletFeel = try input.readU8()
            headers.append(header)
        }
        return headers
    }

    static func writeMeasureHeaders(_ headers: [MeasureHeader], to output: inout ByteWriter)
        throws(GP5Error)
    {
        for (index, header) in headers.enumerated() {
            if index > 0 {
                output.writeU8(header.blankBefore)
            }
            var flags: UInt8 = 0
            if header.numerator != nil { flags |= 0x01 }
            if header.denominator != nil { flags |= 0x02 }
            if header.isRepeatOpen { flags |= 0x04 }
            if header.repeatClose != nil { flags |= 0x08 }
            if header.repeatAlternative != nil { flags |= 0x10 }
            if header.marker != nil { flags |= 0x20 }
            if header.keyChange != nil { flags |= 0x40 }
            if header.hasDoubleBar { flags |= 0x80 }
            output.writeU8(flags)
            if let numerator = header.numerator { output.writeI8(numerator) }
            if let denominator = header.denominator { output.writeI8(denominator) }
            if let repeatClose = header.repeatClose { output.writeI8(repeatClose) }
            if let marker = header.marker {
                try output.writeIntByteSizeString(marker.title)
                writeColor(marker.color, to: &output)
            }
            if let key = header.keyChange {
                output.writeI8(key.root)
                output.writeI8(key.type)
            }
            if let alternative = header.repeatAlternative { output.writeU8(alternative) }
            if flags & 0x03 != 0 {
                try requireCount(header.beams.count, 4, "beam groups")
                output.writeBytes(header.beams)
            }
            if header.repeatAlternative == nil { output.writeU8(header.blankAfter) }
            output.writeU8(header.tripletFeel)
        }
    }

    // MARK: Tracks

    static func readTracks(
        count: Int,
        version: GP5Version,
        _ input: inout ByteReader
    ) throws(GP5Error) -> (tracks: [Track], trailer: [UInt8]) {
        let isV500 = version == .v500
        var tracks: [Track] = []
        for index in 0..<count {
            let blankBefore = index == 0 || isV500 ? try input.readU8() : 0
            let flags = try input.readU8()
            let name = try input.readByteSizeString(count: 40)
            let stringCount = try input.readI32()
            var tuning: [Int32] = []
            for _ in 0..<7 {
                tuning.append(try input.readI32())
            }
            let port = try input.readI32()
            let channel = try input.readI32()
            let effectChannel = try input.readI32()
            let fretCount = try input.readI32()
            let capo = try input.readI32()
            let color = try readColor(&input)
            let settingsFlags = try input.readI16()
            let autoAccentuation = try input.readU8()
            let bank = try input.readU8()
            let humanize = try input.readU8()
            let clefTranspose = try input.readI32()
            let clefTransposeSecondary = try input.readI32()
            let unknown = try input.readI32()
            let reserved = try input.readBytes(12)
            var rse = TrackRSE(
                instrument: try input.readI32(), unknown: try input.readI32(),
                soundBank: try input.readI32(), effectNumber: 0
            )
            if isV500 {
                rse.effectNumber = Int32(try input.readI16())
                rse.blank = try input.readU8()
            } else {
                rse.effectNumber = try input.readI32()
                for _ in 0..<4 {
                    rse.equalizer.append(try input.readI8())
                }
                rse.effect = try input.readIntByteSizeString()
                rse.effectCategory = try input.readIntByteSizeString()
            }
            tracks.append(
                Track(
                    blankBefore: blankBefore, flags: flags, name: name, stringCount: stringCount,
                    tuning: tuning, port: port, channel: channel, effectChannel: effectChannel,
                    fretCount: fretCount, capo: capo, color: color, settingsFlags: settingsFlags,
                    autoAccentuation: autoAccentuation, bank: bank, humanize: humanize,
                    clefTranspose: clefTranspose, clefTransposeSecondary: clefTransposeSecondary,
                    unknown: unknown, reserved: reserved, rse: rse
                ))
        }
        let trailer = try input.readBytes(isV500 ? 2 : 1)
        return (tracks, trailer)
    }

    static func writeTracks(
        _ tracks: [Track],
        trailer: [UInt8],
        version: GP5Version,
        to output: inout ByteWriter
    ) throws(GP5Error) {
        let isV500 = version == .v500
        for (index, track) in tracks.enumerated() {
            if index == 0 || isV500 {
                output.writeU8(track.blankBefore)
            }
            output.writeU8(track.flags)
            try output.writeByteSizeString(track.name, count: 40)
            output.writeI32(track.stringCount)
            try requireCount(track.tuning.count, 7, "tuning slots")
            for pitch in track.tuning {
                output.writeI32(pitch)
            }
            for number in [
                track.port, track.channel, track.effectChannel, track.fretCount, track.capo,
            ] {
                output.writeI32(number)
            }
            writeColor(track.color, to: &output)
            output.writeI16(track.settingsFlags)
            output.writeU8(track.autoAccentuation)
            output.writeU8(track.bank)
            output.writeU8(track.humanize)
            output.writeI32(track.clefTranspose)
            output.writeI32(track.clefTransposeSecondary)
            output.writeI32(track.unknown)
            try requireCount(track.reserved.count, 12, "reserved track bytes")
            output.writeBytes(track.reserved)
            output.writeI32(track.rse.instrument)
            output.writeI32(track.rse.unknown)
            output.writeI32(track.rse.soundBank)
            if isV500 {
                guard let effectNumber = Int16(exactly: track.rse.effectNumber) else {
                    throw .valueOutOfRange("RSE effect number", value: Int(track.rse.effectNumber))
                }
                output.writeI16(effectNumber)
                output.writeU8(track.rse.blank)
            } else {
                output.writeI32(track.rse.effectNumber)
                try requireCount(track.rse.equalizer.count, 4, "track equalizer bands")
                for band in track.rse.equalizer {
                    output.writeI8(band)
                }
                try output.writeIntByteSizeString(track.rse.effect)
                try output.writeIntByteSizeString(track.rse.effectCategory)
            }
        }
        try requireCount(trailer.count, isV500 ? 2 : 1, "bytes after the track list")
        output.writeBytes(trailer)
    }

    // MARK: Shared

    static func readColor(_ input: inout ByteReader) throws(GP5Error) -> Color {
        Color(
            red: try input.readU8(), green: try input.readU8(), blue: try input.readU8(),
            spare: try input.readU8())
    }

    static func writeColor(_ color: Color, to output: inout ByteWriter) {
        output.writeBytes([color.red, color.green, color.blue, color.spare])
    }

    static func requireCount(_ actual: Int, _ expected: Int, _ what: String) throws(GP5Error) {
        guard actual == expected else {
            throw .wrongCount(what, expected: expected, actual: actual)
        }
    }
}
