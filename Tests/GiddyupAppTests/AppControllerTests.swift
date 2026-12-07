import AppKit
import Foundation
import GiddyupKit
import Testing
@testable import Giddyup

/// A throwaway home for one test's settings and sound files.
@MainActor
private final class Sandbox {
    let suiteName = "giddyup-tests-\(UUID().uuidString)"
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("giddyup-tests-\(UUID().uuidString)")
    let defaults: UserDefaults

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suiteName))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    var settings: Settings { Settings(defaults: defaults) }
    var yelps: YelpLibrary { YelpLibrary(folder: folder.appendingPathComponent("Yelps")) }

    /// A fresh app over this sandbox, as if it had just been launched. Silent, and
    /// without a menu bar item.
    func launch() throws -> AppController {
        _ = NSApplication.shared
        return try AppController(
            settings: settings, yelps: yelps, sound: SoundPlayer(masterVolume: 0), showsStatusItem: false
        )
    }

    /// Writes a small real audio file and returns where it is.
    func audioFile(named name: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try SoundSynth.thud().wavData().write(to: url)
        return url
    }

    func cleanUp() {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: folder)
    }
}

@MainActor
@Suite(.serialized) struct SettingsTests {
    @Test func defaultsAreSoundOnVoiceOffAndJustClaude() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let settings = sandbox.settings
        #expect(settings.soundEnabled)
        #expect(!settings.voiceActivationEnabled)
        #expect(settings.agents == [.claude])
        #expect(settings.customYelpNames.isEmpty)
    }

    @Test func choicesSurviveARelaunch() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let first = sandbox.settings
        first.soundEnabled = false
        first.voiceActivationEnabled = true
        first.agents = [.gemini, .grok]
        first.customYelpNames = [.grok: "moo.mp3"]

        let second = sandbox.settings
        #expect(!second.soundEnabled)
        #expect(second.voiceActivationEnabled)
        #expect(second.agents == [.gemini, .grok])
        #expect(second.customYelpNames == [.grok: "moo.mp3"])
    }

    @Test func nonsenseSavedForAgentsFallsBackToClaude() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        sandbox.defaults.set(["clippy", "bonzi"], forKey: "agents")
        #expect(sandbox.settings.agents == [.claude])
        sandbox.defaults.set([String](), forKey: "agents")
        #expect(sandbox.settings.agents == [.claude])
    }
}

/// File URLs compare unequal when one goes through the /var symlink and one does not.
private func sameFile(_ a: URL?, _ b: URL?) -> Bool {
    a?.resolvingSymlinksInPath().path == b?.resolvingSymlinksInPath().path
}

@MainActor
@Suite(.serialized) struct YelpLibraryTests {
    @Test func installedSoundsAreCopiedAndReplaceable() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let library = sandbox.yelps
        #expect(library.url(for: .claude) == nil)

        let first = try sandbox.audioFile(named: "first.wav")
        let stored = try library.install(first, for: .claude)
        #expect(sameFile(library.url(for: .claude), stored))
        // The copy stands on its own: deleting the original does not lose the sound.
        try FileManager.default.removeItem(at: first)
        #expect(FileManager.default.fileExists(atPath: stored.path))

        // A second choice, with a different extension, replaces the first outright.
        let second = try sandbox.audioFile(named: "second.aiff")
        let replaced = try library.install(second, for: .claude)
        #expect(sameFile(library.url(for: .claude), replaced))
        #expect(!FileManager.default.fileExists(atPath: stored.path))
        // Other agents are untouched.
        #expect(library.url(for: .grok) == nil)

        library.remove(for: .claude)
        #expect(library.url(for: .claude) == nil)
    }

    @Test func aFailedInstallKeepsTheOldSound() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let library = sandbox.yelps
        let stored = try library.install(try sandbox.audioFile(named: "good.wav"), for: .gemini)
        let missing = sandbox.folder.appendingPathComponent("not-there.wav")
        #expect(throws: (any Error).self) { try library.install(missing, for: .gemini) }
        #expect(sameFile(library.url(for: .gemini), stored))
    }
}

@MainActor
@Suite(.serialized) struct AppControllerTests {
    @Test func agentsChosenInTheMenuAppearOnStageAndAreRemembered() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let app = try sandbox.launch()
        defer { app.overlay.panel.close() }
        #expect(app.overlay.scene.agentKinds == [.claude])

        app.setAgent(.grok, onStage: true)
        app.setAgent(.openai, onStage: true)
        #expect(app.overlay.scene.agentKinds == [.claude, .grok, .openai])

        app.setAgent(.claude, onStage: false)
        #expect(app.overlay.scene.agentKinds == [.grok, .openai])

        // Next launch brings back the same cast.
        let relaunched = try sandbox.launch()
        defer { relaunched.overlay.panel.close() }
        #expect(relaunched.overlay.scene.agentKinds == [.grok, .openai])
    }

    @Test func theLastAgentCannotBeSentAway() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let app = try sandbox.launch()
        defer { app.overlay.panel.close() }
        app.setAgent(.claude, onStage: false)
        #expect(app.agentsOnStage == [.claude])
        #expect(app.overlay.scene.agentKinds == [.claude])
    }

    @Test func soundSwitchSilencesTheStageAndIsRemembered() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let app = try sandbox.launch()
        defer { app.overlay.panel.close() }
        #expect(app.sound.isEnabled)
        app.setSoundEnabled(false)
        #expect(!app.sound.isEnabled)

        let relaunched = try sandbox.launch()
        defer { relaunched.overlay.panel.close() }
        #expect(!relaunched.sound.isEnabled)
        #expect(!relaunched.isSoundEnabled)
    }

    @Test func aCustomYelpIsKeptAcrossLaunchesAndCanBeUndone() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let app = try sandbox.launch()
        defer { app.overlay.panel.close() }

        let chosen = try sandbox.audioFile(named: "Wilhelm Scream.wav")
        try app.setCustomYelp(from: chosen, for: .claude)
        #expect(app.customYelpName(for: .claude) == "Wilhelm Scream.wav")
        #expect(app.sound.hasCustomYelp(for: .claude))
        #expect(app.customYelpName(for: .grok) == nil)

        // The user tidies the original away; the app has its own copy.
        try FileManager.default.removeItem(at: chosen)
        let relaunched = try sandbox.launch()
        defer { relaunched.overlay.panel.close() }
        #expect(relaunched.customYelpName(for: .claude) == "Wilhelm Scream.wav")
        #expect(relaunched.sound.hasCustomYelp(for: .claude))

        relaunched.useBuiltInYelp(for: .claude)
        #expect(relaunched.customYelpName(for: .claude) == nil)
        #expect(!relaunched.sound.hasCustomYelp(for: .claude))
        #expect(sandbox.yelps.url(for: .claude) == nil)
    }

    @Test func aFileThatIsNotAudioIsRefusedAndChangesNothing() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let app = try sandbox.launch()
        defer { app.overlay.panel.close() }
        try app.setCustomYelp(from: try sandbox.audioFile(named: "good.wav"), for: .gemini)

        let notAudio = sandbox.folder.appendingPathComponent("essay.mp3")
        try Data("definitely not an mp3".utf8).write(to: notAudio)
        #expect(throws: (any Error).self) { try app.setCustomYelp(from: notAudio, for: .gemini) }
        #expect(app.customYelpName(for: .gemini) == "good.wav")
        #expect(app.sound.hasCustomYelp(for: .gemini))
    }

    @Test func aCustomYelpThatHasGoneMissingFallsBackToTheBuiltIn() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let app = try sandbox.launch()
        try app.setCustomYelp(from: try sandbox.audioFile(named: "gone.wav"), for: .grok)
        app.overlay.panel.close()

        sandbox.yelps.remove(for: .grok)
        let relaunched = try sandbox.launch()
        defer { relaunched.overlay.panel.close() }
        #expect(relaunched.customYelpName(for: .grok) == nil)
        #expect(!relaunched.sound.hasCustomYelp(for: .grok))
    }

    @Test func aCrackFromTheMenuReachesTheStage() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let app = try sandbox.launch()
        defer { app.overlay.panel.close() }
        app.overlay.view.isPaused = true
        var cracks = 0
        let playSound = app.overlay.scene.onEvent
        app.overlay.scene.onEvent = { event in
            playSound?(event)
            if case .crack = event { cracks += 1 }
        }
        app.crackWhip()
        for _ in 0..<120 { app.overlay.scene.advance(by: 1.0 / 60.0) }
        #expect(cracks == 1)
    }

    @Test func threePhrasesHeardInARowAreThreeCracksAndThreeYelpsAtOnce() throws {
        // "Faster" nine times over: the voice trigger reports the phrase three times
        // in quick succession. Each must get its own crack, and with a yelp longer than
        // the gap between them, all three yelps end up sounding together.
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let app = try sandbox.launch()
        defer { app.overlay.panel.close() }
        app.overlay.view.isPaused = true

        let longYelp = sandbox.folder.appendingPathComponent("long.wav")
        let samples = [Float](repeating: 0.1, count: Int(4 * SoundSynth.sampleRate))
        try Waveform(samples: samples, sampleRate: SoundSynth.sampleRate).wavData().write(to: longYelp)
        try app.setCustomYelp(from: longYelp, for: .claude)

        var cracks = 0
        let playSound = app.overlay.scene.onEvent
        app.overlay.scene.onEvent = { event in
            playSound?(event)
            if case .crack = event { cracks += 1 }
        }
        for _ in 0..<3 { app.voice.onTrigger?() }
        // Two seconds: time for three cracks back to back, but not for three one at a time.
        for _ in 0..<120 { app.overlay.scene.advance(by: 1.0 / 60.0) }
        #expect(cracks == 3)
        #expect(app.sound.yelpsPlaying(for: .claude) == 3)
    }
}

@MainActor
@Suite(.serialized) struct StatusMenuTests {
    private func menu(for app: AppController) -> (NSMenu, StatusMenuBuilder) {
        let builder = StatusMenuBuilder(model: app)
        let menu = NSMenu()
        builder.populate(menu)
        return (menu, builder)
    }

    private func item(_ title: String, in menu: NSMenu) throws -> NSMenuItem {
        try #require(menu.items.first { $0.title == title }, "no menu item titled \(title)")
    }

    private func click(_ title: String, in menu: NSMenu) throws {
        let index = try #require(menu.items.firstIndex { $0.title == title })
        menu.performActionForItem(at: index)
    }

    @Test func menuReflectsTheCurrentState() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let app = try sandbox.launch()
        defer { app.overlay.panel.close() }
        let (menu, builder) = menu(for: app)
        _ = builder

        #expect(menu.items.first?.title == "Crack the Whip")
        #expect(menu.items.last?.title == "Quit Giddyup")
        #expect(try item("Sound Effects", in: menu).state == .on)
        #expect(try item("Voice Activation", in: menu).state == .off)
        #expect(try item("Claude Code", in: menu).state == .on)
        for name in ["Grok Bot", "OpenAI Dots", "Gemini"] {
            #expect(try item(name, in: menu).state == .off)
            #expect(try item(name, in: menu).isEnabled)
        }
        // On its own, Claude Code cannot be unticked.
        #expect(try !item("Claude Code", in: menu).isEnabled)
    }

    @Test func tickingAnAgentPutsItOnStage() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let app = try sandbox.launch()
        defer { app.overlay.panel.close() }
        let (menu, builder) = menu(for: app)

        try click("Gemini", in: menu)
        #expect(app.overlay.scene.agentKinds == [.claude, .gemini])

        // Reopening the menu shows both ticked, and now either may leave.
        builder.populate(menu)
        #expect(try item("Gemini", in: menu).state == .on)
        #expect(try item("Claude Code", in: menu).isEnabled)
        try click("Claude Code", in: menu)
        #expect(app.overlay.scene.agentKinds == [.gemini])
    }

    @Test func soundCanBeSwitchedOffFromTheMenu() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let app = try sandbox.launch()
        defer { app.overlay.panel.close() }
        let (menu, builder) = menu(for: app)

        try click("Sound Effects", in: menu)
        #expect(!app.sound.isEnabled)
        builder.populate(menu)
        #expect(try item("Sound Effects", in: menu).state == .off)
    }

    @Test func yelpSubmenuListsEveryAgentAndItsChoice() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let app = try sandbox.launch()
        defer { app.overlay.panel.close() }
        try app.setCustomYelp(from: try sandbox.audioFile(named: "boing.wav"), for: .openai)
        let (menu, builder) = menu(for: app)
        _ = builder

        let yelps = try #require(try item("Yelp Sounds", in: menu).submenu)
        #expect(yelps.items.map(\.title) == ["Claude Code", "Grok Bot", "OpenAI Dots", "Gemini"])

        let claude = try #require(yelps.items[0].submenu)
        #expect(try item("8-Bit Yelp", in: claude).state == .on)
        #expect(claude.items.contains { $0.title == "Choose Sound File…" })

        let dots = try #require(yelps.items[2].submenu)
        #expect(try item("8-Bit Yelp", in: dots).state == .off)
        #expect(try item("boing.wav", in: dots).state == .on)

        // Picking the built-in sound again drops the custom one.
        try click("8-Bit Yelp", in: dots)
        #expect(app.customYelpName(for: .openai) == nil)
    }

    @Test func voiceHintExplainsWhatIsGoingOn() {
        let hint = StatusMenuBuilder.voiceHint
        #expect(hint(false, .off) == nil)
        #expect(hint(true, .starting) == "Starting…")
        #expect(hint(true, .listening) == "Say \"faster, faster, faster\"")
        let problem = VoiceTrigger.Problem(summary: "Microphone access needed", detail: "Long explanation.")
        #expect(hint(true, .failed(problem)) == "Microphone access needed")
    }
}

@Suite struct VoiceLocaleTests {
    private let supported = ["en-AU", "en-CA", "en-GB", "en-IN", "en-US"]

    @Test func theUsersOwnEnglishIsTriedFirst() {
        let order = VoiceTrigger.englishLocales(preferred: ["en-AU", "zh-Hans-AU", "en-US", "en-GB"], supported: supported)
        #expect(order == ["en-AU", "en-US", "en-GB", "en-CA", "en-IN"])
    }

    @Test func otherLanguagesAreSkippedAndEveryEnglishOneIsStillOffered() {
        let order = VoiceTrigger.englishLocales(preferred: ["fr-FR", "de-DE"], supported: supported)
        #expect(order == supported)
    }

    @Test func underscoresAndCaseDoNotMatter() {
        let order = VoiceTrigger.englishLocales(preferred: ["en_au", "EN-us"], supported: supported)
        #expect(order.prefix(2) == ["en-AU", "en-US"])
    }

    @Test func aPreferenceThatIsNotSupportedIsIgnored() {
        let order = VoiceTrigger.englishLocales(preferred: ["en-ZZ", "en-GB"], supported: supported)
        #expect(order.first == "en-GB")
        #expect(order.count == supported.count)
    }
}
