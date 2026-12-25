import AppKit
import Network
import TabKit
import Testing

@testable import TabEditor

/// Settings › AI (S9.5, B): who answers, the key, the address and the model. Saved answers, a
/// settings store and a key store of its own: never online, and never the real Keychain.
@MainActor
@Suite final class AssistantSettingTests {
    private static let secret = "sk-proj-VerySecret123456789"

    /// Gives one saved answer, and counts.
    private actor SavedAnswer: AssistantConnection {
        enum Saved: Sendable {
            case models([String])
            case status(Int)
            case failure(URLError.Code)
            /// Never answers.
            case silence
        }

        private var saved: Saved
        private(set) var count = 0
        init(_ saved: Saved) { self.saved = saved }
        func change(to saved: Saved) { self.saved = saved }

        func send(_ request: URLRequest) async throws -> (data: Data, status: Int) {
            count += 1
            switch saved {
            case .models(let names):
                let items = names.map { #"{"id": "\#($0)"}"# }.joined(separator: ",")
                return (Data(#"{"data": [\#(items)]}"#.utf8), 200)
            case .status(let status): return (Data("{}".utf8), status)
            case .failure(let code): throw URLError(code)
            case .silence:
                try await Task.sleep(for: .seconds(600))
                throw URLError(.timedOut)
            }
        }
    }

    private let suiteName = "TabEditorTests-\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let keys = MemoryKeyStore()
    private let setting: AssistantSetting
    private var opened: [URL] = []

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suiteName))
        setting = AssistantSetting(defaults: defaults, keys: keys)
    }

    private func tidy() { defaults.removePersistentDomain(forName: suiteName) }

    private let openAIModels = SavedAnswer.Saved.models(["gpt-6.3-astra", "gpt-6.2-sol"])
    private let localModels = SavedAnswer.Saved.models(["qwen/qwen4-35b-a3b", "google/gemma-4-12b"])

    private func page(_ connection: SavedAnswer) -> AssistantSettingsViewController {
        let page = AssistantSettingsViewController(
            setting: setting, connect: { _ in connection },
            open: { [weak self] in self?.opened.append($0) })
        page.view.layoutSubtreeIfNeeded()
        return page
    }

    private func type(_ text: String, in field: NSTextField) {
        field.stringValue = text
        NotificationCenter.default.post(
            name: NSControl.textDidChangeNotification, object: field)
    }

    private func check(_ page: AssistantSettingsViewController) async {
        page.checkButton.performClick(nil)
        await page.checking?.value
    }

    private func choose(_ provider: AssistantProvider, on page: AssistantSettingsViewController) {
        page.providerButtons[provider == .openAI ? 0 : 1].performClick(nil)
    }

    /// What can be seen, from top to bottom.
    private func seen(_ page: AssistantSettingsViewController) -> [String] {
        let views: [(String, NSView)] = [
            ("not set up", page.notSetUpNote), ("key", page.keyField),
            ("address", page.addressField), ("check", page.checkButton),
            ("remove", page.removeButton), ("message", page.messageLabel),
            ("model", page.modelPopUp), ("privacy", page.privacyNote), ("help", page.helpLink),
        ]
        return views.filter { !$0.1.isHiddenOrHasHiddenAncestor }.map(\.0)
    }

    // MARK: What is remembered

    @Test func nothingIsSetUpAtFirst() {
        defer { tidy() }
        #expect(setting.provider == nil && !setting.hasKey)
        #expect(setting.address == "http://localhost:1234")
        for provider in AssistantProvider.allCases {
            #expect(setting.models(for: provider).isEmpty && setting.model(for: provider) == nil)
        }
    }

    @Test func choicesAreRememberedAndTold() throws {
        defer { tidy() }
        var told = 0
        let watch = NotificationCenter.default.addObserver(
            forName: AssistantSetting.didChange, object: setting, queue: nil
        ) { _ in MainActor.assumeIsolated { told += 1 } }
        defer { NotificationCenter.default.removeObserver(watch) }
        setting.provider = .thisMac
        setting.address = "http://localhost:8080"
        setting.setModels(["a", "b"].map(AssistantModel.init(id:)), for: .thisMac)
        setting.setModels(
            ["gpt-6.3-astra", "gpt-6.2-sol"].map(AssistantModel.init(id:)), for: .openAI)
        #expect(told == 4)
        setting.provider = .thisMac
        #expect(told == 4)
        let again = AssistantSetting(defaults: defaults, keys: keys)
        #expect(again.provider == .thisMac && again.address == "http://localhost:8080")
        #expect(again.model(for: .thisMac)?.id == "a")
        #expect(again.model(for: .openAI)?.id == "gpt-6.2-sol")
        // A choice stays while the list still has it.
        again.choose(AssistantModel(id: "b"), for: .thisMac)
        again.setModels(["c", "b"].map(AssistantModel.init(id:)), for: .thisMac)
        #expect(again.model(for: .thisMac)?.id == "b")
        again.setModels(["c"].map(AssistantModel.init(id:)), for: .thisMac)
        #expect(again.model(for: .thisMac)?.id == "c")
    }

    /// The switch that gives test runs their own settings gives them their own keys too.
    @Test func testsNeverTouchTheRealKeychain() {
        #expect(AppSettings.keys is MemoryKeyStore)
        #expect(AppSettings.keys(environment: [AppSettings.testSwitch: "1"]) is MemoryKeyStore)
        #expect(AppSettings.keys(environment: [:]) is KeychainStore)
    }

    // MARK: The page

    @Test func openingItSendsNothing() async throws {
        defer { tidy() }
        try setting.saveKey(Self.secret)
        setting.setModels([AssistantModel(id: "gpt-6.2-sol")], for: .openAI)
        for provider in [nil] + AssistantProvider.allCases {
            setting.provider = provider
            let connection = SavedAnswer(openAIModels)
            let page = page(connection)
            page.viewWillAppear()
            page.viewDidAppear()
            await Task.yield()
            #expect(page.checking == nil)
            #expect(await connection.count == 0)
        }
    }

    @Test func itStartsNotSetUp() {
        defer { tidy() }
        let page = page(SavedAnswer(openAIModels))
        #expect(page.providerButtons.map(\.title) == ["OpenAI", "This Mac"])
        #expect(page.providerButtons.allSatisfy { $0.state == .off })
        #expect(seen(page) == ["not set up"])
        #expect(page.notSetUpNote.stringValue == "Not set up. Choose who answers.")
        choose(.openAI, on: page)
        #expect(setting.provider == .openAI)
        #expect(page.providerButtons.map { $0.state == .on } == [true, false])
        #expect(seen(page) == ["key", "check", "model", "privacy", "help"])
        #expect(page.keyField.placeholderString == "Paste your API key")
        #expect(!page.checkButton.isEnabled && !page.modelPopUp.isEnabled)
        #expect(
            page.privacyNote.stringValue
                == "Your question and the song’s notes, title and artist are sent to OpenAI when you ask."
        )
    }

    @Test func aKeyThatWorksIsKept() async throws {
        defer { tidy() }
        let connection = SavedAnswer(openAIModels)
        let page = page(connection)
        choose(.openAI, on: page)
        type("  \(Self.secret)\n", in: page.keyField)
        #expect(page.checkButton.isEnabled && !setting.hasKey)
        await check(page)
        #expect(await connection.count == 1)
        #expect(page.messageLabel.stringValue == "The key works.")
        #expect(setting.hasKey && keys.secret == Self.secret)
        #expect(seen(page) == ["key", "remove", "message", "model", "privacy", "help"])
        // It is never shown again, not even as as many dots.
        #expect(!page.keyField.isEditable)
        #expect(!page.keyField.stringValue.contains("sk-"))
        #expect(page.keyField.stringValue.count != Self.secret.count)
        #expect(page.modelPopUp.isEnabled)
        #expect(page.modelPopUp.itemTitles == ["GPT-6.3 Astra", "GPT-6.2 Sol"])
        #expect(page.modelPopUp.titleOfSelectedItem == "GPT-6.2 Sol")
        // Not in the preferences.
        let kept = "\(defaults.persistentDomain(forName: suiteName) ?? [:])"
        #expect(kept.contains("gpt-6.2-sol") && !kept.contains("Secret"))

        page.modelPopUp.selectItem(at: 0)
        page.modelPopUp.sendAction(page.modelPopUp.action, to: page.modelPopUp.target)
        #expect(setting.model(for: .openAI)?.id == "gpt-6.3-astra")
        // As it is found the next time.
        let next = self.page(connection)
        #expect(seen(next) == ["key", "remove", "model", "privacy", "help"])
        #expect(next.modelPopUp.titleOfSelectedItem == "GPT-6.3 Astra" && next.modelPopUp.isEnabled)
    }

    @Test func aRefusedKeyIsNotKept() async throws {
        defer { tidy() }
        let connection = SavedAnswer(.status(401))
        let page = page(connection)
        choose(.openAI, on: page)
        type(Self.secret, in: page.keyField)
        await check(page)
        // Not "Check it in Settings": this is Settings.
        #expect(page.messageLabel.stringValue == "OpenAI didn't accept this key.")
        #expect(!setting.hasKey && keys.secret == nil && !page.modelPopUp.isEnabled)
        // It can be put right and tried again.
        #expect(page.keyField.isEditable && page.checkButton.isEnabled)
        type(Self.secret + "0", in: page.keyField)
        #expect(!seen(page).contains("message"))
        await connection.change(to: .failure(.notConnectedToInternet))
        await check(page)
        #expect(page.messageLabel.stringValue == "There's no internet connection.")
        #expect(!setting.hasKey)
        await connection.change(to: openAIModels)
        await check(page)
        #expect(page.messageLabel.stringValue == "The key works." && setting.hasKey)
    }

    @Test func aKeyThatCanNotBeKeptIsSaid() async throws {
        defer { tidy() }
        keys.isBroken = true
        let page = page(SavedAnswer(openAIModels))
        choose(.openAI, on: page)
        type(Self.secret, in: page.keyField)
        await check(page)
        #expect(
            page.messageLabel.stringValue
                == "The key works, but the Mac's Keychain couldn't keep it. Try again.")
        #expect(!setting.hasKey && page.checkButton.isEnabled && !page.modelPopUp.isEnabled)
    }

    @Test func removeKeyDeletesIt() async throws {
        defer { tidy() }
        let page = page(SavedAnswer(openAIModels))
        choose(.openAI, on: page)
        type(Self.secret, in: page.keyField)
        await check(page)
        page.removeButton.performClick(nil)
        #expect(!setting.hasKey && keys.secret == nil)
        #expect(seen(page) == ["key", "check", "model", "privacy", "help"])
        #expect(page.keyField.isEditable && page.keyField.stringValue.isEmpty)
        #expect(!page.checkButton.isEnabled && !page.modelPopUp.isEnabled)
        #expect(setting.models(for: .openAI).isEmpty)
        // Still there when it can't be deleted, and that is said.
        type(Self.secret, in: page.keyField)
        await check(page)
        keys.isBroken = true
        page.removeButton.performClick(nil)
        #expect(setting.hasKey && seen(page).contains("remove"))
        #expect(
            page.messageLabel.stringValue
                == "The Mac's Keychain couldn't delete the key. Try again.")
    }

    @Test func aModelOnThisMac() async throws {
        defer { tidy() }
        let connection = SavedAnswer(localModels)
        let page = page(connection)
        choose(.thisMac, on: page)
        #expect(seen(page) == ["address", "check", "model", "privacy", "help"])
        #expect(page.addressField.stringValue == "http://localhost:1234")
        #expect(page.checkButton.isEnabled && !page.modelPopUp.isEnabled)
        #expect(page.privacyNote.stringValue == "Nothing leaves this Mac.")
        await check(page)
        #expect(page.messageLabel.stringValue == "LM Studio is answering.")
        #expect(page.modelPopUp.itemTitles == ["qwen/qwen4-35b-a3b", "google/gemma-4-12b"])
        #expect(page.modelPopUp.isEnabled && !setting.hasKey)

        await connection.change(to: .failure(.cannotConnectToHost))
        await check(page)
        #expect(
            page.messageLabel.stringValue
                == "LM Studio isn't answering. Open it and start its server.")
        // The choice stays for when it answers again.
        #expect(page.modelPopUp.titleOfSelectedItem == "qwen/qwen4-35b-a3b")
        #expect(!page.modelPopUp.isEnabled)
    }

    @Test func onlyAnAddressOnThisMac() async throws {
        defer { tidy() }
        let connection = SavedAnswer(localModels)
        let page = page(connection)
        choose(.thisMac, on: page)
        type("http://192.168.1.4:1234", in: page.addressField)
        await check(page)
        #expect(
            page.messageLabel.stringValue
                == "This has to be an address on this Mac, such as http://localhost:1234.")
        #expect(await connection.count == 0)
        #expect(setting.address == "http://localhost:1234")
        type("localhost:11434/v1", in: page.addressField)
        await check(page)
        // As it was understood.
        #expect(setting.address == "http://localhost:11434")
        #expect(page.addressField.stringValue == "http://localhost:11434")
        type("", in: page.addressField)
        #expect(!page.checkButton.isEnabled)
    }

    /// An answer that comes too late changes nothing.
    @Test(.timeLimit(.minutes(1))) func leavingStopsACheck() async throws {
        defer { tidy() }
        for leave in ["who", "close"] {
            let page = page(SavedAnswer(.silence))
            setting.provider = .openAI
            type(Self.secret, in: page.keyField)
            page.checkButton.performClick(nil)
            let checking = try #require(page.checking)
            #expect(page.messageLabel.stringValue == "Checking…" && !page.checkButton.isEnabled)
            #expect(!page.keyField.isEditable)
            if leave == "who" { choose(.thisMac, on: page) } else { page.viewDidDisappear() }
            await checking.value
            #expect(page.checking == nil && !setting.hasKey, "\(leave)")
            #expect(!seen(page).contains("message"), "\(leave)")
        }
    }

    @Test func helpOpensTheReadme() {
        defer { tidy() }
        let page = page(SavedAnswer(openAIModels))
        choose(.openAI, on: page)
        #expect(page.helpLink.title == "How to get a key")
        page.helpLink.performClick(nil)
        choose(.thisMac, on: page)
        #expect(page.helpLink.title == "How to set up LM Studio")
        page.helpLink.performClick(nil)
        #expect(
            opened.map(\.absoluteString) == [
                "https://github.com/Kaiwen-W/tirando#use-openai",
                "https://github.com/Kaiwen-W/tirando#use-a-model-on-your-mac",
            ])
    }

    /// The page the links lead to.
    @Test func theReadmeHasThoseParts() throws {
        let readme = try String(contentsOf: TestFiles.url("README.md"), encoding: .utf8)
        for heading in ["### Use OpenAI\n", "### Use a model on your Mac\n"] {
            #expect(readme.contains(heading), "\(heading)")
        }
        #expect(!readme.contains("It never goes online"))
    }

    // MARK: A real server on this Mac

    /// Answers every request on 127.0.0.1 the same way, or never.
    private final class SmallServer: Sendable {
        let listener: NWListener

        init(answer: String?) async throws {
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
            listener = try NWListener(using: parameters)
            listener.newConnectionHandler = { connection in
                connection.start(queue: .global())
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { _, _, _, _ in
                    guard let answer else { return }
                    let head =
                        "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n"
                        + "Content-Length: \(answer.utf8.count)\r\nConnection: close\r\n\r\n"
                    connection.send(
                        content: Data((head + answer).utf8),
                        completion: .contentProcessed { _ in connection.cancel() })
                }
            }
            let listener = listener
            try await withCheckedThrowingContinuation {
                (ready: CheckedContinuation<Void, any Error>) in
                listener.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        listener.stateUpdateHandler = nil
                        ready.resume()
                    case .failed(let error):
                        listener.stateUpdateHandler = nil
                        ready.resume(throwing: error)
                    default: break
                    }
                }
                listener.start(queue: .global())
            }
        }

        func service() throws -> AssistantService {
            let port = try #require(listener.port)
            return .thisMac(try LocalAddress("http://localhost:\(port.rawValue)"))
        }
    }

    /// macOS lets the app use plain http for a server on this Mac.
    @Test(.timeLimit(.minutes(1))) func theAppReachesAServerOnThisMac() async throws {
        let server = try await SmallServer(answer: #"{"data": [{"id": "a-model"}]}"#)
        defer { server.listener.cancel() }
        let service = try server.service()
        let models = try await service.models(connection: OnlineConnection(to: service))
        #expect(models == [AssistantModel(id: "a-model")])
    }

    /// A check gives up soon, though a chat may wait long for its answer.
    @Test(.timeLimit(.minutes(1))) func aSilentServerIsGivenUp() async throws {
        let server = try await SmallServer(answer: nil)
        defer { server.listener.cancel() }
        let service = try server.service()
        await #expect(throws: AssistantProblem.tooSlow("LM Studio")) {
            try await service.models(connection: OnlineConnection(to: service), timeout: 1)
        }
    }
}
