import AppKit
import Synchronization
import TabKit

/// One open .gp5 file. The file is read once and never written: edits stay in the window
/// (S3.2) until saving arrives (S3.3).
@objc(TabDocument)
final class TabDocument: NSDocument {
    /// Guitar Pro's identifier for .gp5 files, declared in project.yml.
    static let typeIdentifier = "com.arobas-music.guitarpro5.document"

    private struct LoadedTab: Sendable {
        let song: Song
        let overview: SongOverview
    }

    // AppKit can read the file outside the main actor. Publish both values together.
    private nonisolated let content = Mutex<LoadedTab?>(nil)

    private var loadedTab: LoadedTab? { content.withLock { $0 } }
    var song: Song? { loadedTab?.song }
    var overview: SongOverview? { loadedTab?.overview }

    /// Classic saving (you choose when to save), as planned.
    override class var autosavesInPlace: Bool { false }

    /// Saving arrives in S3.3. Until then nothing marks the document as changed (not edits, not
    /// typing in the Go to box), so macOS never offers to save and closing never writes the file.
    override func updateChangeCount(_ change: NSDocument.ChangeType) {}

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
        content.withLock { $0 = LoadedTab(song: song, overview: overview) }
    }

    override func makeWindowControllers() {
        guard let loadedTab else { return }
        addWindowController(
            DocumentWindowController(
                song: loadedTab.song, overview: loadedTab.overview,
                fileName: fileURL?.lastPathComponent ?? ""))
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
