import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Settings")
                    .font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
            Divider()
            Form {
                recordingSection
                storageSection
                routingSection
                providersSection
                localitySection
            }
            .formStyle(.grouped)
        }
        .frame(minWidth: 640, minHeight: 640)
    }

    private var recordingSection: some View {
        Section("Recording") {
            Toggle("Capture system audio (the other side of the call)", isOn: $settings.data.captureSystemAudio)
            Text("System audio capture needs the Screen & System Audio Recording permission. Turn it off to record your microphone only.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var storageSection: some View {
        Section("Storage") {
            Picker("Backend", selection: $settings.data.storage.backend) {
                ForEach(StorageBackendKind.allCases) { kind in
                    Text(kind.displayName).tag(kind)
                }
            }
            if settings.data.storage.backend == .convex {
                TextField(
                    "Convex deployment URL",
                    text: $settings.data.storage.convexDeploymentURL,
                    prompt: Text("https://your-deployment.convex.cloud")
                )
                .autocorrectionDisabled()
                SecureField("Convex auth token", text: $settings.data.convexAuthToken)
                Text("Must match the AUTH_TOKEN env var on your deployment (stored in the Keychain). See the README for provisioning.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Default backend. Transcripts and notes sync to this Convex instance (see convex/ in the repo for the server functions). Leave empty to stay on local JSON. Bring-your-own Postgres is planned.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Sessions are stored as JSON in ~/Library/Application Support/AINotetaker — nothing leaves this Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var routingSection: some View {
        Section("Feature → model mapping") {
            ForEach(AIFeature.allCases) { feature in
                let route = routeBinding(feature)
                HStack {
                    Text(feature.displayName)
                        .frame(width: 110, alignment: .leading)
                    Picker("", selection: route.provider) {
                        ForEach(LLMProvider.allCases) { provider in
                            Text(provider.displayName).tag(provider)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                    TextField("model", text: route.model)
                        .autocorrectionDisabled()
                }
            }
            Text("Each AI feature is routed independently. Pick Ollama to keep note generation fully on-device.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var providersSection: some View {
        Section("Model providers") {
            SecureField("Anthropic API key", text: $settings.data.anthropicAPIKey)
            TextField("OpenAI-compatible base URL", text: $settings.data.openAIBaseURL)
                .autocorrectionDisabled()
            SecureField("OpenAI-compatible API key (optional)", text: $settings.data.openAIAPIKey)
            TextField("Ollama base URL", text: $settings.data.ollamaBaseURL)
                .autocorrectionDisabled()
            Text("Keys are stored in the macOS Keychain and only ever sent to the endpoint they belong to.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var localitySection: some View {
        Section("What runs where") {
            ForEach(FeatureCatalog.entries) { entry in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(entry.name)
                            .font(.callout.weight(.medium))
                        Spacer()
                        Text(entry.runsAt)
                            .font(.caption.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(badgeColor(entry.runsAt).opacity(0.15))
                            .foregroundStyle(badgeColor(entry.runsAt))
                            .clipShape(Capsule())
                    }
                    Text(entry.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func badgeColor(_ runsAt: String) -> Color {
        switch runsAt {
        case "Local": return .green
        case "Configurable": return .blue
        default: return .orange
        }
    }

    private func routeBinding(_ feature: AIFeature) -> (provider: Binding<LLMProvider>, model: Binding<String>) {
        let get = { settings.data.route(for: feature) }
        return (
            provider: Binding(
                get: { get().provider },
                set: { newValue in
                    var route = get()
                    route.provider = newValue
                    settings.data.routes[feature.rawValue] = route
                }
            ),
            model: Binding(
                get: { get().model },
                set: { newValue in
                    var route = get()
                    route.model = newValue
                    settings.data.routes[feature.rawValue] = route
                }
            )
        )
    }
}
