import AppKit
import UniformTypeIdentifiers

/// "Save to" in the export box and in the settings: the usual folders, one of your own, and
/// Other Folder….
final class FolderPopUp: NSPopUpButton {
    private var usualFolders: [URL] = []
    /// One picked with Other Folder…, or remembered; it stays in the menu.
    private var ownFolder: URL?
    private(set) var folder = URL.downloadsDirectory
    /// Asks for another folder, starting from this one; nil when cancelled.
    var chooseFolder: ((URL, @escaping (URL?) -> Void) -> Void)?
    /// A folder was picked in the menu or the chooser.
    var onPick: ((URL) -> Void)?

    init(usualFolders: [URL]) {
        self.usualFolders = usualFolders
        super.init(frame: .zero, pullsDown: false)
        setAccessibilityLabel("Save to")
    }

    required init?(coder: NSCoder) { nil }

    /// The menu with this folder chosen.
    func show(folder: URL) {
        self.folder = folder
        if !usualFolders.contains(where: { Self.isSame($0, folder) }) { ownFolder = folder }
        let folders = usualFolders + [ownFolder].compactMap(\.self)
        let menu = NSMenu()
        for each in folders {
            let item = NSMenuItem(
                title: each.lastPathComponent, action: #selector(folderPicked), keyEquivalent: "")
            item.target = self
            item.representedObject = each
            item.toolTip = each.path  // two folders can have the same name
            item.image = Self.folderIcon
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let other = NSMenuItem(
            title: "Other Folder…", action: #selector(otherFolder), keyEquivalent: "")
        other.target = self
        menu.addItem(other)
        self.menu = menu
        selectItem(at: folders.firstIndex { Self.isSame($0, folder) } ?? 0)
        toolTip = folder.path
    }

    private static func isSame(_ one: URL, _ other: URL) -> Bool {
        one.standardizedFileURL.path == other.standardizedFileURL.path
    }

    private static let folderIcon: NSImage = {
        let icon = NSWorkspace.shared.icon(for: .folder)
        icon.size = NSSize(width: 16, height: 16)
        return icon
    }()

    @objc private func folderPicked(_ sender: NSMenuItem) {
        if let folder = sender.representedObject as? URL { pick(folder) }
    }

    @objc private func otherFolder() {
        show(folder: folder)  // not "Other Folder…" while the chooser is open
        chooseFolder?(folder) { [weak self] chosen in
            if let chosen { self?.pick(chosen) }
        }
    }

    private func pick(_ folder: URL) {
        show(folder: folder)
        onPick?(folder)
    }
}
