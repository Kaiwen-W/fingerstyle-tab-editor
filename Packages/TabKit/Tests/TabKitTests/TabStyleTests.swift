import CoreGraphics
import CoreText
import Foundation
import Synchronization
import TabKit
import Testing

@testable import TabRender

/// How the tab looks (S2.5a, look A): like the user's reference, a Guitar Pro export. Fret numbers
/// in Arial, thin black lines, labels in Times New Roman, lighter rhythm and time signatures.
@Suite struct TabStyleTests {
    private let style = TabStyle.standard

    private func family(_ font: CTFont) -> String {
        CTFontCopyFamilyName(font) as String
    }

    private func isBold(_ font: CTFont) -> Bool {
        CTFontGetSymbolicTraits(font).contains(.traitBold)
    }

    private func isItalic(_ font: CTFont) -> Bool {
        CTFontGetSymbolicTraits(font).contains(.traitItalic)
    }

    private func rgb(_ color: CGColor) throws -> [CGFloat] {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let converted = try #require(
            color.converted(to: space, intent: .defaultIntent, options: nil)?.components)
        return Array(converted.prefix(3))
    }

    @Test func fontsAreArialAndTimes() {
        let fonts = TabFonts(style: style)
        #expect(family(fonts.fret) == "Arial")
        #expect(family(fonts.stringName) == "Arial")
        let times = [
            fonts.label, fonts.section, fonts.mark, fonts.markBold, fonts.expression,
            fonts.direction,
        ]
        for font in times {
            #expect(family(font) == "Times New Roman", "\(CTFontCopyFullName(font))")
        }
        // Regular: fret numbers, bar numbers, tuning and capo. Bold: section names and tempo.
        // Italic: rit. and key changes. Bold italic: Fine and D.S.
        #expect(!isBold(fonts.fret) && !isItalic(fonts.fret))
        #expect(!isBold(fonts.label) && !isItalic(fonts.label))
        #expect(!isBold(fonts.mark) && !isItalic(fonts.mark))
        #expect(isBold(fonts.section) && !isItalic(fonts.section))
        #expect(isBold(fonts.markBold) && !isItalic(fonts.markBold))
        #expect(!isBold(fonts.expression) && isItalic(fonts.expression))
        #expect(isBold(fonts.direction) && isItalic(fonts.direction))
        #expect(CTFontGetSize(fonts.fret) == 11.5)
        #expect(CTFontGetSize(fonts.stringName) == 9)
        #expect(CTFontGetSize(fonts.label) == 10.5)
        #expect(CTFontGetSize(fonts.section) == 13.5)
    }

    /// Many threads asking macOS for fonts at the same moment can wait forever for the answer (the
    /// engine tests hung this way), so fonts are loaded once and only resized after that.
    @Test func fontsAreLoadedOnlyOnce() {
        _ = TabFonts(style: style)
        let loaded = TabFonts.loads.load(ordering: .relaxed)
        #expect(loaded > 0)
        var larger = style
        larger.fretFontSize = 17
        larger.labelFontSize = 15
        larger.symbolSize = 31
        for other in [style, larger] {
            let fonts = TabFonts(style: other)
            #expect(CTFontGetSize(fonts.fret) == other.fretFontSize)
            #expect(CTFontGetSize(fonts.label) == other.labelFontSize)
            #expect(CTFontGetSize(fonts.symbols) == other.symbolSize)
        }
        #expect(TabFonts.loads.load(ordering: .relaxed) == loaded)
    }

    @Test func linesAreThinAndBlack() throws {
        #expect(style.stringLineWidth == 0.5)
        #expect(style.barLineWidth == 1)
        let light = TabColors.light
        for color in [light.ink, light.strings, light.barLines] {
            #expect(try rgb(color) == [0, 0, 0])
        }
        // String names stay grey.
        #expect(try rgb(light.secondary).allSatisfy { $0 > 0.25 && $0 < 0.5 })
        let dark = TabColors.dark
        for color in [dark.ink, dark.strings, dark.barLines] {
            #expect(try rgb(color).allSatisfy { $0 > 0.8 })
        }
    }

    @Test func rhythmAndTimeSignaturesAreLighter() throws {
        #expect(style.stemWidth == 0.8)
        #expect(style.beamThickness == 2.4)
        let song = try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
        let layout = TabLayout(song: song, track: 0, width: 760, rhythm: .aboveAndBelow)
        let line = try #require(layout.lines.first)
        try #require(!line.rhythm.stems.isEmpty && !line.rhythm.beams.isEmpty)
        #expect(line.rhythm.stems.allSatisfy { abs($0.frame.width - 0.8) < 0.001 })
        #expect(line.rhythm.beams.allSatisfy { abs($0.frame.height - 2.4) < 0.001 })
        // Each number of the time signature is about a third of the tab's height.
        let signature = try #require(line.marks.timeSignatures.first)
        let tab = line.staffBottom - line.staffTop
        for number in [signature.upper, signature.lower] {
            #expect(number.height > tab * 0.3 && number.height < tab * 0.36)
        }
    }
}
