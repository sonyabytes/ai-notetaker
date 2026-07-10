import AVFoundation

/// Captures microphone audio locally via AVAudioEngine and hands PCM buffers
/// to a callback. Nothing is written to disk or sent anywhere.
final class MicCapture {
    private let engine = AVAudioEngine()
    private(set) var isRunning = false

    func start(onBuffer: @escaping (AVAudioPCMBuffer) -> Void) throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
            onBuffer(buffer)
        }
        engine.prepare()
        try engine.start()
        isRunning = true
    }

    func stop() {
        guard isRunning else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isRunning = false
    }
}
