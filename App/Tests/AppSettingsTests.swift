import Foundation
import Testing

@testable import TabEditor

/// The tests neither read nor change the settings of the app you use: turning on Staff + Tab
/// there once made ten tests fail.
@MainActor
@Suite struct AppSettingsTests {
    @Test func testsHaveSettingsOfTheirOwn() throws {
        try #require(AppSettings.store !== UserDefaults.standard)
        let key = "AppSettingsTests-\(UUID().uuidString)"
        AppSettings.store.set(true, forKey: key)
        defer { AppSettings.store.removeObject(forKey: key) }
        #expect(UserDefaults.standard.object(forKey: key) == nil)
    }

    @Test func withoutTheTestsSwitchTheyAreTheRealOnes() {
        #expect(AppSettings.store(environment: [:]) === UserDefaults.standard)
    }
}
