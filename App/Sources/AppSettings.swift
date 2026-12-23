import Foundation

/// Where the app keeps its settings. Test runs get a store of their own (project.yml sets the
/// switch), so they neither read nor change the settings of the app you use.
@MainActor
enum AppSettings {
    static let testSwitch = "TAB_EDITOR_TEST_SETTINGS"

    static let store = store(environment: ProcessInfo.processInfo.environment)

    static func store(environment: [String: String]) -> UserDefaults {
        guard environment[testSwitch] != nil else { return .standard }
        // One for each run, so runs at the same time don't share it.
        let name = "local.tabeditor.tests-\(ProcessInfo.processInfo.processIdentifier)"
        guard let store = UserDefaults(suiteName: name) else { return .standard }
        store.removePersistentDomain(forName: name)  // left by an older run with this number
        return store
    }
}
