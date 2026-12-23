import Foundation
import TabKit

/// `tabtool sound`: the app's own mixer, written to a file instead of the speakers.
enum SoundCommand {
    static func run(_ arguments: [String]) throws {
        var (out, from, seconds): (String?, Double, Double) = (nil, 0, .infinity)
        var index = 1
        while index < arguments.count {
            guard index + 1 < arguments.count else { fail(usage, code: 2) }
            let value = arguments[index + 1]
            switch arguments[index] {
            case "--out": out = value
            case "--from": from = Double(value) ?? 0
            case "--seconds": seconds = Double(value) ?? .infinity
            default: fail(usage, code: 2)
            }
            index += 2
        }
        guard let path = arguments.first, let out else { fail(usage, code: 2) }
        let clock = ContinuousClock()
        let start = clock.now
        let song = try GP5.read(readBytes(path))
        let track = SongOverview(song, fileName: path).guitarTracks.first?.trackIndex ?? 0
        let opened = clock.now
        let performance = PlaybackPerformance(song: song, track: track)
        let planned = clock.now
        let recordings = try GuitarRecordings(folder: URL(fileURLWithPath: "SoundBanks"))
        let loaded = clock.now
        let rate = 48_000.0
        let mixer = GuitarMixer(recordings, sampleRate: rate)
        mixer.play(performance, from: from)
        let ready = clock.now
        let block = 512
        let end = performance.events.seconds(at: performance.events.length) + 3 - from
        let blocks = Int(min(seconds, max(0, end)) * rate) / block
        var (left, right) = (
            [Float](repeating: 0, count: block), [Float](repeating: 0, count: block)
        )
        var samples: [Int16] = []
        samples.reserveCapacity(blocks * block * 2)
        var worst = Duration.zero
        var peak: Float = 0
        for number in 0..<blocks {
            let began = clock.now
            mixer.render(
                left: &left, right: &right, frames: block, clock: Double(number * block) / rate)
            worst = max(worst, clock.now - began)
            for index in 0..<block {
                peak = max(peak, abs(left[index]), abs(right[index]))
                samples.append(Int16(max(-1, min(1, left[index])) * 32_767))
                samples.append(Int16(max(-1, min(1, right[index])) * 32_767))
            }
        }
        let mixed = clock.now
        save(waveFile(samples, sampleRate: Int(rate)), to: out)
        func show(_ time: Duration) -> String {
            String(
                format: "%.1f ms",
                Double(time.components.attoseconds) / 1e15
                    + Double(time.components.seconds) * 1000)
        }
        let length = Double(blocks * block) / rate
        print(
            "\(out): \(String(format: "%.1f", length)) s, loudest \(String(format: "%.2f", peak))")
        print(
            "opening \(show(opened - start)), planning \(show(planned - opened)), recordings "
                + "\(show(loaded - planned)), starting \(show(ready - loaded)), mixing "
                + "\(show(mixed - ready)) (slowest \(show(worst)) of the \(show(.seconds(Double(block) / rate))) allowed)"
        )
    }

    private static func waveFile(_ samples: [Int16], sampleRate: Int) -> [UInt8] {
        func bytes<Number: FixedWidthInteger>(_ number: Number) -> [UInt8] {
            withUnsafeBytes(of: number.littleEndian, Array.init)
        }
        let size = UInt32(samples.count * 2)
        var file = Array("RIFF".utf8) + bytes(size + 36) + Array("WAVEfmt ".utf8)
        file += bytes(UInt32(16)) + bytes(UInt16(1)) + bytes(UInt16(2))
        file += bytes(UInt32(sampleRate)) + bytes(UInt32(sampleRate * 4))
        file += bytes(UInt16(4)) + bytes(UInt16(16)) + Array("data".utf8) + bytes(size)
        for sample in samples { file += bytes(sample) }
        return file
    }
}
