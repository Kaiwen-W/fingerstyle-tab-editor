import AppKit
import TabKit
import Testing

@testable import TabEditor

/// New, Save, Save As, the backup of the original and crash recovery (S3.3). Every test works on
/// a copy of Soft Spot in a fresh temporary folder, never on the files in gp5-examples/.
@MainActor
@Suite struct SaveTests {
    private let type = TabDocument.typeIdentifier
    /// Voice 1's 5 on the high e string in bar 1.
    private let onFive = TabCursor(bar: 0, tick: 2400, string: 1, voice: 0, beat: 2)

    private func copyOfSoftSpot() throws -> (folder: URL, file: URL) {
        let folder = try TestFiles.temporaryFolder()
        let file = folder.appendingPathComponent("soft-spot.gp5")
        try FileManager.default.copyItem(at: TestFiles.softSpot, to: file)
        return (folder, file)
    }

    private func open(_ url: URL) throws -> (TabDocument, DocumentWindowController, NSWindow) {
        let document = try TabDocument(contentsOf: url, ofType: type)
        return try windows(for: document)
    }

    private func windows(
        for document: TabDocument
    ) throws -> (TabDocument, DocumentWindowController, NSWindow) {
        document.makeWindowControllers()
        let controller = try #require(document.windowControllers.first as? DocumentWindowController)
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        controller.score.animatesScrolling = false
        return (document, controller, window)
    }

    private func press(_ names: String, in window: NSWindow) {
        KeyReplay.press(
            names.split(separator: " ").compactMap { KeyStroke(name: String($0)) }, in: window)
    }

    private func song(at url: URL) throws -> Song {
        try GP5.read(Array(Data(contentsOf: url)))
    }

    private func backup(of url: URL) -> URL {
        url.appendingPathExtension("bak")
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    @Test func guitarPro5FilesCanBeSavedAndAreAutosaved() {
        #expect(TabDocument.writableTypes.contains(type))
        #expect(NSDocumentController.shared.autosavingDelay == 15)
    }

    @Test func aSavedFileReadsBackAsEdited() async throws {
        let (folder, file) = try copyOfSoftSpot()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (document, controller, window) = try open(file)
        defer { document.close() }
        controller.score.cursor = onFive
        press("1 2", in: window)
        #expect(document.isDocumentEdited)
        try await document.save(to: file, ofType: type, for: .saveOperation)
        #expect(try song(at: file) == controller.score.song)
        #expect(!document.isDocumentEdited)
        // A copy for checking with MuseScore (out/ is not in git).
        let proof = TestFiles.url("out/s33/saved-by-app.gp5")
        try FileManager.default.createDirectory(
            at: proof.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: proof)
        try FileManager.default.copyItem(at: file, to: proof)
    }

    @Test func theFirstSaveKeepsTheOriginalAsABackup() async throws {
        let (folder, file) = try copyOfSoftSpot()
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = try TestFiles.sha256(file)
        let (document, controller, window) = try open(file)
        defer { document.close() }
        controller.score.cursor = onFive
        press("7", in: window)
        try await document.save(to: file, ofType: type, for: .saveOperation)
        #expect(try TestFiles.sha256(backup(of: file)) == original)
        #expect(try TestFiles.sha256(file) != original)
        #expect(
            controller.score.statusBar.stringValue
                == "Saved. Your original is kept as soft-spot.gp5.bak.")
        // Pictures of the message for review (out/ is not in git).
        for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            window.appearance = NSAppearance(named: look)
            controller.score.scoreView.isActive = true
            try WindowSnapshot.write(
                window, to: TestFiles.url("out/s33/backup-message-\(name).png"))
        }
        press("right", in: window)
        #expect(controller.score.statusBar.stringValue.hasPrefix("Bar 1 of 89"))
        // Later saves leave the backup alone and say nothing about it.
        press("9", in: window)
        try await document.save(to: file, ofType: type, for: .saveOperation)
        #expect(try TestFiles.sha256(backup(of: file)) == original)
        #expect(controller.score.statusBar.stringValue.hasPrefix("Bar 1 of 89"))
    }

    @Test func savingWarnsAboutABarThatIsTooLongButStillSaves() async throws {
        let (folder, file) = try copyOfSoftSpot()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (document, controller, window) = try open(file)
        defer { document.close() }
        let score = controller.score
        let warning = "Bar 2 is too long, so MuseScore won't open this file."
        score.cursor = TabCursor(bar: 1, tick: 0, string: 1, voice: 0, beat: 0)
        press("opt+3", in: window)
        // Keeping a recovery copy isn't saving, so it says nothing.
        document.autosavedContentsFileURL = folder.appendingPathComponent("autosaved.gp5")
        try await document.autosave(withImplicitCancellability: false)
        #expect(!score.statusBar.stringValue.contains("MuseScore"))
        // The first save has the backup to report as well.
        try await document.save(to: file, ofType: type, for: .saveOperation)
        #expect(
            score.statusBar.stringValue
                == "Saved. Your original is kept as soft-spot.gp5.bak. \(warning)")
        #expect(try song(at: file) == score.song)
        #expect(!document.isDocumentEdited)
        // Pictures of the message for review (out/ is not in git).
        for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            window.appearance = NSAppearance(named: look)
            score.scoreView.isActive = true
            try WindowSnapshot.write(
                window, to: TestFiles.url("out/s34/save-warning-\(name).png"))
        }
        try await document.save(to: file, ofType: type, for: .saveOperation)
        #expect(score.statusBar.stringValue == "Saved. \(warning)")
        let other = folder.appendingPathComponent("other.gp5")
        try await document.save(to: other, ofType: type, for: .saveAsOperation)
        #expect(score.statusBar.stringValue == "Saved. \(warning)")
        // Once the bar adds up again, saving is quiet.
        score.undoEdit(nil)
        try await document.save(to: other, ofType: type, for: .saveOperation)
        #expect(!score.statusBar.stringValue.contains("MuseScore"))
    }

    @Test func anExistingBackupIsNeverReplaced() async throws {
        let (folder, file) = try copyOfSoftSpot()
        defer { try? FileManager.default.removeItem(at: folder) }
        let older = Data("an older backup".utf8)
        try older.write(to: backup(of: file))
        let (document, controller, window) = try open(file)
        defer { document.close() }
        controller.score.cursor = onFive
        press("7", in: window)
        try await document.save(to: file, ofType: type, for: .saveOperation)
        #expect(try Data(contentsOf: backup(of: file)) == older)
        #expect(controller.score.statusBar.stringValue.hasPrefix("Bar 1 of 89"))
    }

    @Test func saveAsWritesTheNewFileAndLeavesTheOriginalAlone() async throws {
        let (folder, file) = try copyOfSoftSpot()
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = try TestFiles.sha256(file)
        let (document, controller, window) = try open(file)
        defer { document.close() }
        controller.score.cursor = onFive
        press("7", in: window)
        let other = folder.appendingPathComponent("Soft Spot edited.gp5")
        try await document.save(to: other, ofType: type, for: .saveAsOperation)
        #expect(try TestFiles.sha256(file) == original)
        #expect(!exists(backup(of: file)) && !exists(backup(of: other)))
        #expect(try song(at: other) == controller.score.song)
        #expect(document.fileURL == other)
        #expect(window.subtitle == "Soft Spot edited.gp5")
        #expect(!document.isDocumentEdited)
    }

    @Test func autosavingNeverTouchesTheOriginalAndTheChangesComeBack() async throws {
        let (folder, file) = try copyOfSoftSpot()
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = try TestFiles.sha256(file)
        let (document, controller, window) = try open(file)
        controller.score.cursor = onFive
        press("1 2", in: window)
        let edited = controller.score.song
        let autosaved = folder.appendingPathComponent("autosaved.gp5")
        document.autosavedContentsFileURL = autosaved
        try await document.autosave(withImplicitCancellability: false)
        #expect(try TestFiles.sha256(file) == original)
        #expect(!exists(backup(of: file)))
        #expect(try song(at: autosaved) == edited)
        // What macOS does after an unexpected quit: the song opens from the autosaved copy.
        let recovered = try TabDocument(for: file, withContentsOf: autosaved, ofType: type)
        #expect(recovered.song == edited)
        #expect(recovered.fileURL == file)
        #expect(recovered.isDocumentEdited)
        document.close()
        #expect(try TestFiles.sha256(file) == original)
    }

    /// Replaces S3.2's "edits are never marked": from S3.3 a changed song is marked "Edited"
    /// (so closing asks first), and undoing back to the saved song clears the mark.
    @Test func editsMarkTheSongEditedUntilUndoneOrSaved() async throws {
        let (folder, file) = try copyOfSoftSpot()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (document, controller, window) = try open(file)
        defer { document.close() }
        #expect(!document.isDocumentEdited)
        controller.score.cursor = onFive
        press("7", in: window)
        #expect(document.isDocumentEdited && window.isDocumentEdited)
        press("cmd+z", in: window)
        #expect(!document.isDocumentEdited && !window.isDocumentEdited)
        press("shift+cmd+z", in: window)
        #expect(document.isDocumentEdited)
        try await document.save(to: file, ofType: type, for: .saveOperation)
        #expect(!document.isDocumentEdited)
        // Undoing past the save changes the song again.
        press("cmd+z", in: window)
        #expect(document.isDocumentEdited)
    }

    @Test func typingInGoToIsNotAnEdit() throws {
        let (folder, file) = try copyOfSoftSpot()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (document, _, window) = try open(file)
        defer { document.close() }
        press("cmd+f 2 5 esc", in: window)
        #expect(!document.isDocumentEdited && !window.isDocumentEdited)
    }

    @Test func closingWithoutSavingLeavesTheFileAlone() throws {
        let (folder, file) = try copyOfSoftSpot()
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = try TestFiles.sha256(file)
        let (document, controller, window) = try open(file)
        controller.score.cursor = onFive
        press("1 2 delete", in: window)
        document.close()
        #expect(try TestFiles.sha256(file) == original)
        #expect(!exists(backup(of: file)))
    }

    @Test func aSongGP5CantHoldIsRefusedWithTheReasonAndNothingIsWritten() async throws {
        let (folder, file) = try copyOfSoftSpot()
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = try TestFiles.sha256(file)
        let (document, controller, _) = try open(file)
        defer { document.close() }
        var unstorable = controller.score.song
        unstorable.header.title = "Soft Spot 🎸"
        document.songChanged(to: unstorable)
        await #expect {
            try await document.save(to: file, ofType: type, for: .saveOperation)
        } throws: { error in
            (error as NSError).localizedFailureReason?.contains("GP5 can't store some characters")
                == true
        }
        #expect(try TestFiles.sha256(file) == original)
        #expect(!exists(backup(of: file)))
        #expect(document.isDocumentEdited)
    }

    @Test func aNewSongOpensAsUntitledAndCanBeTypedInto() throws {
        let document = try TabDocument(type: type)
        let (_, controller, window) = try windows(for: document)
        defer { document.close() }
        #expect(document.fileURL == nil)
        #expect(controller.score.song == Song.blank())
        #expect(window.title == "Untitled")
        #expect(!controller.sidebar.noSectionsLabel.isHidden)
        #expect(!document.isDocumentEdited)
        press("5", in: window)
        let beat = controller.score.song.tracks[0].measures[0].voices[0].beats[0]
        #expect(beat.duration == -2 && beat.notes.map(\.value?.fret) == [5])
        #expect(document.isDocumentEdited)
    }

    @Test func savingANewSongWritesItWhereChosen() async throws {
        let folder = try TestFiles.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let document = try TabDocument(type: type)
        let (_, controller, window) = try windows(for: document)
        defer { document.close() }
        press("5", in: window)
        let file = folder.appendingPathComponent("My Song.gp5")
        try await document.save(to: file, ofType: type, for: .saveAsOperation)
        #expect(try song(at: file) == controller.score.song)
        #expect(try song(at: file).header.version == .v510)
        #expect(!exists(backup(of: file)))
        #expect(window.title == "My Song")
        #expect(window.subtitle == "My Song.gp5")
    }
}
