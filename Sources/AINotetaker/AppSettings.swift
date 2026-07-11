import Foundation

// MARK: - Providers

enum LLMProvider: String, Codable, CaseIterable, Identifiable {
    case anthropic
    case openAICompatible = "openai-compatible"
    case ollama

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .anthropic: return "Anthropic"
        case .openAICompatible: return "OpenAI-compatible"
        case .ollama: return "Ollama (local)"
        }
    }
}

/// Which provider+model an AI feature is routed to.
struct ModelRoute: Codable, Hashable {
    var provider: LLMProvider
    var model: String
}

// MARK: - Storage

enum StorageBackendKind: String, Codable, CaseIterable, Identifiable {
    case convex
    case local

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .convex: return "Convex (synced)"
        case .local: return "Local JSON (on-device)"
        }
    }
}

struct StorageSettings: Codable, Hashable {
    var backend: StorageBackendKind = .convex
    /// e.g. https://your-deployment.convex.cloud — until this is set, the app
    /// falls back to local JSON storage so it works out of the box.
    var convexDeploymentURL: String = ""
}

// MARK: - Settings

struct SettingsData: Codable, Hashable {
    // Secrets: live in memory for the UI and are persisted to the Keychain by
    // AppSettings. The CodingKeys below deliberately exclude them so they can
    // never end up in the UserDefaults blob.
    var anthropicAPIKey: String = ""
    var openAIAPIKey: String = ""
    var convexAuthToken: String = ""

    var openAIBaseURL: String = "http://localhost:8080/v1"
    var ollamaBaseURL: String = "http://localhost:11434"
    /// feature → model mapping: every AI feature is independently routable.
    var routes: [String: ModelRoute] = SettingsData.defaultRoutes
    var storage: StorageSettings = StorageSettings()
    var captureSystemAudio: Bool = true

    private enum CodingKeys: String, CodingKey {
        case openAIBaseURL, ollamaBaseURL, routes, storage, captureSystemAudio
    }

    static let defaultRoutes: [String: ModelRoute] = [
        AIFeature.summary.rawValue: ModelRoute(provider: .anthropic, model: "claude-opus-4-8"),
        AIFeature.actionItems.rawValue: ModelRoute(provider: .anthropic, model: "claude-opus-4-8"),
        AIFeature.decisions.rawValue: ModelRoute(provider: .anthropic, model: "claude-opus-4-8"),
        AIFeature.title.rawValue: ModelRoute(provider: .anthropic, model: "claude-haiku-4-5"),
    ]

    func route(for feature: AIFeature) -> ModelRoute {
        routes[feature.rawValue]
            ?? SettingsData.defaultRoutes[feature.rawValue]
            ?? ModelRoute(provider: .anthropic, model: "claude-opus-4-8")
    }
}

@MainActor
final class AppSettings: ObservableObject {
    @Published var data: SettingsData {
        didSet { save() }
    }

    private static let defaultsKey = "ai-notetaker.settings"

    private enum SecretAccount {
        static let anthropic = "anthropicAPIKey"
        static let openAI = "openAIAPIKey"
        static let convexToken = "convexAuthToken"
    }

    /// Last secrets written, to skip redundant Keychain writes on every keystroke.
    private var persistedSecrets: (String, String, String) = ("", "", "")

    init() {
        let raw = UserDefaults.standard.data(forKey: Self.defaultsKey)
        var loaded = raw.flatMap { try? JSONDecoder().decode(SettingsData.self, from: $0) }
            ?? SettingsData()
        Self.migrateSecretsFromDefaults(raw)
        loaded.anthropicAPIKey = KeychainHelper.read(SecretAccount.anthropic) ?? ""
        loaded.openAIAPIKey = KeychainHelper.read(SecretAccount.openAI) ?? ""
        loaded.convexAuthToken = KeychainHelper.read(SecretAccount.convexToken) ?? ""
        persistedSecrets = (loaded.anthropicAPIKey, loaded.openAIAPIKey, loaded.convexAuthToken)
        data = loaded
        // Rewrite the blob immediately: purges any legacy plaintext secrets,
        // since CodingKeys now excludes the secret fields.
        save()
    }

    private func save() {
        if let raw = try? JSONEncoder().encode(data) {
            UserDefaults.standard.set(raw, forKey: Self.defaultsKey)
        }
        let current = (data.anthropicAPIKey, data.openAIAPIKey, data.convexAuthToken)
        guard current != persistedSecrets else { return }
        KeychainHelper.write(current.0, account: SecretAccount.anthropic)
        KeychainHelper.write(current.1, account: SecretAccount.openAI)
        KeychainHelper.write(current.2, account: SecretAccount.convexToken)
        persistedSecrets = current
    }

    /// One-time migration: pull plaintext keys out of the pre-Keychain
    /// UserDefaults blob. Only fills empty Keychain slots so a re-run can never
    /// clobber newer values; the caller's save() then rewrites the blob without
    /// the secret fields. The legacy JSON key names equal the account names,
    /// which is why `json[account]` works.
    private static func migrateSecretsFromDefaults(_ raw: Data?) {
        guard let raw,
              let json = try? JSONSerialization.jsonObject(with: raw) as? [String: Any]
        else { return }
        for account in [SecretAccount.anthropic, SecretAccount.openAI] {
            if KeychainHelper.read(account) == nil,
               let legacy = json[account] as? String, !legacy.isEmpty {
                KeychainHelper.write(legacy, account: account)
            }
        }
    }
}

// MARK: - Feature → locality mapping (shown in Settings, documented in README)

struct FeatureLocality: Identifiable {
    let name: String
    let runsAt: String
    let detail: String
    var id: String { name }
}

enum FeatureCatalog {
    static let entries: [FeatureLocality] = [
        FeatureLocality(
            name: "Audio capture (mic + system)",
            runsAt: "Local",
            detail: "AVAudioEngine + ScreenCaptureKit. Raw audio never leaves this Mac and is never written to disk."
        ),
        FeatureLocality(
            name: "Transcription",
            runsAt: "Local",
            detail: "Apple Speech with on-device recognition required. No audio or text is sent to Apple."
        ),
        FeatureLocality(
            name: "Storage",
            runsAt: "Configurable",
            detail: "Convex (default — transcripts sync to your Convex instance) or Local JSON on disk. Bring-your-own Postgres is planned via the same backend protocol."
        ),
        FeatureLocality(
            name: "Summary · Action items · Decisions · Title",
            runsAt: "Model",
            detail: "The only step that may leave this Mac. Each feature is routed independently to Anthropic, any OpenAI-compatible endpoint, or a local Ollama model (fully local)."
        ),
    ]
}
