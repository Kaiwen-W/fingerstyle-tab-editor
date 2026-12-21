import CoreGraphics
import Foundation
import TabKit
import TabRender
import Testing

@Suite struct PerformanceTests {
    private static let barCount = 100

    @Test func opensAndRelaysOutOneHundredBars() throws {
        let bytes = try fixtureBytes()
        let initialWidth: CGFloat = 760
        let resizedWidth: CGFloat = 500
        #if DEBUG
            let sampleCount = 1
        #else
            let sampleCount = 9
        #endif
        var openSamples: [Duration] = []
        var relayoutSamples: [Duration] = []

        for _ in 0..<sampleCount {
            let openStart = ContinuousClock.now
            let song = try GP5.read(bytes)
            let initial = TabLayout(
                song: song, track: 0, width: initialWidth, rhythm: .aboveAndBelow)
            openSamples.append(ContinuousClock.now - openStart)

            let relayoutStart = ContinuousClock.now
            let resized = TabLayout(
                song: song, track: 0, width: resizedWidth, rhythm: .aboveAndBelow)
            relayoutSamples.append(ContinuousClock.now - relayoutStart)

            #expect(song.measureHeaders.count == Self.barCount)
            #expect(song.tracks.allSatisfy { $0.measures.count == Self.barCount })
            checkLayout(initial, width: initialWidth)
            checkLayout(resized, width: resizedWidth)
            #expect(resized.lines.count > initial.lines.count)
        }

        // The time limits apply to optimized builds. Debug runs still check both layouts.
        #if !DEBUG
            checkTiming("GP5 read and layout at 760 pt", samples: openSamples, limit: .seconds(1))
            checkTiming(
                "Full relayout at 500 pt", samples: relayoutSamples, limit: .milliseconds(50))
        #endif
    }

    private func fixtureBytes() throws -> [UInt8] {
        // Reuse real music and both voices, with the first 11 bars repeated at the end.
        let original = try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
        try #require(original.measureHeaders.count == 89)
        let additionalBars = Self.barCount - original.measureHeaders.count
        var fixture = original
        fixture.measureHeaders += original.measureHeaders.prefix(additionalBars)
        for index in original.tracks.indices {
            fixture.tracks[index].measures += original.tracks[index].measures.prefix(additionalBars)
        }
        return try GP5.write(fixture)
    }

    private func checkLayout(_ layout: TabLayout, width: CGFloat) {
        let bars = layout.lines.flatMap(\.bars)
        let numbers = layout.lines.flatMap(\.labels).filter { $0.kind == .barNumber }
        let stems = layout.lines.flatMap(\.rhythm.stems)
        #expect(layout.width == width)
        #expect(bars.map(\.index) == Array(0..<Self.barCount))
        #expect(numbers.map(\.text) == (1...Self.barCount).map(String.init))
        #expect(bars.allSatisfy { $0.left < $0.right })
        #expect(layout.lines.allSatisfy { $0.bars.count == 1 || $0.staffRight <= width + 0.001 })
        #expect(Set(stems.map(\.voice)) == [1, 2])
    }

    private func checkTiming(_ operation: String, samples: [Duration], limit: Duration) {
        // Keep all samples in order, including the first layout, with no warm-up here.
        let median = samples.sorted()[samples.count / 2]
        let times = samples.map(milliseconds).joined(separator: ", ")
        print(
            "\(operation): \(times) ms (median \(milliseconds(median)) ms, limit \(milliseconds(limit)) ms)"
        )
        #expect(median < limit, "\(operation) median exceeded the time limit")
    }

    private func milliseconds(_ duration: Duration) -> String {
        let (seconds, attoseconds) = duration.components
        return String(format: "%.2f", Double(seconds) * 1_000 + Double(attoseconds) / 1e15)
    }
}
