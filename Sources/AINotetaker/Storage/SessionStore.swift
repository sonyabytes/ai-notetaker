import Foundation

// MARK: - Pluggable storage backends
//
// Default: Convex (the hosted instance configured in Settings).
// Built-in alternative: Local JSON on disk (fully on-device).
// Future: bring-your-own Postgres or any other store — implement this protocol.

protocol SessionStoreBackend {
    var displayName: String { get }
    func loadSessions() async throws -> [Session]
    func save(_ session: Session) async throws
    func delete(sessionId: String) async throws
}

enum StoreError: LocalizedError {
    case http(Int, String)
    case badResponse
    case backend(String)

    var errorDescription: String? {
        switch self {
        case .http(let code, let body):
            return "HTTP \(code): \(String(body.prefix(200)))"
        case .badResponse:
            return "Unexpected response from storage backend."
        case .backend(let message):
            return message
        }
    }
}

// MARK: - Local JSON (fully on-device)

struct LocalJSONStore: SessionStoreBackend {
    let displayName = "Local JSON"

    private var directory: URL {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AINotetaker/sessions", isDirectory: true)
    }

    func loadSessions() async throws -> [Session] {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let files = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        let decoder = JSONDecoder()
        return files
            .compactMap { url in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? decoder.decode(Session.self, from: data)
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func save(_ session: Session) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(session)
        try data.write(to: directory.appendingPathComponent("\(session.id).json"), options: .atomic)
    }

    func delete(sessionId: String) async throws {
        try? FileManager.default.removeItem(
            at: directory.appendingPathComponent("\(sessionId).json"))
    }
}

// MARK: - Convex (default hosted backend)

/// Talks to a Convex deployment through its public HTTP API
/// (POST {deployment}/api/query and /api/mutation). The server functions live
/// in this repo under convex/ — see README for deploy instructions.
struct ConvexStore: SessionStoreBackend {
    let baseURL: URL
    /// Shared secret checked by every function in convex/ (AUTH_TOKEN env var).
    let authToken: String
    let displayName = "Convex"

    func loadSessions() async throws -> [Session] {
        let value = try await call(endpoint: "query", path: "sessions:list", args: [:])
        let data = try JSONSerialization.data(withJSONObject: value)
        return try JSONDecoder().decode([Session].self, from: data)
    }

    func save(_ session: Session) async throws {
        let encoded = try JSONEncoder().encode(session)
        let args = try JSONSerialization.jsonObject(with: encoded) as? [String: Any] ?? [:]
        _ = try await call(endpoint: "mutation", path: "sessions:upsert", args: args)
    }

    func delete(sessionId: String) async throws {
        _ = try await call(
            endpoint: "mutation", path: "sessions:remove", args: ["sessionId": sessionId])
    }

    private func call(endpoint: String, path: String, args: [String: Any]) async throws -> Any {
        var args = args
        args["authToken"] = authToken
        var request = URLRequest(url: baseURL.appendingPathComponent("api/\(endpoint)"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "path": path,
            "args": args,
            "format": "json",
        ] as [String: Any])

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw StoreError.badResponse }
        guard http.statusCode == 200 else {
            throw StoreError.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw StoreError.badResponse
        }
        if json["status"] as? String == "success" {
            return json["value"] ?? NSNull()
        }
        throw StoreError.backend(json["errorMessage"] as? String ?? "Convex call failed")
    }
}

// MARK: - Observable store used by the UI

@MainActor
final class SessionStore: ObservableObject {
    @Published private(set) var sessions: [Session] = []
    @Published var lastError: String?
    @Published private(set) var backendName = "Local JSON"

    private var backend: SessionStoreBackend = LocalJSONStore()

    /// Picks the backend from settings. Convex is the default, but until a
    /// deployment URL is configured the app falls back to local JSON so it
    /// works out of the box (and stays fully local).
    func configure(with storage: StorageSettings, convexAuthToken: String) {
        if storage.backend == .convex,
           let url = URL(string: storage.convexDeploymentURL.trimmingCharacters(in: .whitespaces)),
           url.scheme?.hasPrefix("http") == true {
            backend = ConvexStore(baseURL: url, authToken: convexAuthToken)
        } else {
            backend = LocalJSONStore()
        }
        backendName = backend.displayName
        Task { await reload() }
    }

    func reload() async {
        do {
            sessions = try await backend.loadSessions()
            lastError = nil
        } catch {
            lastError = "Couldn't load sessions from \(backendName): \(error.localizedDescription)"
        }
    }

    func save(_ session: Session) async {
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index] = session
        } else {
            sessions.insert(session, at: 0)
        }
        do {
            try await backend.save(session)
            lastError = nil
        } catch {
            lastError = "Couldn't save to \(backendName): \(error.localizedDescription)"
        }
    }

    func delete(sessionId: String) async {
        sessions.removeAll { $0.id == sessionId }
        do {
            try await backend.delete(sessionId: sessionId)
        } catch {
            lastError = "Couldn't delete from \(backendName): \(error.localizedDescription)"
        }
    }
}
