import CoreGraphics
import Foundation
import Testing

@testable import TabKit
@testable import TabRender

/// Where a PDF is saved and under which name (S7.2). A temporary folder stands in for Downloads.
@Suite struct PDFExportTests {
    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("PDFExportTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func names(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    @Test func theFileIsNamedAfterTheSongAndThenNumbered() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        for (number, name) in ["Soft Spot.pdf", "Soft Spot 2.pdf", "Soft Spot 3.pdf"].enumerated() {
            let pdf = Data("song \(number)".utf8)
            #expect(PDFExport.nextFile(title: "Soft Spot", in: folder).lastPathComponent == name)
            let file = try PDFExport.save(pdf, title: "Soft Spot", in: folder)
            #expect(file.lastPathComponent == name)
            #expect(try Data(contentsOf: file) == pdf)
        }
        #expect(try names(in: folder) == ["Soft Spot 2.pdf", "Soft Spot 3.pdf", "Soft Spot.pdf"])
        #expect(
            try Data(contentsOf: folder.appendingPathComponent("Soft Spot.pdf"))
                == Data("song 0".utf8))
    }

    /// Whatever has the name is left alone: a folder, a link to nowhere, other capitals.
    @Test func nothingWithTheNameIsReplaced() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = FileManager.default
        try files.createDirectory(
            at: folder.appendingPathComponent("Song.pdf"), withIntermediateDirectories: false)
        let target = folder.appendingPathComponent("nowhere").path
        try files.createSymbolicLink(
            atPath: folder.appendingPathComponent("Song 2.pdf").path, withDestinationPath: target)
        #expect(PDFExport.nextFile(title: "Song", in: folder).lastPathComponent == "Song 3.pdf")
        let file = try PDFExport.save(Data("new".utf8), title: "Song", in: folder)
        #expect(file.lastPathComponent == "Song 3.pdf")
        #expect(!files.fileExists(atPath: target))
        #expect(
            try files.destinationOfSymbolicLink(
                atPath: folder.appendingPathComponent("Song 2.pdf").path) == target)
    }

    @Test func savingAtTheSameMomentKeepsEveryFile() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let saved = try await withThrowingTaskGroup(of: (String, URL).self) { group in
            for number in 0..<12 {
                group.addTask {
                    let text = "song \(number)"
                    return (text, try PDFExport.save(Data(text.utf8), title: "Song", in: folder))
                }
            }
            return try await group.reduce(into: [(String, URL)]()) { $0.append($1) }
        }
        #expect(Set(saved.map(\.1)).count == 12)
        for (text, file) in saved { #expect(try Data(contentsOf: file) == Data(text.utf8)) }
        #expect(try names(in: folder).count == 12)
    }

    @Test(arguments: [
        ["Soft Spot", "Soft Spot"], ["  Soft Spot \n", "Soft Spot"],
        ["AC/DC: Live", "AC-DC- Live"],
        ["..hidden", "hidden"], ["One\nTwo\tThree", "One Two Three"], ["", "Untitled"],
        [" . ", "Untitled"], ["../../Desktop/x", "-..-Desktop-x"], ["Für Élise", "Für Élise"],
    ])
    func titlesBecomeSafeFileNames(_ pair: [String]) {
        #expect(PDFExport.baseName(title: pair[0]) == pair[1])
    }

    /// The Mac allows 255 bytes; letters are never cut in half.
    @Test(arguments: ["a", "é", "👩‍👩‍👧"])
    func aVeryLongTitleIsCutToFit(_ letter: String) throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let title = String(repeating: letter, count: 400)
        for _ in 1...2 {
            let file = try PDFExport.save(Data("x".utf8), title: title, in: folder)
            #expect(file.lastPathComponent.utf8.count <= 255)
            #expect(file.lastPathComponent.hasPrefix(letter))
            #expect(file.pathExtension == "pdf")
        }
        #expect(try names(in: folder).count == 2)
        #expect(PDFExport.baseName(title: title).allSatisfy { String($0) == letter })
    }

    @Test func aMissingOrLockedFolderSaysWhy() throws {
        let folder = try folder()
        let files = FileManager.default
        defer {
            try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
            try? files.removeItem(at: folder)
        }
        let missing = folder.appendingPathComponent("Downloads")
        #expect(throws: PDFExport.Failure.noFolder) {
            try PDFExport.save(Data("x".utf8), title: "Song", in: missing)
        }
        #expect(!files.fileExists(atPath: missing.path))
        try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        #expect(throws: PDFExport.Failure.notAllowed) {
            try PDFExport.save(Data("x".utf8), title: "Song", in: folder)
        }
        #expect(try names(in: folder).isEmpty)
    }

    /// The whole way: the song's pages, saved, read back by the Mac's own PDF reader.
    @Test func theSavedFileIsAPDFWithEveryPage() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let song = try GP5.read(Array(RepoFiles.data("gp5-examples/no-punctuation.gp5")))
        let pages = PageLayout(song: song, track: 0, fileName: "x")
        let pdf = try #require(PageDrawing.pdf(pages, title: "No Punctuation"))
        let file = try PDFExport.save(pdf, title: "No Punctuation", in: folder)
        let read = try #require(CGPDFDocument(file as CFURL))
        #expect(read.numberOfPages == pages.pages.count && read.numberOfPages > 1)
    }
}
