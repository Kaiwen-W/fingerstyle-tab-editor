import Foundation
import TabKit

/// Saving a song's PDF in a folder under the song's title, never over another file (S7.2).
public enum PDFExport {
    public enum Failure: Error, Equatable {
        case noFolder, notAllowed, diskFull
        /// The Mac's own words.
        case other(String)
    }

    /// The Mac allows 255 bytes; this leaves room for a number and ".pdf".
    private static let longestName = 230

    /// The title as a file name: no slashes or colons, not hidden, on one line, not too long.
    public static func baseName(title: String) -> String {
        let words = title.split { $0.isWhitespace || $0.unicodeScalars.contains(where: isControl) }
        var name = words.joined(separator: " ")
        name = String(name.map { "/:".contains($0) ? "-" : $0 })
        name = String(name.drop { $0 == "." || $0 == " " })
        // Counted as the Mac stores it: é is an e and an accent.
        while name.decomposedStringWithCanonicalMapping.utf8.count > longestName {
            name.removeLast()
        }
        name = name.trimmed
        return name.isEmpty ? "Untitled" : name
    }

    private static func isControl(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.generalCategory == .control
    }

    /// "Song.pdf", "Song 2.pdf", "Song 3.pdf"…
    private static func file(_ name: String, number: Int, in folder: URL) -> URL {
        folder.appendingPathComponent(number == 1 ? "\(name).pdf" : "\(name) \(number).pdf")
    }

    /// The first name nothing in the folder has.
    public static func nextFile(title: String, in folder: URL) -> URL {
        let name = baseName(title: title)
        var number = 1
        while isTaken(file(name, number: number, in: folder)) { number += 1 }
        return file(name, number: number, in: folder)
    }

    /// Also true for a link that leads nowhere.
    private static func isTaken(_ file: URL) -> Bool {
        var info = stat()
        return lstat(file.path, &info) == 0
    }

    /// Saves under the first free name and returns the file. The file is only ever made new
    /// (`O_EXCL`), so nothing is replaced even if a file with that name appears just then. If
    /// writing fails halfway, the unfinished file is removed.
    public static func save(
        _ pdf: Data, title: String, in folder: URL
    ) throws(Failure) -> URL {
        while true {
            let file = nextFile(title: title, in: folder)
            let descriptor = open(file.path, O_WRONLY | O_CREAT | O_EXCL, 0o644)
            guard descriptor >= 0 else {
                if errno == EEXIST { continue }  // it was taken a moment ago
                throw failure(errno)
            }
            let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
            do {
                try handle.write(contentsOf: pdf)
                try handle.close()
                return file
            } catch {
                try? handle.close()
                unlink(file.path)  // the one just made
                throw failure(error)
            }
        }
    }

    private static func failure(_ error: any Error) -> Failure {
        let error = error as NSError
        let cause = error.userInfo[NSUnderlyingErrorKey] as? NSError ?? error
        return cause.domain == NSPOSIXErrorDomain
            ? failure(Int32(cause.code)) : .other(error.localizedDescription)
    }

    private static func failure(_ code: Int32) -> Failure {
        switch code {
        case ENOENT, ENOTDIR: .noFolder
        case EACCES, EPERM, EROFS: .notAllowed
        case ENOSPC, EDQUOT: .diskFull
        default: .other(String(cString: strerror(code)))
        }
    }
}
