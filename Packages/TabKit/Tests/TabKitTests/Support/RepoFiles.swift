import Foundation

/// Locates files in the repository (fixtures, examples) from test code.
enum RepoFiles {
    /// The repository root: this file is at Packages/TabKit/Tests/TabKitTests/Support/.
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // Support
        .deletingLastPathComponent()  // TabKitTests
        .deletingLastPathComponent()  // Tests
        .deletingLastPathComponent()  // TabKit
        .deletingLastPathComponent()  // Packages
        .deletingLastPathComponent()

    static func url(_ relativePath: String) -> URL {
        root.appendingPathComponent(relativePath)
    }

    static func data(_ relativePath: String) throws -> Data {
        try Data(contentsOf: url(relativePath))
    }

    /// The user's real files: read-only.
    static let realExamples = ["gp5-examples/soft-spot.gp5", "gp5-examples/no-punctuation.gp5"]
}
