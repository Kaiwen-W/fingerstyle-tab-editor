import AppKit
import TabKit
import TabRender

/// Where PDFs go, and what the message's buttons do with one (tests use their own).
@MainActor
struct ExportPlace {
    /// Where the first PDF goes, and when the last folder is gone.
    var folder: URL
    var reveal: (URL) -> Void
    var open: (URL) -> Void
    /// Always offered in the box's menu.
    var common: [URL] = []
    /// Asks for another folder over the box; nil when cancelled.
    var choose: (NSWindow, URL, @escaping (URL?) -> Void) -> Void = { _, _, done in done(nil) }

    static let downloads = ExportPlace(
        folder: URL.downloadsDirectory,
        reveal: { NSWorkspace.shared.activateFileViewerSelecting([$0]) },
        open: { NSWorkspace.shared.open($0) },
        common: [.downloadsDirectory, .desktopDirectory, .documentsDirectory],
        choose: { window, folder, done in
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.directoryURL = folder
            panel.message = "Choose a folder for the PDF"
            panel.prompt = "Choose"
            panel.beginSheetModal(for: window) { done($0 == .OK ? panel.url : nil) }
        })
}

/// File › Export as PDF… (S7.2). The song and the window stay as they are.
extension DocumentWindowController {
    @objc func exportPDF(_ sender: Any?) {
        guard exportBox == nil, let window, window.attachedSheet == nil,
            score.finishLyrics()  // words being written are in the PDF too
        else { return }
        if barPanel.focusedRow != nil { focusTab() }  // and a setting being typed
        let box = ExportBox(
            ExportBox.Source(
                song: score.song, track: score.editor.track, fileName: songFileName,
                style: score.tabStyle, rhythm: score.rhythm),
            sectionsRunOn: exportSetting.sectionsRunOn, usualFolders: exportPlace.common,
            folder: startFolder)
        let title = exportTitle
        box.fileName = { PDFExport.nextFile(title: title, in: $0).lastPathComponent }
        box.show(folder: box.folder)
        box.chooseFolder = { [weak self, weak box] folder, done in
            guard let self, let box else { return }
            exportPlace.choose(box.window, folder, done)
        }
        box.onCancel = { [weak self] in self?.closeExportBox() }
        box.onExport = { [weak self] in self?.export() }
        exportBox = box
        window.beginSheet(box.window)
    }

    /// The last folder exported to, if it is still there.
    private var startFolder: URL {
        var isFolder: ObjCBool = false
        guard let last = exportSetting.folder,
            FileManager.default.fileExists(atPath: last.path, isDirectory: &isFolder),
            isFolder.boolValue
        else { return exportPlace.folder }
        return last
    }

    private var songFileName: String {
        document?.fileURL?.deletingPathExtension().lastPathComponent ?? "Untitled"
    }

    /// The song's title, or its file's name; what the PDF is called.
    private var exportTitle: String {
        SongOverview(score.song, fileName: songFileName).title
    }

    /// Also when the song is closed, so the box never outlives its window.
    func closeExportBox() {
        guard let box = exportBox else { return }
        exportBox = nil
        window?.endSheet(box.window)
        box.window.orderOut(nil)
    }

    private func export() {
        guard let box = exportBox else { return }
        let folder = box.folder
        let place = folder.lastPathComponent
        let file: URL
        do throws(PDFExport.Failure) {
            let name = SongOverview.windowTitle(of: score.song.header, fileName: songFileName)
            guard let pdf = PageDrawing.pdf(box.pages, title: name) else {
                throw .other("the pages couldn’t be drawn")
            }
            file = try PDFExport.save(pdf, title: exportTitle, in: folder)
        } catch {
            let reason =
                switch error {
                case .noFolder: "the \(place) folder can’t be found."
                case .notAllowed: "Tab Editor isn’t allowed to save in \(place)."
                case .diskFull: "the disk is full."
                case .other(let words): "\(words)."
                }
            box.showError("The PDF wasn’t saved: \(reason)")
            return
        }
        exportSetting.sectionsRunOn = box.sectionsRunOn
        exportSetting.folder = folder
        closeExportBox()
        let use = { [weak self] (action: (ExportPlace) -> (URL) -> Void) in
            guard let self else { return }
            guard FileManager.default.fileExists(atPath: file.path) else {
                score.showMessage(
                    "\(file.lastPathComponent) isn’t in \(place) any more", seconds: 5)
                return
            }
            action(exportPlace)(file)
        }
        score.showMessage(
            "Saved \(file.lastPathComponent) to \(place)", seconds: 8,
            buttons: [
                .init(title: "Show in Finder") { use { $0.reveal } },
                .init(title: "Open") { use { $0.open } },
            ])
    }
}
