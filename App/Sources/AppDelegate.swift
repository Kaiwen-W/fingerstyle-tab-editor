import AppKit
import TabKit

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let engineVersion = TabKit.version

    private let options: LaunchOptions
    private var window: NSWindow?

    init(options: LaunchOptions) {
        self.options = options
    }

    static func main() {
        let options: LaunchOptions
        do {
            options = try LaunchOptions.parse(CommandLine.arguments)
        } catch {
            fail("error: \(error)", exitCode: 2)
        }
        let app = NSApplication.shared
        if options.screenshotURL != nil {
            app.setActivationPolicy(.accessory)  // no Dock icon, no focus stealing
        }
        let delegate = AppDelegate(options: options)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let appearance = options.appearance {
            NSApp.appearance = NSAppearance(named: appearance == .dark ? .darkAqua : .aqua)
        }
        NSApp.mainMenu = Self.makeMainMenu()
        let window = makePlaceholderWindow()
        self.window = window

        if let url = options.screenshotURL {
            do {
                try WindowSnapshot.write(window, to: url)
                exit(0)
            } catch {
                Self.fail("error: screenshot failed: \(error)", exitCode: 1)
            }
        }

        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private static func fail(_ message: String, exitCode: Int32) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(exitCode)
    }

    private static func makeMainMenu() -> NSMenu {
        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: "Quit Tab Editor",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        let appMenuItem = NSMenuItem()
        appMenuItem.submenu = appMenu
        let mainMenu = NSMenu()
        mainMenu.addItem(appMenuItem)
        return mainMenu
    }

    private func makePlaceholderWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 200),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Tab Editor"
        window.isReleasedWhenClosed = false
        let label = NSTextField(labelWithString: "Tab Editor — engine \(Self.engineVersion)")
        label.frame = NSRect(x: 20, y: 90, width: 440, height: 20)
        window.contentView?.addSubview(label)
        window.center()
        return window
    }
}
