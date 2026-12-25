import CoreGraphics
import TabKit
import Testing

@testable import TabRender

/// The small pieces of tab that explain the marks in Settings › AI.
@Suite struct ChangeExampleTests {
    private func example(_ key: ChangeMarks.Key) -> ChangeExample { ChangeExample(key) }

    /// Each shows its own mark, and only what it needs beside it.
    @Test func eachShowsItsMark() {
        let rang = example(.rang).marks
        #expect(rang.lengths.map(\.kind) == [.rang] && rang.boxes.isEmpty)
        let rings = example(.rings).marks
        #expect(rings.lengths.map(\.kind) == [.rang, .added])
        #expect(rings.boxes.map(\.sign) == [.changed])
        let lost = example(.lost).marks
        #expect(lost.lengths.map(\.kind) == [.rang, .lost] && lost.boxes.map(\.sign) == [.changed])
        let changed = example(.changed).marks
        #expect(changed.boxes.map(\.sign) == [.changed] && changed.lengths.isEmpty)
        // A note, and a hit above the strings.
        let added = example(.added).marks
        #expect(added.boxes.map(\.sign) == [.added, .added])
        #expect(added.boxes.map(\.kind) == [.note, .hit])
        let removed = example(.removed).marks
        #expect(removed.boxes.map(\.sign) == [.removed] && removed.ghosts.map(\.text) == ["9"])
    }

    /// The parts of a length follow on, along the string of the note they belong to.
    @Test func lengthsStartAtTheirNote() throws {
        for key in [.rang, .rings, .lost] as [ChangeMarks.Key] {
            let example = example(key)
            let first = try #require(example.marks.lengths.first)
            let number = try #require(example.numbers.first { $0.text == "3" })
            #expect(abs(number.frame.midY - first.y) < 0.01, "\(key)")
            #expect(first.from > number.frame.maxX && first.from < number.frame.maxX + 5)
            for (one, next) in zip(example.marks.lengths, example.marks.lengths.dropFirst()) {
                #expect(one.to == next.from && one.y == next.y)
            }
        }
    }

    @Test func nothingTouchesOrSticksOut() {
        let room = CGRect(origin: .zero, size: ChangeExample.size)
        for key in ChangeMarks.Key.allCases {
            let example = example(key)
            #expect(!example.numbers.isEmpty, "\(key)")
            let boxes = example.marks.boxes
            // With the + or − outside the corner.
            for box in boxes {
                #expect(room.contains(box.frame.insetBy(dx: -7, dy: -3)), "\(key)")
            }
            for (index, number) in example.numbers.enumerated() {
                #expect(room.contains(number.frame), "\(key)")
                for other in example.numbers[(index + 1)...] {
                    #expect(!number.frame.intersects(other.frame), "\(key)")
                }
                for box in boxes where !box.frame.contains(number.frame) {
                    #expect(!box.frame.intersects(number.frame), "\(key)")
                }
                for length in example.marks.lengths where abs(length.y - number.frame.midY) < 1 {
                    #expect(length.to < number.frame.minX || length.from > number.frame.maxX)
                }
            }
        }
    }

    // MARK: Pictures

    /// All six, as in Settings.
    @Test(arguments: [false, true])
    func snapshot(dark: Bool) throws {
        let (size, scale) = (ChangeExample.size, CGFloat(2))
        let (width, height) = (Int((size.width + 16) * 2 * scale), Int(size.height * 3 * scale))
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(dark ? TabColors.darkBackground : TabColors.lightBackground)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        for (index, key) in ChangeMarks.Key.allCases.enumerated() {
            context.saveGState()
            context.translateBy(
                x: 8 + CGFloat(index / 3) * (size.width + 16), y: CGFloat(index % 3) * size.height)
            TabDrawing.draw(
                ChangeExample(key), in: context, colors: dark ? .dark : .light,
                markColors: dark ? .dark : .light)
            context.restoreGState()
        }
        try Snapshot.check(
            try #require(context.makeImage()), named: "change-examples" + (dark ? "-dark" : ""))
    }
}
