import AppKit
import GiddyupKit

/// What the menu shows and what it can change. `AppController` is the real one.
@MainActor
protocol StatusMenuModel: AnyObject {
    var isSoundEnabled: Bool { get }
    var isVoiceActivationEnabled: Bool { get }
    var voiceStatus: VoiceTrigger.Status { get }
    var agentsOnStage: [AgentKind] { get }
    func customYelpName(for kind: AgentKind) -> String?

    func crackWhip()
    func setSoundEnabled(_ enabled: Bool)
    func setVoiceActivationEnabled(_ enabled: Bool)
    func setAgent(_ kind: AgentKind, onStage: Bool)
    func chooseYelp(for kind: AgentKind)
    func useBuiltInYelp(for kind: AgentKind)
    func previewYelp(for kind: AgentKind)
}

/// The menu bar item: a cowboy hat with the app's menu hanging off it.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let builder: StatusMenuBuilder

    init(model: StatusMenuModel) {
        builder = StatusMenuBuilder(model: model)
        super.init()

        if let button = item.button {
            button.image = MenuBarIcon.image()
            button.toolTip = "Giddyup"
            button.setAccessibilityLabel("Giddyup")
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    /// Rebuilt every time it opens, so ticks and status always match reality.
    func menuNeedsUpdate(_ menu: NSMenu) {
        builder.populate(menu)
    }
}

/// Builds the app's menu from the current state of a `StatusMenuModel`.
@MainActor
final class StatusMenuBuilder: NSObject {
    private weak var model: StatusMenuModel?

    init(model: StatusMenuModel) {
        self.model = model
    }

    func populate(_ menu: NSMenu) {
        menu.removeAllItems()
        // Items are enabled and disabled by hand: the last agent on stage cannot leave.
        menu.autoenablesItems = false
        guard let model else { return }

        menu.addItem(item("Crack the Whip", #selector(crackWhip)))
        menu.addItem(.separator())

        menu.addItem(item("Voice Activation", #selector(toggleVoice), checked: model.isVoiceActivationEnabled))
        if let hint = Self.voiceHint(enabled: model.isVoiceActivationEnabled, status: model.voiceStatus) {
            let line = NSMenuItem(title: hint, action: nil, keyEquivalent: "")
            line.isEnabled = false
            line.indentationLevel = 1
            menu.addItem(line)
        }
        menu.addItem(item("Sound Effects", #selector(toggleSound), checked: model.isSoundEnabled))
        menu.addItem(.separator())

        menu.addItem(.sectionHeader(title: "Agents"))
        let onStage = model.agentsOnStage
        for kind in AgentKind.allCases {
            let isOn = onStage.contains(kind)
            let entry = item(kind.displayName, #selector(toggleAgent(_:)), checked: isOn, kind: kind)
            // The cowboy needs someone to whip: the last agent standing stays.
            entry.isEnabled = !(isOn && onStage.count == 1)
            menu.addItem(entry)
        }

        let yelps = NSMenuItem(title: "Yelp Sounds", action: nil, keyEquivalent: "")
        yelps.submenu = yelpMenu(for: model)
        menu.addItem(yelps)
        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit Giddyup", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    /// The line under "Voice Activation" saying what it is up to.
    static func voiceHint(enabled: Bool, status: VoiceTrigger.Status) -> String? {
        guard enabled else { return nil }
        switch status {
        case .off, .starting: return "Starting…"
        case .listening: return "Say \"faster, faster, faster\""
        case .failed(let problem): return problem.summary
        }
    }

    private func yelpMenu(for model: StatusMenuModel) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for kind in AgentKind.allCases {
            let custom = model.customYelpName(for: kind)
            let choices = NSMenu()
            choices.autoenablesItems = false
            choices.addItem(item("8-Bit Yelp", #selector(useBuiltInYelp(_:)), checked: custom == nil, kind: kind))
            if let custom {
                choices.addItem(item(custom, #selector(previewYelp(_:)), checked: true, kind: kind))
            }
            choices.addItem(item("Choose Sound File…", #selector(chooseYelp(_:)), kind: kind))
            choices.addItem(.separator())
            choices.addItem(item("Play", #selector(previewYelp(_:)), kind: kind))

            let entry = NSMenuItem(title: kind.displayName, action: nil, keyEquivalent: "")
            entry.submenu = choices
            menu.addItem(entry)
        }
        return menu
    }

    private func item(_ title: String, _ action: Selector, checked: Bool = false, kind: AgentKind? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = checked ? .on : .off
        item.representedObject = kind?.rawValue
        return item
    }

    private func kind(of sender: NSMenuItem) -> AgentKind? {
        (sender.representedObject as? String).flatMap(AgentKind.init(rawValue:))
    }

    // MARK: - Actions

    @objc private func crackWhip() {
        model?.crackWhip()
    }

    @objc private func toggleVoice() {
        guard let model else { return }
        model.setVoiceActivationEnabled(!model.isVoiceActivationEnabled)
    }

    @objc private func toggleSound() {
        guard let model else { return }
        model.setSoundEnabled(!model.isSoundEnabled)
    }

    @objc private func toggleAgent(_ sender: NSMenuItem) {
        guard let model, let kind = kind(of: sender) else { return }
        model.setAgent(kind, onStage: !model.agentsOnStage.contains(kind))
    }

    @objc private func chooseYelp(_ sender: NSMenuItem) {
        guard let kind = kind(of: sender) else { return }
        model?.chooseYelp(for: kind)
    }

    @objc private func useBuiltInYelp(_ sender: NSMenuItem) {
        guard let kind = kind(of: sender) else { return }
        model?.useBuiltInYelp(for: kind)
    }

    @objc private func previewYelp(_ sender: NSMenuItem) {
        guard let kind = kind(of: sender) else { return }
        model?.previewYelp(for: kind)
    }
}
