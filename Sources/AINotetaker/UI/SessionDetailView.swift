import SwiftUI

struct SessionDetailView: View {
    let session: Session

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: SessionStore

    @State private var generating: Set<AIFeature> = []
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if let errorMessage {
                    Text(errorMessage)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }
                notesSection
                transcriptSection
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(session.title)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(session.title)
                    .font(.title2.bold())
                    .textSelection(.enabled)
                Spacer()
                Button {
                    run(.title)
                } label: {
                    if generating.contains(.title) {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("AI title", systemImage: "sparkles")
                    }
                }
                .disabled(isBusy || session.segments.isEmpty)
                .help("Generate a title with \(routeLabel(.title))")
            }
            Text("\(session.createdDate.formatted(date: .long, time: .shortened)) · \(formatClock(session.durationSec)) · \(session.segments.count) segments")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var notesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            noteBlock(.summary, text: session.notes.summary)
            noteBlock(.actionItems, text: session.notes.actionItems)
            noteBlock(.decisions, text: session.notes.decisions)
        }
    }

    private func noteBlock(_ feature: AIFeature, text: String?) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(feature.displayName)
                        .font(.headline)
                    Spacer()
                    Text(routeLabel(feature))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Button {
                        run(feature)
                    } label: {
                        if generating.contains(feature) {
                            ProgressView().controlSize(.small)
                        } else {
                            Label(text == nil ? "Generate" : "Regenerate", systemImage: "sparkles")
                        }
                    }
                    .disabled(isBusy || session.segments.isEmpty)
                }
                if let text {
                    Text(text)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(session.segments.isEmpty
                        ? "No transcript to work from."
                        : "Not generated yet.")
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(4)
        }
    }

    private var transcriptSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Transcript")
                .font(.headline)
            if session.segments.isEmpty {
                Text("Nothing was transcribed in this session.")
                    .foregroundStyle(.tertiary)
            } else {
                ForEach(session.segments) { segment in
                    SegmentRow(segment: segment)
                }
            }
        }
    }

    private var isBusy: Bool { !generating.isEmpty }

    private func routeLabel(_ feature: AIFeature) -> String {
        let route = settings.data.route(for: feature)
        return "\(route.provider.displayName) · \(route.model)"
    }

    private func run(_ feature: AIFeature) {
        errorMessage = nil
        generating.insert(feature)
        let data = settings.data
        let current = session
        Task {
            defer { generating.remove(feature) }
            do {
                let output = try await LLMClient.generate(
                    prompt: feature.prompt(for: current.transcriptText),
                    route: data.route(for: feature),
                    settings: data
                )
                var updated = current
                switch feature {
                case .summary: updated.notes.summary = output
                case .actionItems: updated.notes.actionItems = output
                case .decisions: updated.notes.decisions = output
                case .title:
                    let line = output
                        .components(separatedBy: .newlines)
                        .first?
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if let line, !line.isEmpty { updated.title = line }
                }
                await store.save(updated)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
