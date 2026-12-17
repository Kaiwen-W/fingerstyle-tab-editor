import AppKit
import Testing

@testable import TabEditor

@MainActor
@Suite struct AppShellTests {
    @Test func appRunsWithOurDelegate() {
        #expect(NSApp.delegate is AppDelegate)
    }

    @Test func appIsLinkedToTheEngine() {
        #expect(AppDelegate.engineVersion == "0.1.0")
    }
}
