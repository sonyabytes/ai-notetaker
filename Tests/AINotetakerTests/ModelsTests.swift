import XCTest

@testable import AINotetaker

final class ModelsTests: XCTestCase {

    // MARK: - Session wire shape

    /// Decodes exactly what Convex returns: system fields present, `id` on the
    /// wire as `sessionId`, optional notes fields omitted.
    func testSessionDecodesConvexWireShape() throws {
        let wire = """
        {
          "_id": "j57abc",
          "_creationTime": 1720000000123.5,
          "sessionId": "ABC-123",
          "title": "Weekly sync",
          "createdAt": 1720000000,
          "durationSec": 1800,
          "segments": [
            { "speaker": "Me", "start": 0.5, "end": 2.0, "text": "hello" }
          ],
          "notes": { "summary": "sum" }
        }
        """
        let session = try JSONDecoder().decode(Session.self, from: Data(wire.utf8))
        XCTAssertEqual(session.id, "ABC-123")
        XCTAssertEqual(session.title, "Weekly sync")
        XCTAssertEqual(session.segments.count, 1)
        XCTAssertEqual(session.segments[0].speaker, "Me")
        XCTAssertEqual(session.notes.summary, "sum")
        XCTAssertNil(session.notes.actionItems)
    }

    func testSessionEncodesIdAsSessionId() throws {
        let session = Session(
            id: "ABC-123",
            title: "Call",
            createdAt: 100,
            durationSec: 60,
            segments: [],
            notes: MeetingNotes()
        )
        let json = String(decoding: try JSONEncoder().encode(session), as: UTF8.self)
        XCTAssertTrue(json.contains("\"sessionId\":\"ABC-123\""))
        XCTAssertFalse(json.contains("\"id\""))
        XCTAssertFalse(json.contains("\"_id\""))
    }

    // MARK: - Settings

    func testRouteFallsBackToDefaultsForEveryFeature() {
        var data = SettingsData()
        data.routes = [:]
        for feature in AIFeature.allCases {
            XCTAssertEqual(
                data.route(for: feature),
                SettingsData.defaultRoutes[feature.rawValue],
                "missing route for \(feature.rawValue) should fall back to the default"
            )
        }
    }

    func testRouteOverrideWins() {
        var data = SettingsData()
        let custom = ModelRoute(provider: .ollama, model: "llama3")
        data.routes[AIFeature.summary.rawValue] = custom
        XCTAssertEqual(data.route(for: .summary), custom)
    }

    /// Load-bearing regression for the Keychain move: secrets must never reach
    /// the encoded blob that lands in UserDefaults.
    func testSecretsAreNeverEncoded() throws {
        var data = SettingsData()
        data.anthropicAPIKey = "sk-ant-test-secret"
        data.openAIAPIKey = "sk-oai-test-secret"
        data.convexAuthToken = "convex-test-token"
        let json = String(decoding: try JSONEncoder().encode(data), as: UTF8.self)
        XCTAssertFalse(json.contains("sk-ant-test-secret"))
        XCTAssertFalse(json.contains("sk-oai-test-secret"))
        XCTAssertFalse(json.contains("convex-test-token"))
        XCTAssertFalse(json.contains("anthropicAPIKey"))
        XCTAssertFalse(json.contains("openAIAPIKey"))
        XCTAssertFalse(json.contains("convexAuthToken"))
    }

    // MARK: - formatClock

    func testFormatClock() {
        XCTAssertEqual(formatClock(59), "00:59")
        XCTAssertEqual(formatClock(61), "01:01")
        XCTAssertEqual(formatClock(3661), "1:01:01")
    }
}
