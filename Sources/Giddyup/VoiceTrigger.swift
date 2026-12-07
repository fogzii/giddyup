import AVFoundation
import GiddyupKit
import OSLog
import Speech

/// Listens to the microphone for "faster, faster, faster" and calls `onTrigger` each
/// time it hears it.
///
/// Speech is recognised entirely on this Mac (`requiresOnDeviceRecognition`): no audio
/// leaves it. The microphone runs continuously while listening, but recognition
/// happens in a series of sessions, because the recogniser wraps one up whenever
/// there is a pause in speech. Each time, a new session takes over the same stream of
/// audio at once, so nothing said across the join is lost.
@MainActor
final class VoiceTrigger {
    enum Status: Equatable {
        case off
        /// Waiting on permissions or for the microphone to come up.
        case starting
        case listening
        /// Could not listen, and why.
        case failed(Problem)
    }

    /// Why listening is not possible, worded for the user.
    struct Problem: Equatable {
        /// A few words, short enough for a menu.
        let summary: String
        /// The full explanation, with what to do about it.
        let detail: String
        /// The Privacy & Security pane that fixes it, if one does.
        var settingsPane: URL?
    }

    private(set) var status: Status = .off {
        didSet {
            guard status != oldValue else { return }
            Self.log.notice("voice status: \(self.status.logDescription, privacy: .public)")
            onStatusChange?(status)
        }
    }

    var onTrigger: (() -> Void)?
    var onStatusChange: ((Status) -> Void)?

    private static let log = Logger(subsystem: "app.giddyup.Giddyup", category: "voice")
    /// A diagnostic for working out why a phrase was or was not picked up: launch with
    /// `GIDDYUP_LOG_TRANSCRIPTS=1` to write what the recogniser hears to the system log.
    /// Off unless asked for, because that is a record of everything said near the Mac.
    private static let logsTranscripts = ProcessInfo.processInfo.environment["GIDDYUP_LOG_TRANSCRIPTS"] == "1"

    /// Chosen the first time it is needed; see `onDeviceEnglishRecognizer`.
    private lazy var recognizer = Self.onDeviceEnglishRecognizer()
    private let engine = AVAudioEngine()
    /// Hands microphone audio to whichever recognition session is current.
    private let relay = RequestRelay()
    private var task: SFSpeechRecognitionTask?
    // Said in a hurry, "faster" often reaches the recogniser as "fast".
    private var detector = RepeatedWordDetector(word: "faster", nearMisses: ["fast"])
    /// Bumped whenever a session ends, so results still arriving from an old one can
    /// be told apart and ignored.
    private var session = 0
    private var sessionStarted: TimeInterval = 0
    /// Sessions in a row that died almost at once: a sign something is really wrong.
    private var quickFailures = 0
    private var configurationObserver: NSObjectProtocol?

    // MARK: - Starting and stopping

    func start() {
        guard status == .off || isFailed else { return }
        status = .starting
        let attempt = session
        Task {
            if let problem = await Self.requestPermissions() {
                guard attempt == session else { return }
                status = .failed(problem)
                return
            }
            guard attempt == session, status == .starting else { return }
            quickFailures = 0
            if let problem = startMicrophone() ?? beginSession() {
                stopMicrophone()
                status = .failed(problem)
            } else {
                status = .listening
            }
        }
    }

    func stop() {
        endSession()
        stopMicrophone()
        status = .off
    }

    private var isFailed: Bool {
        if case .failed = status { return true }
        return false
    }

    /// Asks for the microphone and for speech recognition. Returns nil when both are
    /// granted, otherwise what is missing.
    ///
    /// Nonisolated on purpose. macOS delivers the answer to a permission request on a
    /// background queue, and a closure written inside main-actor code is assumed to
    /// run on the main actor: Swift checks that when it is called, and traps.
    private nonisolated static func requestPermissions() async -> Problem? {
        var microphone = AVCaptureDevice.authorizationStatus(for: .audio)
        if microphone == .notDetermined {
            microphone = await AVCaptureDevice.requestAccess(for: .audio) ? .authorized : .denied
        }
        guard microphone == .authorized else {
            return Problem(
                summary: "Microphone access needed",
                detail: "Giddyup needs the microphone to hear you say \"faster, faster, faster\". Allow it under System Settings > Privacy & Security > Microphone, then turn Voice Activation on again.",
                settingsPane: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
            )
        }

        var speech = SFSpeechRecognizer.authorizationStatus()
        if speech == .notDetermined {
            speech = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
        }
        guard speech == .authorized else {
            return Problem(
                summary: "Speech recognition access needed",
                detail: "Giddyup needs speech recognition to pick out the word \"faster\". Allow it under System Settings > Privacy & Security > Speech Recognition, then turn Voice Activation on again.",
                settingsPane: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition")
            )
        }
        return nil
    }

    // MARK: - Choosing a recogniser

    /// A recogniser for English that works entirely on this Mac, or nil if there is none.
    ///
    /// Which English speech models are installed varies from Mac to Mac (it follows the
    /// languages set up for Dictation and Siri), so rather than insist on one, this
    /// takes the first that works offline: the user's own flavours of English first,
    /// then the common ones, then any other.
    private static func onDeviceEnglishRecognizer() -> SFSpeechRecognizer? {
        let supported = SFSpeechRecognizer.supportedLocales().filter { $0.language.languageCode?.identifier == "en" }
        let preferred = Locale.preferredLanguages + ["en-US", "en-GB", "en-AU"]
        let ordered = englishLocales(preferred: preferred, supported: supported.map(\.identifier))
        for identifier in ordered {
            if let recognizer = SFSpeechRecognizer(locale: Locale(identifier: identifier)),
               recognizer.supportsOnDeviceRecognition {
                log.notice("recognising \(identifier, privacy: .public) on-device")
                return recognizer
            }
        }
        return nil
    }

    /// Every supported English locale, in the order they should be tried: those in
    /// `preferred` first, in that order, then the rest alphabetically.
    nonisolated static func englishLocales(preferred: [String], supported: [String]) -> [String] {
        func normalized(_ identifier: String) -> String {
            identifier.replacingOccurrences(of: "_", with: "-").lowercased()
        }
        let available = Dictionary(supported.map { (normalized($0), $0) }, uniquingKeysWith: { first, _ in first })
        var ordered: [String] = []
        for identifier in preferred.map(normalized) where identifier.hasPrefix("en") {
            if let match = available[identifier], !ordered.contains(match) { ordered.append(match) }
        }
        for identifier in supported.sorted() where !ordered.contains(identifier) {
            ordered.append(identifier)
        }
        return ordered
    }

    // MARK: - Microphone

    /// Starts the microphone feeding the relay. Returns what went wrong, if anything.
    private func startMicrophone() -> Problem? {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            return Problem(summary: "No microphone found", detail: "No microphone was found. Connect one and turn Voice Activation on again.")
        }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tap(into: relay))
        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            return Problem(
                summary: "Microphone would not start",
                detail: "The microphone could not be started: \(error.localizedDescription)"
            )
        }
        observeConfigurationChanges()
        return nil
    }

    private func stopMicrophone() {
        if let configurationObserver {
            NotificationCenter.default.removeObserver(configurationObserver)
            self.configurationObserver = nil
        }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    /// The microphone can change under us (headphones plugged in, a different input
    /// chosen). The engine stops when that happens, so bring everything up again on
    /// the new device.
    private func observeConfigurationChanges() {
        guard configurationObserver == nil else { return }
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.status == .listening else { return }
                self.endSession()
                self.stopMicrophone()
                if let problem = self.startMicrophone() ?? self.beginSession() {
                    self.stopMicrophone()
                    self.status = .failed(problem)
                }
            }
        }
    }

    // MARK: - Sessions

    /// Starts a recognition session on the audio already flowing. Returns what went
    /// wrong, if anything.
    private func beginSession() -> Problem? {
        guard let recognizer else {
            return Problem(
                summary: "On-device speech not set up",
                detail: "Giddyup only recognises speech on this Mac, never over the internet, and no English speech model is installed yet. Turn on Dictation under System Settings > Keyboard so macOS downloads one, then try again."
            )
        }
        guard recognizer.isAvailable else {
            return Problem(
                summary: "Speech recognition unavailable",
                detail: "Speech recognition is not available on this Mac right now. Try again in a moment."
            )
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        request.addsPunctuation = false
        request.contextualStrings = [detector.word]

        session += 1
        sessionStarted = ProcessInfo.processInfo.systemUptime
        detector.utteranceEnded()
        relay.replace(with: request)
        task = recognizer.recognitionTask(with: request, resultHandler: Self.resultHandler(for: self, session: session))
        return nil
    }

    private func endSession() {
        session += 1
        relay.replace(with: nil)?.endAudio()
        task?.cancel()
        task = nil
    }

    /// Called on the main actor with each update from the recogniser.
    ///
    /// - Parameters:
    ///   - transcript: What it currently thinks was said in the utterance in progress.
    ///   - settled: Whether that is its settled version, which closes the utterance.
    ///   - ending: Why the whole session is over, if it is.
    private func recognised(_ transcript: String?, settled: Bool, ending: String?, in resultSession: Int) {
        guard resultSession == session, status == .listening else { return }
        let now = ProcessInfo.processInfo.systemUptime

        if let transcript {
            if Self.logsTranscripts {
                Self.log.notice("heard\(settled ? " (settled)" : "", privacy: .public): \(transcript, privacy: .public)")
            }
            let triggers = settled ? detector.hear(settled: transcript) : detector.hear(partial: transcript)
            for _ in 0..<triggers {
                Self.log.notice("trigger phrase heard")
                onTrigger?()
            }
        }
        guard let ending else { return }
        Self.log.notice("session \(resultSession) ended after \(now - self.sessionStarted, format: .fixed(precision: 1))s: \(ending, privacy: .public)")

        // The recogniser has wrapped this session up (it does after every pause).
        // Carry straight on with a new one, unless they keep dying instantly.
        quickFailures = now - sessionStarted < 1 ? quickFailures + 1 : 0
        endSession()
        guard quickFailures < 5 else {
            stopMicrophone()
            status = .failed(Problem(
                summary: "Speech recognition keeps stopping",
                detail: "Speech recognition keeps stopping as soon as it starts. Try turning Voice Activation off and on again."
            ))
            return
        }
        if let problem = beginSession() {
            stopMicrophone()
            status = .failed(problem)
        }
    }

    // MARK: - Off the main actor

    // Core Audio calls the tap on a thread of its own, and Speech calls back on a queue
    // of its own. Both closures are built in these nonisolated functions so that they
    // do not inherit the main actor (and trip its isolation checks when called).

    private nonisolated static func tap(into relay: RequestRelay) -> AVAudioNodeTapBlock {
        { buffer, _ in
            relay.append(buffer)
        }
    }

    private nonisolated static func resultHandler(
        for trigger: VoiceTrigger, session: Int
    ) -> @Sendable (SFSpeechRecognitionResult?, Error?) -> Void {
        { [weak trigger] result, error in
            let transcript = result?.bestTranscription.formattedString
            // The recogniser attaches its analysis of the speech to the result that
            // settles an utterance; running guesses do not carry one.
            let settled = result?.speechRecognitionMetadata != nil || result?.isFinal == true
            // Why the session is over, if it is: an error, or the recogniser's last word.
            var ending: String?
            if let error = error as NSError? {
                ending = "\(error.domain) \(error.code) (\(error.localizedDescription))"
            } else if result?.isFinal == true {
                ending = "final result"
            }
            Task { @MainActor [ending] in
                trigger?.recognised(transcript, settled: settled, ending: ending, in: session)
            }
        }
    }
}

/// Passes microphone audio to the current recognition request. The audio thread
/// appends while the main actor swaps requests between sessions, hence the lock.
private final class RequestRelay: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    /// Makes `new` the request that receives audio, returning the one it replaces.
    @discardableResult
    func replace(with new: SFSpeechAudioBufferRecognitionRequest?) -> SFSpeechAudioBufferRecognitionRequest? {
        lock.lock()
        defer { lock.unlock() }
        let old = request
        request = new
        return old
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        let current = request
        lock.unlock()
        current?.append(buffer)
    }
}

private extension VoiceTrigger.Status {
    var logDescription: String {
        switch self {
        case .off: "off"
        case .starting: "starting"
        case .listening: "listening"
        case .failed(let problem): "failed (\(problem.summary))"
        }
    }
}
