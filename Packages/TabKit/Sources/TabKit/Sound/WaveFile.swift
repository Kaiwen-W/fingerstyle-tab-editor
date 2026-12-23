/// A recording in a .wav file: 16-bit samples, several channels mixed to one.
struct WaveFile: Equatable {
    var sampleRate = 0.0
    /// -1 to 1.
    var samples: [Float] = []
    /// The part that can be repeated to make the note last, when the file marks one.
    var loop: Range<Int>?

    /// Nil for anything else than a whole 16-bit .wav file.
    init?(_ bytes: [UInt8]) {
        func number(_ at: Int, _ count: Int) -> Int {
            (0..<count).reduce(0) { $0 | Int(bytes[at + $1]) << (8 * $1) }
        }
        func name(_ at: Int) -> String { String(decoding: bytes[at..<(at + 4)], as: UTF8.self) }
        guard bytes.count >= 12, name(0) == "RIFF", name(8) == "WAVE" else { return nil }
        var channels = 0
        var data: Range<Int>?
        var marked: Range<Int>?
        var at = 12
        while at + 8 <= bytes.count {
            let (chunk, size, start) = (name(at), number(at + 4, 4), at + 8)
            guard start + size <= bytes.count else { return nil }
            switch chunk {
            case "fmt " where size >= 16:
                guard number(start, 2) == 1, number(start + 14, 2) == 16 else { return nil }
                channels = number(start + 2, 2)
                sampleRate = Double(number(start + 4, 4))
            case "smpl" where size >= 60 && number(start + 28, 4) > 0:
                let (first, last) = (number(start + 44, 4), number(start + 48, 4))
                if first < last { marked = first..<(last + 1) }
            case "data":
                data = start..<(start + size)
            default: break
            }
            at = start + size + size % 2
        }
        guard let data, (1...8).contains(channels), (8000...400_000).contains(sampleRate) else {
            return nil
        }
        let frame = channels * 2
        samples = (0..<(data.count / frame)).map { index in
            let sum = (0..<channels).reduce(0) { sum, channel in
                let low = number(data.lowerBound + index * frame + channel * 2, 2)
                return sum + Int(Int16(truncatingIfNeeded: low))
            }
            return Float(sum) / Float(32_768 * channels)
        }
        guard !samples.isEmpty else { return nil }
        if let marked, marked.upperBound <= samples.count { loop = marked }
    }
}
