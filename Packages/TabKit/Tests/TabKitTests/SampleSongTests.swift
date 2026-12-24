import CoreGraphics
import Testing

@testable import TabKit
@testable import TabRender

/// The sample in the Settings window (S7.5, C): every setting must change something in it.
@Suite struct SampleSongTests {
    private let song = Song.sample()

    private func layout(
        _ rhythm: RhythmStyle = .aboveAndBelow, _ change: (inout TabStyle) -> Void = { _ in }
    ) -> TabLayout {
        var style = TabStyle.standard
        change(&style)
        return TabLayout(song: song, track: 0, width: 425, style: style, rhythm: rhythm)
    }

    @Test func itIsARealSong() throws {
        let read = try GP5.read(try GP5.write(song))
        #expect(read == song)
        #expect(song.measureHeaders.compactMap(\.marker?.title) == ["Verse", "Chorus"])
    }

    @Test func oneBarDoesNotAddUp() {
        let problems = BarCheck(song: song, track: 0).problems
        #expect(problems.count == 1)
        #expect(problems.values.first?.map(\.isTooLong) == [false])
    }

    @Test func everySettingShows() {
        let plain = layout()
        #expect(plain.lines.map { $0.bars.map(\.index) } == [[0], [1, 2]])
        let runningOn = layout { $0.sectionsStartLines = false }
        #expect(runningOn.lines.map { $0.bars.map(\.index) } == [[0, 1], [2]])
        #expect(layout(.underTab) != plain && layout(.onNumbers) != plain)
        #expect(layout { $0.boxedHits = true } != plain)
        #expect(layout { $0.showTabFingering = true } != plain)
        // Each look of the hits on the guitar (S8.3).
        let looks = HitLook.allCases.map { look in layout { $0.hitLook = look } }
        #expect(looks[0] != looks[1] && looks[1] != looks[2] && looks[0] != looks[2])
        #expect(
            looks.allSatisfy { Set($0.lines.flatMap(\.techniques.hits).map(\.kind)).count == 4 })
        // The Verse and the Chorus have letters of their own (S8.1).
        let dynamics = layout { $0.showDynamics = true }
        #expect(dynamics.lines.flatMap(\.dynamics).map(\.level) == [.mf, .f])
        #expect(layout { $0.showNotation = true }.lines.allSatisfy { $0.staff != nil })
    }

    /// Sections starting a line and running on look different whatever else is chosen.
    @Test(arguments: RhythmStyle.allCases) func newSectionsAlwaysShow(rhythm: RhythmStyle) {
        for number in 0..<24 {
            for startLines in [true, false] {
                let lines = layout(rhythm) {
                    $0.sectionsStartLines = startLines
                    $0.showNotation = number & 1 != 0
                    $0.showTabFingering = number & 2 != 0
                    $0.boxedHits = number & 4 != 0
                    $0.hitLook = HitLook.allCases[number / 8]
                }.lines
                #expect(
                    lines.map { $0.bars.map(\.index) }
                        == (startLines ? [[0], [1, 2]] : [[0, 1], [2]]))
            }
        }
    }
}
