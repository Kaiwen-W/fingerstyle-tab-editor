import AppKit
import TabKit

/// The panel down the right of the song window, shared by the techniques of the note at the
/// cursor, a list for each hand, the settings of its bar (S3.7, S3.8) and the chat about the song
/// (S9.6): Left | Right | Bar | Ask at the top. Its edge can be dragged; as it narrows the keys go, then all the text, and only symbols are left.
final class SidePanelViewController: NSViewController {
    enum Tab { case left, right, bar, ask }
    private static let tabs = [Tab.left, .right, .bar, .ask]

    static let narrowest: CGFloat = 52
    static let widest: CGFloat = 340
    /// The bar's controls need this much; below it each setting is a row that opens the panel.
    private static let narrowestBarControls: CGFloat = 216
    /// Below this Ask is a symbol that opens it again.
    static let narrowestAsk: CGFloat = 216

    let tabSwitch = VoiceSwitch(
        ["Left", "Right", "Bar", "Ask"], segmentWidth: 56, label: "Panel",
        toolTip: "What the panel shows: the left hand’s techniques, the right hand’s, the bar, "
            + "or questions about the song (⌘J)")
    let techniques = TechniquePanelViewController()
    let bar: BarPanelViewController
    let ask: AskPanelViewController
    private(set) var barSymbols: [BarPanelViewController.Row: PanelButton] = [:]
    var closeButton: NSButton { bar.closeButton }
    private let barList = PanelListView()
    private var tabSymbols: [PanelButton] = []

    var tab = Tab.left {
        didSet {
            guard tab != oldValue else { return }
            if tab == .left || tab == .right { handTab = tab }
            showTab()
        }
    }
    /// Left or Right, whichever was shown last.
    private(set) var handTab = Tab.left
    /// Left, Right, Bar or Ask was clicked.
    var onTab: ((Tab) -> Void)?
    /// A setting's symbol was clicked while there was no room for its controls.
    var onOpenRow: ((BarPanelViewController.Row) -> Void)?

    init(bar: BarPanelViewController, ask: AskPanelViewController) {
        self.bar = bar
        self.ask = ask
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let background = BarPanelBackground(
            frame: NSRect(x: 0, y: 0, width: BarPanelViewController.width, height: 600))
        background.onKey = { [weak self] key in
            // While a question is typed, no key opens the bar's settings.
            guard let self, tab != .ask else { return false }
            return bar.onKey?(key) ?? false
        }
        tabSwitch.target = self
        tabSwitch.action = #selector(tabClicked)
        tabSymbols = [
            PanelButton("Left hand", symbol: .leftHand) { [weak self] in self?.choose(.left) },
            PanelButton("Right hand", symbol: .rightHand) { [weak self] in
                self?.choose(.right)
            },
            PanelButton("Bar", symbol: .bar) { [weak self] in self?.choose(.bar) },
            PanelButton("Ask", key: "⌘J", symbol: .ask) { [weak self] in self?.choose(.ask) },
        ]
        for button in tabSymbols { button.detail = .symbols }
        for row in BarPanelViewController.Row.allCases {
            barSymbols[row] = PanelButton(row.title, key: row.keyLabel, symbol: row.symbol) {
                [weak self] in
                self?.barSymbols[row]?.state = .off  // it opens a setting; it is never "on"
                self?.onOpenRow?(row)
            }
        }
        barList.add(BarPanelViewController.Row.allCases.compactMap { barSymbols[$0] })
        barList.place = { [weak self] width in self?.placeBarRows(width: width) ?? 0 }
        addChild(techniques)
        addChild(bar)
        addChild(ask)
        for view in [tabSwitch, ask.newChatButton, closeButton] + tabSymbols
            + [techniques.view, bar.view, barList, ask.view]
        {
            background.addSubview(view)
        }
        view = background
        showTab()
    }

    private func choose(_ tab: Tab) {
        onTab?(tab)
        showTab()  // pressing the one that is on leaves it on
    }

    @objc private func tabClicked(_ sender: NSSegmentedControl) {
        guard Self.tabs.indices.contains(sender.selectedSegment) else { return }
        choose(Self.tabs[sender.selectedSegment])
    }

    private func showTab() {
        tabSwitch.selectedSegment = Self.tabs.firstIndex(of: tab) ?? 0
        techniques.hand = handTab == .right ? .right : .left
        for (button, own) in zip(tabSymbols, Self.tabs) {
            button.state = tab == own ? .on : .off
        }
        guard isViewLoaded else { return }
        placeEverything()
    }

    /// Filled in with the accent colour, or grey in a background window.
    func showActive(_ isActive: Bool) {
        tabSwitch.isActive = isActive
        for view in tabSymbols { view.isActive = isActive }
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        placeEverything()
    }

    private func placeEverything() {
        let bounds = view.bounds
        let detail = PanelDetail(width: bounds.width)
        let isAsk = tab == .ask
        let isSymbols = detail == .symbols || (isAsk && bounds.width < Self.narrowestAsk)
        var top = bounds.maxY - view.safeAreaInsets.top
        tabSwitch.isHidden = isSymbols
        for view in tabSymbols { view.isHidden = !isSymbols }
        ask.newChatButton.isHidden = isSymbols || !isAsk
        if isSymbols {
            closeButton.frame = NSRect(x: bounds.midX - 12, y: top - 30, width: 24, height: 24)
            top -= 32
            for button in tabSymbols {
                button.frame = NSRect(
                    x: bounds.midX - 18, y: top - PanelButton.height, width: 36,
                    height: PanelButton.height)
                top -= PanelButton.height + 1
            }
            top -= 7
        } else {
            let width = tabSwitch.fit(room: bounds.width - (isAsk ? 80 : 52), widest: 56)
            tabSwitch.frame = NSRect(x: 12, y: top - 31, width: width, height: 20)
            closeButton.frame = NSRect(x: bounds.maxX - 34, y: top - 33, width: 24, height: 24)
            ask.newChatButton.frame = closeButton.frame.offsetBy(dx: -26, dy: 0)
            top -= 38
        }
        let rest = NSRect(x: 0, y: 0, width: bounds.width, height: max(0, top))
        let hasBarControls = bounds.width >= Self.narrowestBarControls
        techniques.detail = detail
        techniques.view.isHidden = tab == .bar || isAsk
        techniques.view.frame = rest
        bar.view.isHidden = tab != .bar || !hasBarControls
        bar.view.frame = NSRect(
            x: 0, y: 0, width: max(bounds.width, Self.narrowestBarControls), height: rest.height)
        barList.isHidden = tab != .bar || hasBarControls
        barList.frame = NSRect(
            x: 1, y: 0, width: max(0, bounds.width - 1), height: rest.height)
        ask.view.isHidden = !isAsk || isSymbols
        ask.view.frame = NSRect(
            x: 1, y: 0, width: max(0, bounds.width - 1), height: rest.height)
        for button in barSymbols.values { button.detail = detail }
        barList.placeRows()
    }

    private func placeBarRows(width: CGFloat) -> CGFloat {
        let isSymbols = PanelDetail(width: view.bounds.width) == .symbols
        var y: CGFloat = 2
        for row in BarPanelViewController.Row.allCases {
            barSymbols[row]?.frame = NSRect(
                x: isSymbols ? (width - 36) / 2 : 12, y: y, width: isSymbols ? 36 : width - 24,
                height: PanelButton.height)
            y += PanelButton.height + 3
        }
        return y
    }
}
