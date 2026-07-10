import { defineSchema, defineTable } from "convex/server";
import { v } from "convex/values";

/**
 * Field validators shared between the schema and the public functions in
 * `sessions.ts`. The shape mirrors the wire format produced by the Swift
 * app's JSONEncoder (nil optionals are omitted, which matches v.optional).
 */
export const sessionFields = {
  // Client-generated UUID; unique key used by the Swift app for upsert/remove.
  sessionId: v.string(),
  title: v.string(),
  // Unix seconds.
  createdAt: v.number(),
  durationSec: v.number(),
  segments: v.array(
    v.object({
      speaker: v.string(),
      start: v.number(),
      end: v.number(),
      text: v.string(),
    }),
  ),
  notes: v.object({
    summary: v.optional(v.string()),
    actionItems: v.optional(v.string()),
    decisions: v.optional(v.string()),
  }),
};

export default defineSchema({
  sessions: defineTable(sessionFields)
    .index("by_sessionId", ["sessionId"])
    .index("by_createdAt", ["createdAt"]),
});
