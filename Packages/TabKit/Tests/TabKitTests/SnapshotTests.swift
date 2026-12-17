import CoreGraphics
import Foundation
import Testing

/// The image comparison behind snapshot tests.
@Suite struct SnapshotTests {
    /// A small sRGB image filled with one colour, with one pixel optionally set to another.
    private func image(
        width: Int = 4, height: Int = 4, fill: [UInt8] = [255, 255, 255, 255],
        pixel: (x: Int, y: Int, rgba: [UInt8])? = nil
    ) throws -> CGImage {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for index in 0..<(width * height) {
            bytes.replaceSubrange((index * 4)..<(index * 4 + 4), with: fill)
        }
        if let pixel {
            let start = (pixel.y * width + pixel.x) * 4
            bytes.replaceSubrange(start..<(start + 4), with: pixel.rgba)
        }
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
        return try #require(
            CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: width * 4, space: space,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    }

    @Test func theSameImageMatches() throws {
        #expect(Snapshot.compare(try image(), to: try image()) == .matches)
    }

    @Test func noApprovedImageIsNew() throws {
        #expect(Snapshot.compare(try image(), to: nil) == .new)
    }

    @Test func tinyColourShiftsStillMatch() throws {
        let shifted = try image(pixel: (1, 1, [253, 255, 252, 255]))
        #expect(Snapshot.compare(shifted, to: try image()) == .matches)
    }

    @Test func changedPixelsAreCounted() throws {
        let changed = try image(pixel: (2, 3, [0, 0, 0, 255]))
        #expect(Snapshot.compare(changed, to: try image()) == .different(changedPixels: 1))
    }

    @Test func aDifferentSizeIsReported() throws {
        #expect(Snapshot.compare(try image(width: 5), to: try image()) == .differentSize)
    }
}
