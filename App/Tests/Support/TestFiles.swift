import CryptoKit
import Foundation

/// Locates repository files (fixtures, examples) from app tests.
enum TestFiles {
    /// The repository root: this file is at App/Tests/Support/.
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // Support
        .deletingLastPathComponent()  // Tests
        .deletingLastPathComponent()  // App
        .deletingLastPathComponent()

    static func url(_ relativePath: String) -> URL {
        root.appendingPathComponent(relativePath)
    }

    static let softSpot = url("gp5-examples/soft-spot.gp5")
    static let noPunctuation = url("gp5-examples/no-punctuation.gp5")

    /// A fresh empty folder under the system's temporary folder.
    static func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("TabEditorTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// The file's SHA-256 fingerprint, to prove a file wasn't changed.
    static func sha256(_ url: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
    }
}
