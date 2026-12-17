import CoreGraphics
import Foundation
import ImageIO
import TabRender
import Testing

/// Snapshot tests: an image must match its approved copy in `Fixtures/snapshots/`.
///
/// A new or changed image fails the test and is written to `out/snapshots/` (with a `-diff` image
/// marking changed pixels in red). `scripts/review.sh` shows them beside the approved ones;
/// `scripts/review.sh --approve <name>` makes a new image the approved one.
enum Snapshot {
    enum Outcome: Equatable {
        case matches
        /// No approved image yet.
        case new
        case differentSize
        case different(changedPixels: Int)
    }

    /// Colour channels may differ by this much (out of 255) before a pixel counts as changed.
    static let tolerance = 4

    static func compare(_ image: CGImage, to approved: CGImage?) -> Outcome {
        guard let approved else { return .new }
        guard image.width == approved.width, image.height == approved.height,
            let new = rgba(image), let old = rgba(approved)
        else { return .differentSize }
        let changed = changedPixels(new, old).count
        return changed == 0 ? .matches : .different(changedPixels: changed)
    }

    static func check(
        _ image: CGImage, named name: String, sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let approvedURL = RepoFiles.url("Fixtures/snapshots/\(name).png")
        let folder = RepoFiles.url("out/snapshots")
        let candidateURL = folder.appendingPathComponent("\(name).png")
        let diffURL = folder.appendingPathComponent("\(name)-diff.png")
        let approved = CGImageSourceCreateWithURL(approvedURL as CFURL, nil).flatMap {
            CGImageSourceCreateImageAtIndex($0, 0, nil)
        }
        let outcome = compare(image, to: approved)
        try? FileManager.default.removeItem(at: diffURL)
        guard outcome != .matches else {
            try? FileManager.default.removeItem(at: candidateURL)
            return
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #require(TabImage.png(image)).write(to: candidateURL)
        if case .different = outcome, let approved, let diff = diffImage(image, approved) {
            try #require(TabImage.png(diff)).write(to: diffURL)
        }
        let what =
            switch outcome {
            case .new: "is new"
            case .differentSize: "changed size"
            case .different(let pixels): "changed (\(pixels) pixels)"
            case .matches: ""
            }
        Issue.record(
            """
            Snapshot "\(name)" \(what): see out/snapshots/\(name).png. Review with \
            scripts/review.sh; approve with scripts/review.sh --approve \(name)
            """, sourceLocation: sourceLocation)
    }

    // MARK: Pixels

    /// The image as sRGB RGBA bytes, 4 per pixel.
    private static func rgba(_ image: CGImage) -> [UInt8]? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: image.width, height: image.height,
                    bitsPerComponent: 8, bytesPerRow: image.width * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        return drawn ? bytes : nil
    }

    /// Indices of pixels where any channel differs by more than the tolerance.
    private static func changedPixels(_ new: [UInt8], _ old: [UInt8]) -> [Int] {
        stride(from: 0, to: new.count, by: 4).compactMap { start in
            let differs = (start..<(start + 4)).contains {
                abs(Int(new[$0]) - Int(old[$0])) > tolerance
            }
            return differs ? start / 4 : nil
        }
    }

    /// The new image faded, with changed pixels in red.
    private static func diffImage(_ image: CGImage, _ approved: CGImage) -> CGImage? {
        guard var bytes = rgba(image), let old = rgba(approved),
            let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        let changed = Set(changedPixels(bytes, old))
        for pixel in 0..<(bytes.count / 4) {
            let start = pixel * 4
            if changed.contains(pixel) {
                bytes.replaceSubrange(start..<(start + 4), with: [255, 0, 0, 255])
            } else {
                for channel in start..<(start + 3) { bytes[channel] = bytes[channel] / 4 + 191 }
            }
        }
        return bytes.withUnsafeMutableBytes { buffer in
            CGContext(
                data: buffer.baseAddress, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: image.width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
    }
}
