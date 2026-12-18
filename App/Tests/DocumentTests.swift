import AppKit
import TabKit
import Testing

@testable import TabEditor

/// Opening .gp5 files: the song loads, broken files give an error and are never changed, and the
/// window shows the song's title, guitar tracks and sections.
@MainActor
@Suite struct DocumentTests {
    private func open(_ url: URL) throws -> TabDocument {
        try TabDocument(contentsOf: url, ofType: TabDocument.typeIdentifier)
    }

    private func window(for url: URL) throws -> (TabDocument, DocumentWindowController) {
        let document = try open(url)
        document.makeWindowControllers()
        let controller = try #require(document.windowControllers.first as? DocumentWindowController)
        _ = controller.window
        return (document, controller)
    }

    @Test func opensARealSong() throws {
        let document = try open(TestFiles.softSpot)
        #expect(document.song?.measureHeaders.count == 89)
        #expect(document.overview?.windowTitle == "Soft Spot — keshi")
    }

    @Test(arguments: [
        ("truncated", OpenFailure.Kind.damaged), ("header-only", .damaged),
        ("garbage", .notGuitarPro5), ("gp4", .notGuitarPro5),
    ])
    func brokenFilesGiveAnErrorAndAreLeftUnchanged(name: String, kind: OpenFailure.Kind) throws {
        let url = TestFiles.url("Fixtures/broken/\(name).gp5")
        let before = try TestFiles.sha256(url)
        let failure = #expect(throws: OpenFailure.self) { try open(url) }
        #expect(failure?.kind == kind)
        #expect(failure?.fileURL == url)
        #expect(failure?.details.isEmpty == false)
        #expect(try TestFiles.sha256(url) == before)
    }

    @Test func detailsAreTheEngineMessage() throws {
        let failure = #expect(throws: OpenFailure.self) {
            try open(TestFiles.url("Fixtures/broken/truncated.gp5"))
        }
        #expect(
            failure?.details
                == "impossible count or length 8 at byte 3994 (the file is damaged or cut short)")
    }

    @Test func fileWithoutAGuitarTrackIsRefused() throws {
        let structure = TestFiles.url("Fixtures/generated/structure.gp5")
        var song = try GP5.read(Array(Data(contentsOf: structure)))
        song.tracks.removeFirst()  // leaves only the 4-string bass
        let folder = try TestFiles.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("bass-only.gp5")
        try Data(GP5.write(song)).write(to: url)

        let failure = #expect(throws: OpenFailure.self) { try open(url) }
        #expect(failure?.kind == .noGuitarTrack)
        #expect(failure?.details == "Tracks: Bass (4 strings)")
    }

    @Test func windowShowsTheSongTrackAndSections() throws {
        let (document, controller) = try window(for: TestFiles.softSpot)
        defer { document.close() }
        let window = try #require(controller.window)
        #expect(window.title == "Soft Spot — keshi")
        #expect(window.subtitle == "soft-spot.gp5")

        let sidebar = controller.sidebar
        #expect(sidebar.trackPopUp.itemTitles == ["Steel guitar"])
        #expect(sidebar.trackDetail.stringValue == "6 strings · E A D G B E · capo 4")
        #expect(sidebar.sectionsTable.numberOfRows == 12)
        #expect(sidebar.noSectionsLabel.isHidden)
        #expect(sidebar.summary.stringValue == "89 bars · 4/4 · Guitar Pro 5.00")

        let score = controller.score
        #expect(score.titleLabel.stringValue == "Soft Spot")
        #expect(score.bylineLabel.stringValue == "keshi · Fingerstyle  /  capo 4")
        // The key follows the tempo (S2.5).
        #expect(score.tempoLabel.stringValue == "♩ = 106  Relaxed · G major")
        #expect(score.tuningLabel.stringValue == "Standard tuning · Capo 4")
    }

    @Test func sectionRowsShowNameAndBar() throws {
        let (document, controller) = try window(for: TestFiles.softSpot)
        defer { document.close() }
        let table = controller.sidebar.sectionsTable
        try #require(table.numberOfRows > 1)
        let row = try #require(
            table.view(atColumn: 0, row: 1, makeIfNecessary: true) as? SectionCellView)
        #expect(row.nameLabel.stringValue == "Verse 1")
        #expect(row.barLabel.stringValue == "bar 9")
    }

    @Test func trackPickerListsOnlyGuitarTracks() throws {
        // structure.gp5 has a drop-D guitar and a bass.
        let (document, controller) = try window(
            for: TestFiles.url("Fixtures/generated/structure.gp5"))
        defer { document.close() }
        #expect(controller.sidebar.trackPopUp.itemTitles == ["Guitar (drop D, capo 2)"])
        #expect(controller.score.tuningLabel.stringValue == "Tuning D A D G B E · Capo 2")
    }

    @Test func songWithoutSectionsSaysSo() throws {
        var song = try GP5.read(Array(Data(contentsOf: TestFiles.softSpot)))
        for index in song.measureHeaders.indices { song.measureHeaders[index].marker = nil }
        let folder = try TestFiles.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("no-sections.gp5")
        try Data(GP5.write(song)).write(to: url)

        let (document, controller) = try window(for: url)
        defer { document.close() }
        #expect(controller.sidebar.sectionsTable.numberOfRows == 0)
        #expect(!controller.sidebar.noSectionsLabel.isHidden)
        #expect(controller.sidebar.noSectionsLabel.stringValue == "No sections in this song")
    }
}
