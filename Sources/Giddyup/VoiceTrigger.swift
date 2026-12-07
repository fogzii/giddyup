import AVFoundation
import GiddyupKit
import OSLog
import Speech

/// Listens to the microphone for "faster, faster, faster" and calls `onTrigger` each
/// time it hears it.
///
/// Speech is recognised entirely on this Mac (`requiresOnDeviceRecognition`): no audio
/// leaves it. Recognition runs as a series of sessions, because the recogniser wraps
/// one up whenever there is a pause; each time, a new one is started straight away.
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

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var detector = RepeatedWordDetector()
    /// Bumped whenever listening is stopped or restarted, so results still arriving
    /// from an old session can be told apart and ignored.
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
            beginSession()
        }
    }

    func stop() {
        endSession()
        status = .off
    }

    private var isFailed: Bool {
        if case .failed = status { return true }
        return false
    }

    /// Asks for the microphone and for speech recognition. Returns nil when both are
    /// granted, otherwise what is missing.
    private static func requestPermissions() async -> Problem? {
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

    // MARK: - Sessions

    private func beginSession() {
        guard let recognizer, recognizer.isAvailable else {
            status = .failed(Problem(
                summary: "Speech recognition unavailable",
                detail: "Speech recognition is not available on this Mac right now. Try again in a moment."
            ))
            return
        }
        guard recognizer.supportsOnDeviceRecognition else {
            status = .failed(Problem(
                summary: "On-device speech not set up",
                detail: "Giddyup only recognises speech on this Mac, never over the internet, and that is not set up yet. Turn on Dictation under System Settings > Keyboard so macOS downloads what it needs, then try again."
            ))
            return
        }

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            status = .failed(Problem(summary: "No microphone found", detail: "No microphone was found. Connect one and turn Voice Activation on again."))
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        request.addsPunctuation = false
        request.contextualStrings = [detector.word]

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tap(feeding: request))
        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            status = .failed(Problem(
                summary: "Microphone would not start",
                detail: "The microphone could not be started: \(error.localizedDescription)"
            ))
            return
        }

        session += 1
        sessionStarted = ProcessInfo.processInfo.systemUptime
        detector.transcriptDidRestart()
        self.request = request
        task = recognizer.recognitionTask(with: request, resultHandler: Self.resultHandler(for: self, session: session))
        observeConfigurationChanges()
        status = .listening
    }

    private func endSession() {
        session += 1
        if let configurationObserver {
            NotificationCenter.default.removeObserver(configurationObserver)
            self.configurationObserver = nil
        }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
    }

    /// Called on the main actor with each update from the recogniser.
    private func recognised(_ transcript: String?, finished: Bool, in resultSession: Int) {
        guard resultSession == session, status == .listening else { return }
        let now = ProcessInfo.processInfo.systemUptime

        if let transcript {
            let triggers = detector.ingest(transcript, at: now)
            for _ in 0..<triggers {
                Self.log.notice("trigger phrase heard")
                onTrigger?()
            }
        }
        guard finished else { return }

        // The recogniser has wrapped this session up (it does after every pause).
        // Carry straight on with a new one, unless they keep dying instantly.
        quickFailures = now - sessionStarted < 1 ? quickFailures + 1 : 0
        endSession()
        guard quickFailures < 5 else {
            status = .failed(Problem(
                summary: "Speech recognition keeps stopping",
                detail: "Speech recognition keeps stopping as soon as it starts. Try turning Voice Activation off and on again."
            ))
            return
        }
        beginSession()
    }

    /// The microphone can change under us (headphones plugged in, a different input
    /// chosen). The engine stops when that happens, so start a fresh session.
    private func observeConfigurationChanges() {
        guard configurationObserver == nil else { return }
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.status == .listening else { return }
                self.endSession()
                self.beginSession()
            }
        }
    }

    // MARK: - Off the main actor

    // Core Audio calls the tap on its own real-time thread, and Speech calls back on a
    // queue of its own. Both closures are built in these nonisolated functions so that
    // they do not inherit the main actor (and trip its isolation checks when called).

    private nonisolated static func tap(feeding request: SFSpeechAudioBufferRecognitionRequest) -> AVAudioNodeTapBlock {
        nonisolated(unsafe) let request = request
        return { buffer, _ in
            request.append(buffer)
        }
    }

    private nonisolated static func resultHandler(
        for trigger: VoiceTrigger, session: Int
    ) -> @Sendable (SFSpeechRecognitionResult?, Error?) -> Void {
        { [weak trigger] result, error in
            let transcript = result?.bestTranscription.formattedString
            let finished = error != nil || (result?.isFinal ?? false)
            Task { @MainActor in
                trigger?.recognised(transcript, finished: finished, in: session)
            }
        }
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
