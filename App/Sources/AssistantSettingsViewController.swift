import AppKit
import TabKit

/// Settings › AI (S9.5, B): who answers, the key or the address, and the model, and under them
/// what the marks in a proposed change mean. Only the Check button goes online, and only to ask
/// for the list of models.
final class AssistantSettingsViewController: NSViewController, NSTextFieldDelegate {
    /// How the last check, or keeping the key, went.
    enum Message: Equatable {
        case checking
        case works
        case problem(AssistantProblem)
        case notKept
        case notDeleted
    }

    static let size = NSSize(width: 800, height: 540)
    /// Where the names end; the controls start a little further on.
    private static let labelsEnd: CGFloat = 300
    private static let gap: CGFloat = 8
    private static let controlsWidth: CGFloat = 320
    /// In place of the key, which is never shown again: not even how long it is.
    private static let dots = String(repeating: "•", count: 20)
    private static let readme = "https://github.com/Kaiwen-W/tirando"

    private(set) var providerButtons: [NSButton] = []
    let keyField = NSSecureTextField()
    let addressField = NSTextField()
    let checkButton = NSButton(title: "Check", target: nil, action: nil)
    let removeButton = NSButton(title: "Remove Key", target: nil, action: nil)
    let modelPopUp = NSPopUpButton()
    let messageLabel = NSTextField(wrappingLabelWithString: "")
    let notSetUpNote = SettingsWindowController.note("Not set up. Choose who answers.")
    let privacyNote = NSTextField(wrappingLabelWithString: "")
    let helpLink = NSButton(title: "", target: nil, action: nil)
    let marksKey = MarksKeyView()

    var message: Message? { didSet { showSettings() } }
    /// The check that is going on.
    private(set) var checking: Task<Void, Never>?

    private let setting: AssistantSetting
    private let connect: (AssistantService) -> any AssistantConnection
    private let open: (URL) -> Void

    private let accessLabel = NSTextField(labelWithString: "")
    private let messageIcon = NSImageView()
    private let spinner = NSProgressIndicator()
    /// Everything that waits until somebody is chosen.
    private var details: [NSView] = []
    private var messageRow = NSView()
    private var accessRow = NSView()
    private let rows = NSStackView()

    /// `connect` and `open` (a page in the browser) are others in tests.
    init(
        setting: AssistantSetting = .shared,
        connect: @escaping (AssistantService) -> any AssistantConnection = {
            OnlineConnection(to: $0)
        },
        open: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) }
    ) {
        self.setting = setting
        self.connect = connect
        self.open = open
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        connectControls()
        view = makeContent()
        addressField.stringValue = setting.address
        showSettings()
        NotificationCenter.default.addObserver(
            self, selector: #selector(showSettings), name: AssistantSetting.didChange,
            object: setting)
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        stop()
    }

    // MARK: What it shows

    private var isChecking: Bool { message == .checking }

    @objc private func showSettings() {
        guard isViewLoaded else { return }
        let provider = setting.provider
        let isLocal = provider == .thisMac
        let hasKey = setting.hasKey
        for (button, choice) in zip(providerButtons, AssistantProvider.allCases) {
            button.state = choice == provider ? .on : .off
        }
        notSetUpNote.isHidden = provider != nil
        for view in details { view.isHidden = provider == nil }

        accessLabel.stringValue = isLocal ? "Address:" : "API key:"
        keyField.isHidden = isLocal
        addressField.isHidden = !isLocal
        if hasKey {
            keyField.stringValue = Self.dots
        } else if keyField.stringValue == Self.dots {
            keyField.stringValue = ""
        }
        keyField.isEditable = !hasKey && !isChecking
        keyField.isSelectable = keyField.isEditable
        addressField.isEditable = !isChecking
        checkButton.isHidden = !isLocal && hasKey
        removeButton.isHidden = isLocal || !hasKey
        let typed = isLocal ? addressField.stringValue : keyField.stringValue
        checkButton.isEnabled = !isChecking && !typed.trimmingCharacters(in: .whitespaces).isEmpty

        showModels(provider, hasKey: hasKey)
        showMessage(isLocal: isLocal)
        privacyNote.stringValue =
            isLocal
            ? "Nothing leaves this Mac."
            : "Your question and the song’s notes, title and artist are sent to OpenAI when you ask."
        helpLink.attributedTitle = NSAttributedString(
            string: isLocal ? "How to set up LM Studio" : "How to get a key",
            attributes: [
                .foregroundColor: NSColor.linkColor, .font: NSFont.systemFont(ofSize: 11),
            ])
    }

    private func showModels(_ provider: AssistantProvider?, hasKey: Bool) {
        modelPopUp.removeAllItems()
        guard let provider else { return }
        let models = setting.models(for: provider)
        // Not `addItems`, which leaves out a name that is there already.
        for model in models {
            modelPopUp.menu?.addItem(
                NSMenuItem(title: model.name, action: nil, keyEquivalent: ""))
        }
        modelPopUp.selectItem(
            at: setting.model(for: provider).flatMap(models.firstIndex(of:)) ?? -1)
        let isAnswering: Bool
        switch message {
        case .checking: isAnswering = false
        case .problem: isAnswering = provider == .openAI
        default: isAnswering = true
        }
        modelPopUp.isEnabled =
            isAnswering && !models.isEmpty && (provider == .thisMac || hasKey)
    }

    private func showMessage(isLocal: Bool) {
        messageRow.isHidden = message == nil || setting.provider == nil
        // A message belongs to the row above it.
        rows.setCustomSpacing(messageRow.isHidden ? rows.spacing : 6, after: accessRow)
        messageLabel.stringValue =
            switch message {
            case nil: ""
            case .checking: "Checking…"
            case .works: isLocal ? "LM Studio is answering." : "The key works."
            // This is Settings, where the message sends the player.
            case .problem(.keyRefused): "OpenAI didn't accept this key."
            case .problem(let problem): problem.message
            case .notKept: "The key works, but the Mac's Keychain couldn't keep it. Try again."
            case .notDeleted: "The Mac's Keychain couldn't delete the key. Try again."
            }
        let isGood = message == .works || message == .checking
        messageLabel.textColor = isGood ? .labelColor : Self.warning
        messageIcon.image = NSImage(
            systemSymbolName: isGood ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
            accessibilityDescription: isGood ? "Works" : "Problem")
        messageIcon.contentTintColor = isGood ? .systemGreen : Self.warning
        messageIcon.isHidden = isChecking
        spinner.isHidden = !isChecking
        if isChecking { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
    }

    /// Red that can be read as small text in both looks.
    private static let warning = NSColor(name: nil) { look in
        look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 1, green: 0.47, blue: 0.43, alpha: 1)
            : NSColor(srgbRed: 0.77, green: 0.11, blue: 0.09, alpha: 1)
    }

    // MARK: What it changes

    func controlTextDidChange(_ notification: Notification) {
        if message != nil { message = nil } else { showSettings() }
    }

    @objc private func providerClicked(_ sender: NSButton) {
        let provider = AssistantProvider.allCases[sender.tag]
        if provider != setting.provider { stop() }
        setting.provider = provider
        showSettings()  // also when it was on already
    }

    @objc private func modelChosen() {
        guard let provider = setting.provider else { return }
        let models = setting.models(for: provider)
        guard models.indices.contains(modelPopUp.indexOfSelectedItem) else { return }
        setting.choose(models[modelPopUp.indexOfSelectedItem], for: provider)
    }

    @objc private func removeKey() {
        do {
            try setting.removeKey()
            message = nil
        } catch { message = .notDeleted }
    }

    @objc private func openHelp() {
        let part = setting.provider == .thisMac ? "use-a-model-on-your-mac" : "use-openai"
        if let url = URL(string: "\(Self.readme)#\(part)") { open(url) }
    }

    @objc private func check() {
        guard checkButton.isEnabled, let provider = setting.provider else { return }
        let key = keyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let service: AssistantService
        var address: LocalAddress?
        switch provider {
        case .openAI: service = .openAI(AssistantKey(key))
        case .thisMac:
            do throws(AssistantProblem) {
                let typed = try LocalAddress(addressField.stringValue)
                service = .thisMac(typed)
                address = typed
            } catch {
                message = .problem(error)
                return
            }
        }
        message = .checking
        let connection = connect(service)
        checking = Task { [weak self] in
            let found: Result<[AssistantModel], AssistantProblem>
            do throws(AssistantProblem) {
                found = .success(try await service.models(connection: connection))
            } catch { found = .failure(error) }
            // Stopped: what it found is of no use any more.
            guard let self, !Task.isCancelled else { return }
            checking = nil
            switch found {
            case .success(let models): keep(models, key: key, address: address)
            case .failure(let problem): message = .problem(problem)
            }
        }
    }

    private func keep(_ models: [AssistantModel], key: String, address: LocalAddress?) {
        if let address {
            setting.address = address.text
            addressField.stringValue = address.text
            setting.setModels(models, for: .thisMac)
        } else {
            do { try setting.saveKey(key) } catch {
                message = .notKept
                return
            }
            setting.setModels(models, for: .openAI)
        }
        message = .works
    }

    /// Ends a check, and forgets how the last one went.
    func stop() {
        checking?.cancel()
        checking = nil
        message = nil
    }

    // MARK: Layout

    private func connectControls() {
        providerButtons = AssistantProvider.allCases.enumerated().map { index, provider in
            let button = NSButton(
                radioButtonWithTitle: provider.title, target: self,
                action: #selector(providerClicked))
            button.tag = index
            return button
        }
        keyField.placeholderString = "Paste your API key"
        for (field, name) in [(keyField, "API key"), (addressField, "Address")] {
            field.delegate = self
            field.target = self
            field.action = #selector(check)  // Return; not when the field is only left
            field.cell?.sendsActionOnEndEditing = false
            field.cell?.usesSingleLineMode = true
            field.cell?.isScrollable = true
            field.setAccessibilityLabel(name)
        }
        for (button, action) in [
            (checkButton, #selector(check)), (removeButton, #selector(removeKey)),
            (helpLink, #selector(openHelp)),
        ] {
            button.target = self
            button.action = action
        }
        modelPopUp.target = self
        modelPopUp.action = #selector(modelChosen)
        modelPopUp.setAccessibilityLabel("Model")
        modelPopUp.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        helpLink.isBordered = false
        privacyNote.font = .systemFont(ofSize: 11)
        privacyNote.textColor = .secondaryLabelColor
        for label in [privacyNote, messageLabel] { label.isSelectable = false }
        spinner.style = .spinning
        spinner.controlSize = .small
        // All the same size, so that nothing moves when one takes the other's place.
        for icon in [messageIcon, spinner] {
            NSLayoutConstraint.activate([
                icon.widthAnchor.constraint(equalToConstant: 16),
                icon.heightAnchor.constraint(equalToConstant: 16),
            ])
        }
    }

    /// A name on the left and what it sets on the right, in line with the other rows.
    /// `filling` takes the width the others leave.
    private func row(
        _ name: NSTextField?, _ views: [NSView], filling: [NSView] = [], indent: CGFloat = 0
    ) -> NSView {
        let controls = NSStackView(views: views)
        controls.spacing = Self.gap
        controls.alignment = name == nil ? .top : .firstBaseline
        let row = NSView()
        controls.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(controls)
        let start = Self.labelsEnd + Self.gap + indent
        var constraints = [
            controls.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: start),
            controls.topAnchor.constraint(equalTo: row.topAnchor),
            controls.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            row.widthAnchor.constraint(equalToConstant: Self.size.width),
        ]
        if !filling.isEmpty {
            controls.distribution = .fill
            for view in views {
                let priority: NSLayoutConstraint.Priority =
                    filling.contains(view) ? .init(1) : .required
                view.setContentHuggingPriority(priority, for: .horizontal)
            }
            constraints.append(
                controls.widthAnchor.constraint(equalToConstant: Self.controlsWidth))
        }
        if let name {
            name.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(name)
            constraints += [
                name.trailingAnchor.constraint(
                    equalTo: row.leadingAnchor, constant: Self.labelsEnd),
                name.firstBaselineAnchor.constraint(equalTo: controls.firstBaselineAnchor),
            ]
        }
        NSLayoutConstraint.activate(constraints)
        return row
    }

    private func makeContent() -> NSView {
        let who = row(NSTextField(labelWithString: "Who answers:"), providerButtons)
        (providerButtons[0].superview as? NSStackView)?.spacing = 24
        accessRow = row(
            accessLabel, [keyField, addressField, checkButton, removeButton],
            filling: [keyField, addressField])
        messageLabel.preferredMaxLayoutWidth = Self.controlsWidth - 24
        messageRow = row(nil, [messageIcon, spinner, messageLabel], filling: [messageLabel])
        let model = row(
            NSTextField(labelWithString: "Model:"), [modelPopUp], filling: [modelPopUp])
        let line = NSBox()
        line.boxType = .separator
        let lineRow = NSView()
        line.translatesAutoresizingMaskIntoConstraints = false
        lineRow.addSubview(line)
        privacyNote.preferredMaxLayoutWidth = Self.controlsWidth
        let privacy = row(nil, [privacyNote], filling: [privacyNote])
        let help = row(nil, [helpLink], indent: -2)  // a button's text begins 2 points in
        details = [accessRow, model, lineRow, privacy, help]

        for view in [
            who, row(nil, [notSetUpNote]), accessRow, messageRow, model, lineRow, privacy, help,
        ] { rows.addArrangedSubview(view) }
        rows.orientation = .vertical
        rows.alignment = .leading
        rows.spacing = 14
        let content = NSView(frame: NSRect(origin: .zero, size: Self.size))
        rows.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(rows)
        NSLayoutConstraint.activate([
            rows.topAnchor.constraint(equalTo: content.topAnchor, constant: 30),
            rows.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            line.leadingAnchor.constraint(equalTo: lineRow.leadingAnchor, constant: 172),
            line.widthAnchor.constraint(equalToConstant: 456),
            line.topAnchor.constraint(equalTo: lineRow.topAnchor, constant: 2),
            line.bottomAnchor.constraint(equalTo: lineRow.bottomAnchor),
        ])
        marksKey.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(marksKey)
        NSLayoutConstraint.activate([
            marksKey.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            marksKey.topAnchor.constraint(equalTo: rows.bottomAnchor, constant: 16),
        ])
        return content
    }
}
