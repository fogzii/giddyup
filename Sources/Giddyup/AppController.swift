import AppKit
import AVFoundation
import GiddyupKit
import OSLog
import UniformTypeIdentifiers

/// Ties the app together: the stage, its sound, voice activation, the saved settings
/// and the menu that controls them.
@MainActor
final class AppController: StatusMenuModel {
    let overlay: OverlayController
    let sound: SoundPlayer
    let voice = VoiceTrigger()
    private let settings: Settings
    private let yelps: YelpLibrary
    private var statusItem: StatusItemController?
    /// Set when the user has just asked for voice activation, so that a failure to
    /// start is explained to them. Failures at launch are only shown in the menu.
    private var explainsVoiceFailure = false

    private static let log = Logger(subsystem: "app.giddyup.Giddyup", category: "stage")

    /// - Parameters:
    ///   - settings: Where choices are saved.
    ///   - yelps: Where custom yelp sounds are kept.
    ///   - sound: The player to use. Tests pass a silent one.
    ///   - showsStatusItem: Whether to put the hat in the menu bar. Tests leave it out.
    init(settings: Settings, yelps: YelpLibrary, sound: SoundPlayer? = nil, showsStatusItem: Bool = true) throws {
        self.settings = settings
        self.yelps = yelps
        overlay = try OverlayController(agents: settings.agents)
        self.sound = try sound ?? SoundPlayer()
        self.sound.isEnabled = settings.soundEnabled
        restoreCustomYelps()

        overlay.scene.onEvent = { [weak self] event in
            self?.sound.handle(event)
            // One line per crack, so that "did he crack it?" can be answered from the log.
            if case .crack = event { Self.log.notice("whip cracked") }
        }
        voice.onTrigger = { [weak self] in
            self?.overlay.scene.crackWhip()
        }
        voice.onStatusChange = { [weak self] status in
            self?.voiceStatusChanged(status)
        }
        if showsStatusItem {
            statusItem = StatusItemController(model: self)
        }
    }

    func start() {
        overlay.show()
        if settings.voiceActivationEnabled {
            voice.start()
        }
    }

    /// Loads the yelps the user chose on earlier runs. One that has gone missing or
    /// no longer plays is quietly dropped in favour of the built-in sound.
    private func restoreCustomYelps() {
        var names = settings.customYelpNames
        for kind in names.keys {
            guard let url = yelps.url(for: kind), (try? sound.setCustomYelp(url, for: kind)) != nil else {
                names[kind] = nil
                yelps.remove(for: kind)
                continue
            }
        }
        settings.customYelpNames = names
    }

    // MARK: - StatusMenuModel

    var isSoundEnabled: Bool { settings.soundEnabled }
    var isVoiceActivationEnabled: Bool { settings.voiceActivationEnabled }
    var voiceStatus: VoiceTrigger.Status { voice.status }
    var agentsOnStage: [AgentKind] { settings.agents }

    func customYelpName(for kind: AgentKind) -> String? {
        settings.customYelpNames[kind]
    }

    func crackWhip() {
        overlay.scene.crackWhip()
    }

    func setSoundEnabled(_ enabled: Bool) {
        settings.soundEnabled = enabled
        sound.isEnabled = enabled
    }

    func setVoiceActivationEnabled(_ enabled: Bool) {
        settings.voiceActivationEnabled = enabled
        if enabled {
            explainsVoiceFailure = true
            voice.start()
        } else {
            explainsVoiceFailure = false
            voice.stop()
        }
    }

    /// Puts an agent on stage or takes it off. The last one cannot be taken off.
    func setAgent(_ kind: AgentKind, onStage: Bool) {
        var agents = settings.agents
        if onStage, !agents.contains(kind) {
            agents.append(kind)
        } else if !onStage, agents.count > 1 {
            agents.removeAll { $0 == kind }
        }
        guard agents != settings.agents else { return }
        do {
            try overlay.scene.setAgents(agents)
            settings.agents = agents
        } catch {
            present(title: "\(kind.displayName) could not join", detail: String(describing: error))
        }
    }

    func useBuiltInYelp(for kind: AgentKind) {
        try? sound.setCustomYelp(nil, for: kind)
        yelps.remove(for: kind)
        settings.customYelpNames[kind] = nil
        sound.playYelp(for: kind)
    }

    func previewYelp(for kind: AgentKind) {
        sound.playYelp(for: kind)
    }

    /// Asks for a sound file and makes it the agent's yelp.
    func chooseYelp(for kind: AgentKind) {
        let panel = NSOpenPanel()
        panel.title = "Choose a Yelp"
        panel.message = "Choose the sound \(kind.displayName) makes when the whip lands."
        panel.prompt = "Use Sound"
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        // The app has no windows of its own, so step forward for the panel to be seen.
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try setCustomYelp(from: url, for: kind)
            sound.playYelp(for: kind)
        } catch {
            present(
                title: "That sound could not be used",
                detail: "\"\(url.lastPathComponent)\" could not be played as audio. Try an MP3, WAV, AIFF or M4A file."
            )
        }
    }

    /// Makes the sound file at `url` the agent's yelp. Throws, changing nothing, if
    /// the file is not audio this Mac can play.
    func setCustomYelp(from url: URL, for kind: AgentKind) throws {
        // Check it plays before letting it replace whatever was there.
        _ = try AVAudioPlayer(contentsOf: url)
        let stored = try yelps.install(url, for: kind)
        try sound.setCustomYelp(stored, for: kind)
        settings.customYelpNames[kind] = url.lastPathComponent
    }

    // MARK: - Voice

    private func voiceStatusChanged(_ status: VoiceTrigger.Status) {
        guard case .failed(let problem) = status, explainsVoiceFailure else { return }
        explainsVoiceFailure = false

        let alert = NSAlert()
        alert.messageText = "Voice Activation could not start"
        alert.informativeText = problem.detail
        alert.addButton(withTitle: problem.settingsPane == nil ? "OK" : "Open System Settings")
        if problem.settingsPane != nil { alert.addButton(withTitle: "Not Now") }
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn, let pane = problem.settingsPane {
            NSWorkspace.shared.open(pane)
        }
    }

    private func present(title: String, detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
