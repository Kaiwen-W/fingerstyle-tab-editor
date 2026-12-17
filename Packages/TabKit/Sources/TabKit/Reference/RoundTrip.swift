/// Open → save → reopen, described in plain words (`tabtool roundtrip`).
public enum RoundTrip {
    /// "IDENTICAL (n bytes)" when saving reproduces the file exactly; otherwise where it differs.
    public static func report(_ bytes: [UInt8]) -> String {
        let song: Song
        do {
            song = try GP5.read(bytes)
        } catch {
            return "CAN'T READ: \(error)"
        }
        let written: [UInt8]
        do {
            written = try GP5.write(song)
        } catch {
            return "CAN'T WRITE: \(error)"
        }
        if written == bytes {
            return "IDENTICAL (\(bytes.count) bytes)"
        }
        var lines = ["DIFFERENT: saved file is \(written.count) bytes, original \(bytes.count)"]
        if let offset = zip(written, bytes).enumerated().first(where: {
            $0.element.0 != $0.element.1
        })?.offset {
            lines.append("  first differing byte: \(offset)")
        }
        if let reread = try? GP5.read(written) {
            let differences = ReferenceJSON.document(reread).differences(
                from: ReferenceJSON.document(song))
            lines += differences.prefix(20).map { "  " + $0 }
            if differences.isEmpty {
                lines.append("  same content (only filler bytes differ)")
            }
        } else {
            lines.append("  the saved file can't be read back")
        }
        return lines.joined(separator: "\n")
    }
}
