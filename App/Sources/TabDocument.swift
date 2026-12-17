import AppKit
import TabKit

/// One open .gp5 file. Read-only for now: the file is read once and never written
/// (editing and saving arrive in M3).
@objc(TabDocument)
final class TabDocument: NSDocument {
    /// Guitar Pro's identifier for .gp5 files, declared in project.yml.
    static let typeIdentifier = "com.arobas-music.guitarpro5.document"

    private(set) var song: Song?
    private(set) var overview: SongOverview?

    /// Classic saving (you choose when to save), as planned.
    override class var autosavesInPlace: Bool { false }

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
        self.song = song
        self.overview = overview
    }

    override func makeWindowControllers() {
        guard let song, let overview else { return }
        addWindowController(
            DocumentWindowController(
                song: song, overview: overview, fileName: fileURL?.lastPathComponent ?? ""))
    }

    /// "Tracks: Bass (4 strings), Drums (drums)".
    private static func trackList(_ song: Song) -> String {
        guard !song.tracks.isEmpty else { return "The file has no tracks." }
        let tracks = song.tracks.map { track in
            "\(track.name) (\(track.isPercussion ? "drums" : "\(track.stringCount) strings"))"
        }
        return "Tracks: " + tracks.joined(separator: ", ")
    }
}
