import Foundation

// MARK: - Core data model

struct TranscriptSegment: Codable, Hashable, Identifiable {
    var speaker: String // "Me" (microphone) or "Them" (system audio)
    var start: TimeInterval // seconds from session start
    var end: TimeInterval
    var text: String

    var id: String { "\(speaker)-\(start)-\(text.hashValue)" }

    private enum CodingKeys: String, CodingKey {
        case speaker, start, end, text
    }
}

struct MeetingNotes: Codable, Hashable {
    var summary: String?
    var actionItems: String?
    var decisions: String?
}

struct Session: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var createdAt: TimeInterval // unix seconds
    var durationSec: TimeInterval
    var segments: [TranscriptSegment]
    var notes: MeetingNotes

    // "id" is reserved-ish in several backends; use "sessionId" on the wire.
    private enum CodingKeys: String, CodingKey {
        case id = "sessionId"
        case title, createdAt, durationSec, segments, notes
    }

    var createdDate: Date { Date(timeIntervalSince1970: createdAt) }

    var transcriptText: String {
        segments
            .map { "[\(formatClock($0.start))] \($0.speaker): \($0.text)" }
            .joined(separator: "\n")
    }
}

func formatClock(_ seconds: TimeInterval) -> String {
    let total = Int(seconds.rounded())
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    return h > 0
        ? String(format: "%d:%02d:%02d", h, m, s)
        : String(format: "%02d:%02d", m, s)
}

// MARK: - AI features (each one is routable to a provider+model)

enum AIFeature: String, Codable, CaseIterable, Identifiable {
    case summary
    case actionItems
    case decisions
    case title

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .summary: return "Summary"
        case .actionItems: return "Action items"
        case .decisions: return "Decisions"
        case .title: return "Title"
        }
    }

    func prompt(for transcript: String) -> String {
        let instruction: String
        switch self {
        case .summary:
            instruction = """
            Summarize this call transcript in a few short paragraphs. Cover what was \
            discussed, the outcome, and anything left open. "Me" is the local user, \
            "Them" is everyone else on the call.
            """
        case .actionItems:
            instruction = """
            Extract the action items from this call transcript as a markdown checklist. \
            One line per item, with the owner in bold when it is clear who owns it \
            ("Me" is the local user, "Them" is the other side). If there are none, say so.
            """
        case .decisions:
            instruction = """
            List the decisions that were made on this call as short bullet points, \
            including any explicitly rejected alternatives. If no decisions were made, say so.
            """
        case .title:
            instruction = """
            Write a short descriptive title (at most 8 words) for this call transcript. \
            Reply with the title only — no quotes, no punctuation at the end.
            """
        }
        return "\(instruction)\n\n<transcript>\n\(transcript)\n</transcript>"
    }
}
