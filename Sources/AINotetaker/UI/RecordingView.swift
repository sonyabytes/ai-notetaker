import SwiftUI

struct RecordingView: View {
    @ObservedObject var capture: CaptureController
    var onStop: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            transcript
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Circle()
                    .fill(.red)
                    .frame(width: 10, height: 10)
                Text("Recording · \(formatClock(capture.elapsed))")
                    .font(.title3.monospacedDigit())
                Spacer()
                Button(role: .destructive, action: onStop) {
                    Label("Stop", systemImage: "stop.fill")
                }
            }
            HStack(spacing: 16) {
                levelMeter(label: "Mic", level: capture.micLevel)
                levelMeter(label: "System", level: capture.systemLevel)
            }
            if let status = capture.statusMessage {
                Text(status)
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(capture.diagnostics, id: \.self) { line in
                Text(line)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding()
    }

    private func levelMeter(label: String, level: Float) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            ProgressView(value: min(Double(level) * 8, 1))
                .frame(width: 120)
        }
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(capture.liveSegments) { segment in
                        SegmentRow(segment: segment)
                    }
                    if !capture.micPartial.isEmpty {
                        PartialRow(speaker: "Me", text: capture.micPartial)
                    }
                    if !capture.systemPartial.isEmpty {
                        PartialRow(speaker: "Them", text: capture.systemPartial)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .onChange(of: capture.liveSegments.count) { _, _ in
                proxy.scrollTo("bottom")
            }
        }
    }
}

struct SegmentRow: View {
    let segment: TranscriptSegment

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(formatClock(segment.start))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(width: 52, alignment: .trailing)
            Text(segment.speaker)
                .font(.caption.bold())
                .foregroundStyle(segment.speaker == "Me" ? Color.accentColor : .secondary)
                .frame(width: 42, alignment: .leading)
            Text(segment.text)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct PartialRow: View {
    let speaker: String
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("…")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(width: 52, alignment: .trailing)
            Text(speaker)
                .font(.caption.bold())
                .foregroundStyle(.tertiary)
                .frame(width: 42, alignment: .leading)
            Text(text)
                .italic()
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
