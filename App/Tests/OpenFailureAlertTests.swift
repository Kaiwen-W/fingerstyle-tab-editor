import AppKit
import Testing

@testable import TabEditor

/// The alert for a file that can't be opened: a short plain message, the technical details folded
/// away, and OK / Show in Finder.
@MainActor
@Suite struct OpenFailureAlertTests {
    private func alert(_ kind: OpenFailure.Kind, file: String) -> OpenFailureAlert {
        OpenFailureAlert(
            OpenFailure(
                fileURL: URL(fileURLWithPath: "/tmp/\(file)"), kind: kind,
                details: "impossible count or length 8 at byte 3994"))
    }

    @Test func damagedFile() {
        let shown = alert(.damaged, file: "truncated.gp5")
        #expect(shown.alert.messageText == "Can’t open “truncated.gp5”")
        #expect(
            shown.alert.informativeText
                == "The file looks damaged or cut short. Nothing was changed.")
        #expect(shown.alert.buttons.map(\.title) == ["OK", "Show in Finder"])
        #expect(shown.detailsText.stringValue == "impossible count or length 8 at byte 3994")
        #expect(!shown.isShowingDetails)
    }

    @Test func notAGuitarPro5File() {
        let shown = alert(.notGuitarPro5, file: "old-song.gp5")
        #expect(shown.alert.messageText == "“old-song.gp5” isn’t a Guitar Pro 5 file")
        #expect(
            shown.alert.informativeText
                == "Tab Editor opens files saved by Guitar Pro 5.00 or 5.10. Nothing was changed.")
    }

    @Test func noGuitarTrack() {
        let shown = alert(.noGuitarTrack, file: "bass.gp5")
        #expect(shown.alert.messageText == "Can’t open “bass.gp5”")
        #expect(
            shown.alert.informativeText == "It has no 6-string guitar track. Nothing was changed.")
    }

    @Test func detailsFoldOutAndTheAlertGrowsToFit() {
        let shown = alert(.damaged, file: "truncated.gp5")
        shown.alert.layout()
        let closedHeight = shown.alert.window.frame.height
        shown.toggleDetails()
        #expect(shown.isShowingDetails)
        #expect(shown.alert.window.frame.height > closedHeight)
        shown.toggleDetails()
        #expect(!shown.isShowingDetails)
    }
}
