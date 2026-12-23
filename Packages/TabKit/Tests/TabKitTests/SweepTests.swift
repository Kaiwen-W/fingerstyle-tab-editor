import CoreGraphics
import TabKit
import TabRender
import Testing

/// Where the playing line stands while it sweeps through the bars (S5.4).
@Suite struct SweepTests {
    private func layout(width: CGFloat = 760) throws -> TabLayout {
        let song = try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
        return TabLayout(song: song, track: 0, width: width)
    }

    private func bar(_ index: Int, in layout: TabLayout) throws -> TabLayout.Bar {
        try #require(layout.lines.flatMap(\.bars).first { $0.index == index })
    }

    @Test func itPassesEveryBeatOnTime() throws {
        let layout = try layout()
        let bar = try bar(1, in: layout)
        #expect(bar.moments.count > 4)
        for moment in bar.moments {
            let x = layout.sweepX(bar: 1, tick: Double(moment.tick), length: 3840, next: 2)
            #expect(x.map { abs($0 - moment.x) < 0.001 } == true)
        }
    }

    @Test func betweenBeatsItMovesEvenly() throws {
        let layout = try layout()
        let bar = try bar(1, in: layout)
        let (from, to) = (bar.moments[0], bar.moments[1])
        let middle = Double(from.tick + to.tick) / 2
        let x = try #require(layout.sweepX(bar: 1, tick: middle, length: 3840, next: 2))
        #expect(abs(x - (from.x + to.x) / 2) < 0.001)
    }

    @Test func itRunsOnIntoTheNextBar() throws {
        let layout = try layout()
        let next = try bar(2, in: layout)
        let x = try #require(layout.sweepX(bar: 1, tick: 3840, length: 3840, next: 2))
        #expect(abs(x - next.moments[0].x) < 0.001)
    }

    /// At the end of a line, before a repeat goes back, and at the end of the song.
    @Test func otherwiseItStopsAtTheBarLine() throws {
        let layout = try layout()
        let last = try #require(layout.lines.first?.bars.last)
        for (index, next) in [(last.index, last.index + 1), (1, 0), (1, nil)] as [(Int, Int?)] {
            let right = try bar(index, in: layout).right
            let x = try #require(layout.sweepX(bar: index, tick: 3840, length: 3840, next: next))
            #expect(abs(x - right) < 0.001)
        }
    }

    @Test func itNeverGoesBackInABar() throws {
        let layout = try layout(width: 500)
        for bar in layout.lines.flatMap(\.bars) {
            var last = -CGFloat.infinity
            for tick in stride(from: 0.0, through: 3840, by: 40) {
                let x = try #require(
                    layout.sweepX(bar: bar.index, tick: tick, length: 3840, next: bar.index + 1))
                #expect(x >= last)
                last = x
            }
        }
        #expect(layout.sweepX(bar: 500, tick: 0, length: 3840, next: nil) == nil)
    }
}
