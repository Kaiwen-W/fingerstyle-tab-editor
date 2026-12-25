import AppKit
import Synchronization
import TabKit

/// One .gp5 song: opened from a file, or new (File › New). Saving writes the edited song back
/// in the version it was read in; before the first overwrite of an existing file, the file is
/// copied to `<name>.gp5.bak` (S3.3).
@objc(TabDocument)
final class TabDocument: NSDocument {
    /// Guitar Pro's identifier for .gp5 files, declared in project.yml.
    static let typeIdentifier = "com.arobas-music.guitarpro5.document"

    private struct LoadedTab: Sendable {
        var song: Song
        let overview: SongOverview
        /// The song as last opened or saved: when the edited song equals it, nothing is unsaved.
        var saved: Song
    }

    // AppKit can read the file outside the main actor. Publish the values together.
    private nonisolated let content = Mutex<LoadedTab?>(nil)
    /// What the status bar says once the save in progress is done, if anything.
    private nonisolated let saveReport = Mutex<String?>(nil)

    private var loadedTab: LoadedTab? { content.withLock { $0 } }
    var song: Song? { loadedTab?.song }
    var overview: SongOverview? { loadedTab?.overview }

    /// Classic saving (you choose when to save), as planned.
    override class var autosavesInPlace: Bool { false }

    /// Edits have their own undo list (`NoteEditor`). Without a document undo manager, typing in
    /// the Go to box can't mark the song as changed.
    override var hasUndoManager: Bool {
        get { false }
        set {}
    }

    /// File › New: one 4/4 bar with a whole rest.
    convenience init(type typeName: String) throws {
        self.init()
        fileType = typeName
        let song = Song.blank()
        content.withLock {
            $0 = LoadedTab(
                song: song, overview: SongOverview(song, fileName: "Untitled"), saved: song)
        }
    }

    /// Gives an `OpenFailure` for a file that isn't a readable Guitar Pro 5 file, or that has no
    /// 6-string guitar track to show.
    override func read(from url: URL, ofType typeName: String) throws {
        let bytes = Array(try Data(contentsOf: url))
        let song: Song
        do {
            song = try GP5.read(bytes)
        } catch {
            throw OpenFailure(fileURL: url, error: error)
        }
        let overview = SongOverview(song, fileName: url.deletingPathExtension().lastPathComponent)
        guard !overview.guitarTracks.isEmpty else {
            throw OpenFailure(fileURL: url, kind: .noGuitarTrack, details: Self.trackList(song))
        }
        content.withLock { $0 = LoadedTab(song: song, overview: overview, saved: song) }
    }

    /// The chat its window starts with; its own, except in screenshots.
    var assistant: AssistantSession?

    override func makeWindowControllers() {
        guard let loadedTab else { return }
        let controller = DocumentWindowController(
            song: loadedTab.song, overview: loadedTab.overview,
            fileName: fileURL?.lastPathComponent ?? "", assistant: assistant)
        controller.score.onSongChange = { [weak self] song in self?.songChanged(to: song) }
        addWindowController(controller)
    }

    // MARK: Changes

    /// The window's song changed (an edit, undo or redo). It's unsaved unless it is back to
    /// the song as last saved.
    func songChanged(to song: Song) {
        let isSaved = content.withLock { tab -> Bool in
            tab?.song = song
            return tab?.saved == song
        }
        updateChangeCount(isSaved ? .changeCleared : .changeDone)
    }

    // MARK: Saving

    /// The song as a Guitar Pro 5 file. A song GP5 can't hold (text it can't store, say) is
    /// refused with the reason, and nothing is written.
    override func data(ofType typeName: String) throws -> Data {
        guard let song else { throw CocoaError(.fileWriteUnknown) }
        // Words still being written may have one.
        let letters = LyricText.unstorable(in: song.header.lyrics.lines.map(\.text).joined())
        guard letters.isEmpty else {
            throw NSError(
                domain: NSCocoaErrorDomain, code: CocoaError.fileWriteUnknown.rawValue,
                userInfo: [
                    NSLocalizedFailureReasonErrorKey:
                        "\(LyricText.cannotStore(letters)) Take \(letters.count == 1 ? "it" : "them") "
                        + "out of the lyrics to save."
                ])
        }
        do {
            return Data(try GP5.write(song))
        } catch {
            throw NSError(
                domain: NSCocoaErrorDomain, code: CocoaError.fileWriteUnknown.rawValue,
                userInfo: [NSLocalizedFailureReasonErrorKey: error.description])
        }
    }

    /// Before Save (or Save As onto an existing file) overwrites a file, the file is copied to
    /// `<name>.gp5.bak` unless that already exists. If the copy fails, nothing is saved.
    /// Autosaves go elsewhere and never make backups.
    override func writeSafely(
        to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType
    ) throws {
        saveReport.withLock { $0 = nil }
        let overwrites = saveOperation == .saveOperation || saveOperation == .saveAsOperation
        if overwrites {
            _ = try data(ofType: typeName)  // a song GP5 can't hold stops here, before the backup
            let backup = try Self.backUp(url)
            let report = Self.report(
                backup: backup,
                warning: content.withLock({ $0?.song }).flatMap(BarCheck.tooLongWarning))
            saveReport.withLock { $0 = report }
        }
        try super.writeSafely(to: url, ofType: typeName, for: saveOperation)
        if overwrites {
            content.withLock { tab in
                if let song = tab?.song { tab?.saved = song }
            }
        }
    }

    /// Copies `url` to `<url>.bak` if the file exists and has no backup yet; returns the copy.
    nonisolated static func backUp(_ url: URL) throws -> URL? {
        let files = FileManager.default
        let backup = url.appendingPathExtension("bak")
        guard files.fileExists(atPath: url.path), !files.fileExists(atPath: backup.path) else {
            return nil
        }
        try files.copyItem(at: url, to: backup)
        return backup
    }

    override func save(
        to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType,
        completionHandler: @escaping @Sendable (Error?) -> Void
    ) {
        super.save(to: url, ofType: typeName, for: saveOperation) { [weak self] error in
            if error == nil, let self, let report = saveReport.withLock({ $0 }) {
                saveReport.withLock { $0 = nil }
                Self.onMain { self.show(report) }
            }
            completionHandler(error)
        }
    }

    /// The backup of the original (S3.3), then bars MuseScore would refuse (S3.4).
    private nonisolated static func report(backup: URL?, warning: String?) -> String? {
        let kept = backup.map { "Your original is kept as \($0.lastPathComponent)." }
        let parts = [kept, warning].compactMap(\.self)
        return parts.isEmpty ? nil : (["Saved."] + parts).joined(separator: " ")
    }

    /// Option 3 from the S3.3 mockups: a few seconds in the status bar, longer for a longer text.
    @MainActor private func show(_ report: String) {
        for case let controller as DocumentWindowController in windowControllers {
            controller.score.showMessage(report, seconds: report.count > 80 ? 10 : 5)
        }
    }

    /// After Save As, the window shows the new file's name.
    override var fileURL: URL? {
        didSet {
            let name = fileURL?.lastPathComponent ?? ""
            Self.onMain { [weak self] in
                for case let controller as DocumentWindowController in self?.windowControllers ?? []
                {
                    controller.window?.subtitle = name
                }
            }
        }
    }

    /// Runs `work` now when already on the main thread (saving is), otherwise as soon as it can.
    private nonisolated static func onMain(_ work: @escaping @MainActor @Sendable () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated(work)
        } else {
            Task { @MainActor in work() }
        }
    }

    /// "Tracks: Bass (4 strings), Drums (drums)".
    private nonisolated static func trackList(_ song: Song) -> String {
        guard !song.tracks.isEmpty else { return "The file has no tracks." }
        let tracks = song.tracks.map { track in
            "\(track.name) (\(track.isPercussion ? "drums" : "\(track.stringCount) strings"))"
        }
        return "Tracks: " + tracks.joined(separator: ", ")
    }
}
