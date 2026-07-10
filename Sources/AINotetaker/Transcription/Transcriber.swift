import AVFoundation
import Foundation
import Speech

/// Streams PCM buffers from one audio source ("Me" = mic, "Them" = system audio)
/// into Apple's on-device speech recognizer and emits timestamped transcript
/// segments. `requiresOnDeviceRecognition` is set whenever the model supports it,
/// so no audio or text leaves the machine.
final class Transcriber {
    let speaker: String

    private let sessionStart: Date
    private let recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var running = false

    private var currentPartial = ""
    private var utteranceStart: TimeInterval?
    private var lastChange = Date()
    private var silenceTimer: Timer?
    /// Finalize an utterance once its partial text has been stable this long.
    private let silenceThreshold: TimeInterval = 2.0

    /// Called on the main thread with the in-progress (partial) text.
    var onPartial: ((String) -> Void)?
    /// Called on the main thread each time an utterance is finalized.
    var onSegment: ((TranscriptSegment) -> Void)?
    /// Called on the main thread with diagnostic/error messages.
    var onStatus: ((String) -> Void)?
    private var lastReportedError = ""

    init(speaker: String, sessionStart: Date) {
        self.speaker = speaker
        self.sessionStart = sessionStart
        self.recognizer =
            SFSpeechRecognizer() ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    }

    private var elapsed: TimeInterval { Date().timeIntervalSince(sessionStart) }

    func start() {
        running = true
        reportAvailability()
        beginRequest()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.checkSilence()
        }
        RunLoop.main.add(timer, forMode: .common)
        silenceTimer = timer
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        request?.append(buffer)
    }

    func stop() {
        running = false
        silenceTimer?.invalidate()
        silenceTimer = nil
        DispatchQueue.main.async { [weak self] in
            self?.finalizeUtterance()
        }
    }

    // MARK: - Internals

    private func reportAvailability() {
        let message: String
        if recognizer == nil {
            message = "No speech recognizer is available for this locale."
        } else if recognizer?.isAvailable == false {
            message = "Speech recognition unavailable — enable Dictation in System Settings → Keyboard, then retry."
        } else if recognizer?.supportsOnDeviceRecognition == true {
            message = "speech ready (on-device)"
        } else {
            message = "speech ready (Apple server — on-device model not installed)"
        }
        report(message)
    }

    /// Must be called on the main thread.
    private func report(_ message: String) {
        NSLog("Transcriber[%@]: %@", speaker, message)
        onStatus?("\(speaker): \(message)")
    }

    private func beginRequest() {
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        if recognizer?.supportsOnDeviceRecognition == true {
            req.requiresOnDeviceRecognition = true
        }
        request = req
        task = recognizer?.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async { [weak self] in
                // Ignore callbacks from requests that have already been rotated
                // out — a cancelled task's error must not kill its successor.
                guard let self, self.request === req else { return }

                if let result {
                    self.applyPartial(result.bestTranscription.formattedString)
                    if result.isFinal {
                        self.finalizeUtterance()
                        return
                    }
                }
                if let error {
                    let description = (error as NSError).localizedDescription
                    let routine = description.localizedCaseInsensitiveContains("canceled")
                        || description.localizedCaseInsensitiveContains("no speech detected")
                    NSLog("Transcriber[%@] recognizer error: %@", self.speaker, description)
                    if !routine, description != self.lastReportedError {
                        self.lastReportedError = description
                        self.onStatus?("\(self.speaker): recognizer error: \(description)")
                    }
                    // The task is dead: emit what we have and rotate to a fresh
                    // request (unless a rotation already happened meanwhile).
                    if self.running {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                            guard let self, self.running, self.request === req else { return }
                            self.finalizeUtterance()
                        }
                    }
                }
            }
        }
    }

    /// Must be called on the main thread.
    private func applyPartial(_ text: String) {
        guard text != currentPartial else { return }
        currentPartial = text
        lastChange = Date()
        if utteranceStart == nil, !text.isEmpty {
            utteranceStart = elapsed
        }
        onPartial?(text)
    }

    private func checkSilence() {
        guard running, !currentPartial.isEmpty,
              Date().timeIntervalSince(lastChange) > silenceThreshold
        else { return }
        finalizeUtterance()
    }

    /// Emits the current partial as a segment and rotates to a fresh
    /// recognition request (long calls need periodic rotation anyway).
    /// Must be called on the main thread.
    private func finalizeUtterance() {
        let text = currentPartial.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            let segment = TranscriptSegment(
                speaker: speaker,
                start: utteranceStart ?? elapsed,
                end: elapsed,
                text: text
            )
            onSegment?(segment)
        }
        currentPartial = ""
        utteranceStart = nil
        onPartial?("")

        task?.cancel()
        task = nil
        request?.endAudio()
        request = nil
        if running {
            beginRequest()
        }
    }

    static func requestAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }
}
