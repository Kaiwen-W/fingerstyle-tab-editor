import AppKit
import Testing

@testable import TabEditor

/// View › Appearance (S7.4, A): the whole app light, dark or as the Mac is.
@MainActor
@Suite(.serialized) struct AppearanceTests {
    private func items() throws -> (view: NSMenu, choices: [NSMenuItem]) {
        let view = try #require(MainMenu.make().item(withTitle: "View")?.submenu)
        return (view, try #require(view.item(withTitle: "Appearance")?.submenu).items)
    }

    private func delegate() throws -> AppDelegate {
        try #require(NSApp.delegate as? AppDelegate)
    }

    private func ticks() throws -> [Bool] {
        let delegate = try delegate()
        return try items().choices.map {
            #expect(delegate.validateMenuItem($0))
            return $0.state == .on
        }
    }

    @Test func theMenuIsJustAboveZoomIn() throws {
        let (view, choices) = try items()
        #expect(choices.map(\.title) == ["Match System", "Light", "Dark"])
        let place = try #require(view.items.firstIndex { $0.title == "Appearance" })
        #expect(
            view.items[(place - 1)...(place + 2)].map(\.title) == ["", "Appearance", "", "Zoom In"])
    }

    @Test func itFollowsTheMacUntilChosenAndIsRemembered() throws {
        let name = "TabEditorTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let setting = AppearanceSetting(defaults: defaults)
        #expect(setting.style == .system && setting.style.appearance == nil)
        setting.style = .dark
        #expect(AppearanceSetting(defaults: defaults).style == .dark)
        #expect(setting.style.appearance?.name == .darkAqua)
        setting.style = .light
        #expect(AppearanceSetting(defaults: defaults).style.appearance?.name == .aqua)
        defaults.set("purple", forKey: "appearance")
        #expect(setting.style == .system)
    }

    /// Without a song open too: the app itself answers the menu, not a song's window.
    @Test func choosingChangesEveryWindowAtOnce() throws {
        let setting = AppearanceSetting.shared
        defer { setting.style = .system }
        let document = try TabDocument(
            contentsOf: TestFiles.softSpot, ofType: TabDocument.typeIdentifier)
        document.makeWindowControllers()
        defer { document.close() }
        let window = try #require(document.windowControllers.first?.window)
        let mac = NSApp.effectiveAppearance.name
        #expect(try ticks() == [true, false, false])
        for (index, look) in [(2, NSAppearance.Name.darkAqua), (1, .aqua)] {
            let item = try items().choices[index]
            #expect(NSApp.sendAction(try #require(item.action), to: nil, from: item))
            #expect(NSApp.appearance?.name == look && window.effectiveAppearance.name == look)
            #expect(try ticks() == (0..<3).map { $0 == index })
        }
        #expect(!document.isDocumentEdited)
        let system = try items().choices[0]
        #expect(NSApp.sendAction(try #require(system.action), to: nil, from: system))
        #expect(NSApp.appearance == nil && window.effectiveAppearance.name == mac)
    }
}
