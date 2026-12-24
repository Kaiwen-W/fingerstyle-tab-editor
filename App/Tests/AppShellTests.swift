import AppKit
import Testing

@testable import TabEditor

@MainActor
@Suite struct AppShellTests {
    @Test func appRunsWithOurDelegate() {
        #expect(NSApp.delegate is AppDelegate)
    }

    @Test func theAppIsCalledTirando() {
        // What the menu bar, the Dock and Finder show. The identifier stays the old one: the
        // saved settings are kept under it.
        let info = Bundle.main.infoDictionary ?? [:]
        #expect(info["CFBundleName"] as? String == "Tirando")
        #expect(info["CFBundleDisplayName"] as? String == "Tirando")
        #expect(Bundle.main.bundleIdentifier == "local.tabeditor.TabEditor")
        for folder in ["Downloads", "Desktop", "Documents"] {
            let reason = info["NS\(folder)FolderUsageDescription"] as? String
            #expect(reason?.hasPrefix("Tirando saves") == true, "\(folder)")
        }
    }

    @Test func appIsLinkedToTheEngine() {
        #expect(AppDelegate.engineVersion == "0.1.0")
    }

    @Test func gp5FilesOpenAsTabDocuments() throws {
        let controller = NSDocumentController.shared
        #expect(controller is TabDocumentController)
        let type = try controller.typeForContents(of: TestFiles.softSpot)
        #expect(type == TabDocument.typeIdentifier)
        let documentClass: AnyClass = try #require(controller.documentClass(forType: type))
        #expect(ObjectIdentifier(documentClass) == ObjectIdentifier(TabDocument.self))
    }

    @Test func openFailuresReachTheAlert() async {
        // File › Open and Finder go through the document controller, which wraps our error in
        // its own before handing it to presentError; ours must still be found there, or the
        // plain system alert shows.
        let url = TestFiles.url("Fixtures/broken/truncated.gp5")
        do {
            _ = try await NSDocumentController.shared.openDocument(
                withContentsOf: url, display: false)
            Issue.record("truncated.gp5 should not open")
        } catch {
            let failure = OpenFailure.find(in: error)
            #expect(failure?.kind == .damaged, "\(error)")
            #expect(failure?.fileURL == url)
        }
    }

    @Test func startingWithoutAFileShowsTheRecentWindow() throws {
        let delegate = try #require(NSApp.delegate as? AppDelegate)
        #expect(delegate.applicationOpenUntitledFile(NSApp))
        // Closed windows can linger in NSApp.windows, so count only the ones on screen.
        let recent = NSApp.windows.filter {
            $0.windowController is RecentTabsWindowController && $0.isVisible
        }
        #expect(recent.count == 1)
        for window in recent { window.close() }
    }
}
