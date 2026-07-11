import AVFoundation
import Foundation

/// Orchestrates a recording session: microphone ("Me") and system audio
/// ("Them") are captured as separate streams, each transcribed on-device,
/// and merged into one timeline.
@MainActor
final class CaptureController: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var liveSegments: [TranscriptSegment] = []
    @Published private(set) var micPartial = ""
    @Published private(set) var systemPartial = ""
    @Published var statusMessage: String?
    /// Live input levels (0…1-ish RMS) so "is audio even flowing?" is visible.
    @Published private(set) var micLevel: Float = 0
    @Published private(set) var systemLevel: Float = 0
    /// Speech-recognizer status/error lines, surfaced in the recording view.
    @Published private(set) var diagnostics: [String] = []

    private let micCapture = MicCapture()
    private var systemCapture: SystemAudioCapture?
    private var micTranscriber: Transcriber?
    private var systemTranscriber: Transcriber?
    private var startDate = Date()
    private var ticker: Timer?

    func start(captureSystemAudio: Bool) async {
        guard !isRecording else { return }
        statusMessage = nil

        guard await Transcriber.requestAuthorization() else {
            statusMessage = "Speech recognition permission denied. Enable it in System Settings → Privacy & Security."
            return
        }
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            statusMessage = "Microphone permission denied. Enable it in System Settings → Privacy & Security."
            return
        }

        startDate = Date()
        liveSegments = []
        diagnostics = []
        micLevel = 0
        systemLevel = 0
        elapsed = 0

        // Microphone → "Me"
        let mic = Transcriber(speaker: "Me", sessionStart: startDate)
        mic.onPartial = { [weak self] text in self?.micPartial = text }
        mic.onSegment = { [weak self] segment in self?.appendSegment(segment) }
        mic.onStatus = { [weak self] line in self?.appendDiagnostic(line) }
        micTranscriber = mic
        mic.start()
        do {
            var lastMeter = Date.distantPast
            try micCapture.start { [weak self] buffer in
                mic.append(buffer)
                if Date().timeIntervalSince(lastMeter) > 0.1 {
                    lastMeter = Date()
                    let level = rmsLevel(buffer)
                    Task { @MainActor [weak self] in self?.micLevel = level }
                }
            }
        } catch {
            statusMessage = "Microphone failed to start: \(error.localizedDescription)"
        }

        // System audio → "Them"
        if captureSystemAudio {
            let sys = Transcriber(speaker: "Them", sessionStart: startDate)
            sys.onPartial = { [weak self] text in self?.systemPartial = text }
            sys.onSegment = { [weak self] segment in self?.appendSegment(segment) }
            sys.onStatus = { [weak self] line in self?.appendDiagnostic(line) }
            let capture = SystemAudioCapture()
            var lastMeter = Date.distantPast
            capture.onBuffer = { [weak self] buffer in
                sys.append(buffer)
                if Date().timeIntervalSince(lastMeter) > 0.1 {
                    lastMeter = Date()
                    let level = rmsLevel(buffer)
                    Task { @MainActor [weak self] in self?.systemLevel = level }
                }
            }
            // SCStream can die mid-call (display change, permission revoked).
            // The delegate fires on ScreenCaptureKit's queue, so hop to the
            // main actor; the guard makes this a no-op after a normal stop().
            capture.onStopped = { [weak self] error in
                Task { @MainActor [weak self] in
                    guard let self, self.isRecording, self.systemCapture != nil else { return }
                    self.systemCapture = nil
                    self.systemTranscriber?.stop()
                    self.systemTranscriber = nil
                    self.systemPartial = ""
                    self.systemLevel = 0
                    let detail = error.map { ": \($0.localizedDescription)" } ?? ""
                    self.statusMessage = "System audio stopped\(detail). Recording microphone only."
                }
            }
            do {
                try await capture.start()
                sys.start()
                systemTranscriber = sys
                systemCapture = capture
            } catch {
                statusMessage = "System audio unavailable — grant Screen & System Audio Recording in System Settings. Recording microphone only."
            }
        }

        isRecording = true
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isRecording else { return }
                self.elapsed = Date().timeIntervalSince(self.startDate)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    func stop() async -> Session {
        ticker?.invalidate()
        ticker = nil
        micCapture.stop()
        if let systemCapture {
            await systemCapture.stop()
        }
        systemCapture = nil
        micTranscriber?.stop()
        micTranscriber = nil
        systemTranscriber?.stop()
        systemTranscriber = nil

        // Give the transcribers a beat to flush their final utterances.
        try? await Task.sleep(nanoseconds: 300_000_000)

        isRecording = false
        micPartial = ""
        systemPartial = ""

        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short

        return Session(
            id: UUID().uuidString,
            title: "Call — \(formatter.string(from: startDate))",
            createdAt: startDate.timeIntervalSince1970,
            durationSec: Date().timeIntervalSince(startDate),
            segments: liveSegments,
            notes: MeetingNotes()
        )
    }

    private func appendSegment(_ segment: TranscriptSegment) {
        liveSegments.append(segment)
        liveSegments.sort { $0.start < $1.start }
    }

    private func appendDiagnostic(_ line: String) {
        diagnostics.append(line)
        if diagnostics.count > 6 { diagnostics.removeFirst(diagnostics.count - 6) }
    }
}

/// Root-mean-square of the first channel — a cheap "is audio flowing" meter.
func rmsLevel(_ buffer: AVAudioPCMBuffer) -> Float {
    guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
    let count = Int(buffer.frameLength)
    var sum: Float = 0
    for i in 0..<count {
        sum += data[i] * data[i]
    }
    return sqrt(sum / Float(count))
}
