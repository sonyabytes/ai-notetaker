import Foundation

enum LLMError: LocalizedError {
    case missingAPIKey(String)
    case badURL(String)
    case http(Int, String)
    case badResponse(String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey(let provider):
            return "\(provider) API key is not set. Add it in Settings."
        case .badURL(let url):
            return "Invalid endpoint URL: \(url)"
        case .http(let code, let body):
            return "HTTP \(code): \(String(body.prefix(300)))"
        case .badResponse(let detail):
            return "Unexpected model response: \(detail)"
        }
    }
}

/// The single place where data may leave this Mac: LLM calls for note
/// generation. Which provider+model handles each feature is defined by the
/// feature → model mapping in Settings (ModelRoute). Ollama keeps even this
/// step fully local.
enum LLMClient {
    static func generate(prompt: String, route: ModelRoute, settings: SettingsData) async throws -> String {
        switch route.provider {
        case .anthropic:
            return try await anthropic(prompt: prompt, model: route.model, settings: settings)
        case .openAICompatible:
            return try await openAICompatible(prompt: prompt, model: route.model, settings: settings)
        case .ollama:
            return try await ollama(prompt: prompt, model: route.model, settings: settings)
        }
    }

    // MARK: Anthropic (Claude API, raw HTTP — no official Swift SDK)

    private static func anthropic(prompt: String, model: String, settings: SettingsData) async throws -> String {
        let key = settings.anthropicAPIKey.trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { throw LLMError.missingAPIKey("Anthropic") }

        let json = try await postJSON(
            url: URL(string: "https://api.anthropic.com/v1/messages")!,
            headers: [
                "x-api-key": key,
                "anthropic-version": "2023-06-01",
            ],
            body: [
                "model": model,
                "max_tokens": 16000,
                "messages": [["role": "user", "content": prompt]],
            ]
        )

        if json["type"] as? String == "error" {
            let message = (json["error"] as? [String: Any])?["message"] as? String
            throw LLMError.badResponse(message ?? "Anthropic API error")
        }
        guard let content = json["content"] as? [[String: Any]] else {
            throw LLMError.badResponse("missing content")
        }
        let text = content
            .filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
        guard !text.isEmpty else {
            let stop = json["stop_reason"] as? String ?? "unknown"
            throw LLMError.badResponse("empty response (stop_reason: \(stop))")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: OpenAI-compatible endpoint (LM Studio, llama.cpp server, vLLM, …)

    private static func openAICompatible(prompt: String, model: String, settings: SettingsData) async throws -> String {
        let base = settings.openAIBaseURL.trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: base + "/chat/completions") else { throw LLMError.badURL(base) }

        var headers: [String: String] = [:]
        let key = settings.openAIAPIKey.trimmingCharacters(in: .whitespaces)
        if !key.isEmpty { headers["Authorization"] = "Bearer \(key)" }

        let json = try await postJSON(
            url: url,
            headers: headers,
            body: [
                "model": model,
                "messages": [["role": "user", "content": prompt]],
            ]
        )
        guard let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let text = message["content"] as? String
        else { throw LLMError.badResponse("missing choices[0].message.content") }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Ollama (fully local)

    private static func ollama(prompt: String, model: String, settings: SettingsData) async throws -> String {
        let base = settings.ollamaBaseURL.trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: base + "/api/chat") else { throw LLMError.badURL(base) }

        let json = try await postJSON(
            url: url,
            headers: [:],
            body: [
                "model": model,
                "messages": [["role": "user", "content": prompt]],
                "stream": false,
            ]
        )
        guard let message = json["message"] as? [String: Any],
              let text = message["content"] as? String
        else { throw LLMError.badResponse("missing message.content") }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Shared

    private static func postJSON(
        url: URL, headers: [String: String], body: [String: Any]
    ) async throws -> [String: Any] {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 300
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (field, value) in headers {
            request.setValue(value, forHTTPHeaderField: field)
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw LLMError.badResponse("not an HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw LLMError.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LLMError.badResponse("response is not a JSON object")
        }
        return json
    }
}
