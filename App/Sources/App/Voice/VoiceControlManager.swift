import AVFoundation
import Speech

/// Spec §5.4 "Hands-free controls": a small fixed grammar
/// ("next"/"back"/"start timer"/"read step") recognized on-device, per the
/// spec's own reasoning — "a small fixed grammar is far more robust than
/// open dictation" in a noisy kitchen. Push-to-talk (hold a mic button)
/// rather than always-listening, per spec's "hold-to-listen affordance"
/// option — simpler and avoids the battery/false-trigger cost of
/// continuous recognition.
enum VoiceCommand {
    case next
    case back
    case startTimer
    case readStep
    /// 2.4.0: "read ingredients" — the recipe's ingredient list, in order.
    case readIngredients
}

/// IMPORTANT — do not "clean this up" into `async`/`await`, `Task { @MainActor
/// in }`, or `MainActor.assumeIsolated`. Every one of those was tried here
/// and each crashed identically and reproducibly (confirmed by three
/// separate symbolicated crash reports, in the Simulator and matching the
/// user's real-device symptom) with `_dispatch_assert_queue_fail` inside
/// `swift_task_isCurrentExecutorWithFlagsImpl`, triggered from
/// `SFSpeechRecognizer.requestAuthorization`'s completion handler — which
/// TCC (the system privacy daemon) delivers via XPC on a queue that this
/// Swift runtime's task-executor check doesn't reliably recognize as
/// main-compatible. Resuming *any* Swift Concurrency task (a `Task`, or a
/// `CheckedContinuation`) from inside that specific callback hits the same
/// broken check. The only mechanism that reliably avoided it was
/// bypassing Swift Concurrency's isolation machinery for this one hop
/// entirely: plain `DispatchQueue.main.async` plus `nonisolated(unsafe)`
/// state, exactly like pre-Concurrency completion-handler code. Every
/// mutable property this file touches from inside a system completion
/// handler is deliberately `nonisolated(unsafe)` for that reason — it is
/// still only ever mutated on the main thread (every completion handler
/// below is wrapped in `DispatchQueue.main.async`), the annotation is just
/// what avoids re-triggering the crash via the compiler's static
/// actor-isolation checking.
// `@unchecked Sendable`: every mutable property is `nonisolated(unsafe)`
// and, by discipline, only ever touched from inside a `DispatchQueue.main.async`
// block (see the note above) — safe in practice, but the compiler can't
// verify that on its own, and without this conformance, passing `self`
// across the boundary into `DispatchQueue.main.async`'s `@MainActor`-typed
// overload is flagged as a data-race risk regardless of capture style.
final class VoiceControlManager: NSObject, ObservableObject, @unchecked Sendable {
    @Published private(set) var isListening = false
    @Published var errorMessage: String?

    /// Set by the view driving this manager; called once a held utterance
    /// finishes and matches the grammar.
    nonisolated(unsafe) var onCommand: ((VoiceCommand) -> Void)?

    /// Listens in the app's display language: Spanish when the app runs in
    /// Spanish (L10N-ES), US English otherwise. `parseCommand` understands both.
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: Bundle.main.preferredLocalizations.first == "es" ? "es-MX" : "en-US"))
    private nonisolated(unsafe) var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private nonisolated(unsafe) var recognitionTask: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()
    // True from the moment a permission request kicks off until it
    // resolves. Belt-and-suspenders alongside the view's own de-dupe: this
    // is what actually stops a second `startListening()` call — from
    // anywhere, not just the one gesture — from starting a second,
    // overlapping permission request while the first is still pending.
    private nonisolated(unsafe) var isRequestingAccess = false

    /// Call on mic-button press-down.
    func startListening() {
        guard !isListening, !isRequestingAccess else { return }
        isRequestingAccess = true
        errorMessage = nil

        SFSpeechRecognizer.requestAuthorization { [weak self] speechStatus in
            DispatchQueue.main.async {
                guard let self else { return }
                guard speechStatus == .authorized else {
                    self.errorMessage = String(localized: "Speech recognition isn't allowed — check Settings.")
                    self.isRequestingAccess = false
                    return
                }
                AVAudioApplication.requestRecordPermission { [weak self] granted in
                    DispatchQueue.main.async {
                        guard let self else { return }
                        self.isRequestingAccess = false
                        guard granted else {
                            self.errorMessage = String(localized: "Microphone access isn't allowed — check Settings.")
                            return
                        }
                        self.beginRecording()
                    }
                }
            }
        }
    }

    private func beginRecording() {
        guard !isListening else { return }
        guard let speechRecognizer, speechRecognizer.isAvailable else {
            errorMessage = String(localized: "Speech recognition isn't available right now.")
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = false
        if speechRecognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        recognitionRequest = request

        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            errorMessage = String(localized: "Couldn't start the microphone: \(error.localizedDescription)")
            recognitionRequest = nil
            return
        }

        let inputNode = audioEngine.inputNode
        inputNode.removeTap(onBus: 0)
        // `format: nil` lets the engine use the input bus's actual live
        // format at tap-install time. Reading `outputFormat(forBus:)`
        // ourselves and passing it explicitly is a known source of a
        // real-device-only crash — an uncatchable Objective-C exception,
        // not a Swift error — when that format hasn't settled yet right
        // after the audio session activates (it doesn't reproduce in the
        // Simulator, which always reports a fixed, immediately-valid
        // format).
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
            request.append(buffer)
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            errorMessage = String(localized: "Couldn't start the microphone: \(error.localizedDescription)")
            recognitionRequest = nil
            return
        }

        isListening = true

        recognitionTask = speechRecognizer.recognitionTask(with: request) { [weak self] result, error in
            if let result, result.isFinal {
                let text = result.bestTranscription.formattedString
                DispatchQueue.main.async { [weak self] in self?.finish(recognizedText: text) }
            } else if error != nil {
                DispatchQueue.main.async { [weak self] in self?.finish(recognizedText: nil) }
            }
        }
    }

    /// Call on mic-button release. Ends the audio input; the actual
    /// teardown and command dispatch happen in `finish`, driven by the
    /// recognition task's own final-result callback above — that way there
    /// is exactly one path that processes a command, whether the utterance
    /// finished because the user let go or because the recognizer detected
    /// silence on its own.
    func stopListening() {
        recognitionRequest?.endAudio()
    }

    private func finish(recognizedText: String?) {
        guard isListening else { return }
        isListening = false

        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)

        if let recognizedText, let command = Self.parseCommand(from: recognizedText) {
            onCommand?(command)
        } else if recognizedText != nil {
            errorMessage = String(localized: "Didn't catch that — try \u{201C}next\u{201D}, \u{201C}back\u{201D}, \u{201C}timer\u{201D}, \u{201C}read\u{201D}, or \u{201C}read ingredients\u{201D}.")
        }
    }

    static func parseCommand(from text: String) -> VoiceCommand? {
        // English words, plus their Spanish equivalents (L10N-ES):
        // siguiente / atrás, anterior / temporizador / ingredientes / leer.
        let normalized = text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        if normalized.contains("next") || normalized.contains("siguiente") { return .next }
        if normalized.contains("back") || normalized.contains("previous") || normalized.contains("atras") || normalized.contains("anterior") { return .back }
        if normalized.contains("timer") || normalized.contains("temporizador") { return .startTimer }
        if normalized.contains("ingredient") { return .readIngredients }
        if normalized.contains("read") || normalized.contains("leer") || normalized.contains("lee") { return .readStep }
        return nil
    }
}
