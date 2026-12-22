import Foundation
import TabKit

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

    /// Real files plus the generated ones; each has a PyGuitarPro reference in Fixtures/reference/.
    static let techniqueFixtures = [
        "Fixtures/generated/techniques.gp5", "Fixtures/generated/techniques-500.gp5",
    ]

    static let allFixtures =
        realExamples + [
            "Fixtures/generated/lyrics-thump.gp5", "Fixtures/generated/structure.gp5",
            "Fixtures/generated/new-song.gp5",
        ]
        + techniqueFixtures

    /// PyGuitarPro's reading of a fixture (written by `scripts/pygp references`).
    static func reference(for fixture: String) throws -> JSONValue {
        let source = URL(fileURLWithPath: fixture)
        let folder = source.deletingLastPathComponent().lastPathComponent
        let name = source.deletingPathExtension().lastPathComponent
        let data = try data("Fixtures/reference/\(folder)/\(name).json")
        return try JSONDecoder().decode(JSONValue.self, from: data)
    }
}
