import { v } from "convex/values";
import { query, mutation } from "./_generated/server";
import { sessionFields } from "./schema";

/** Full document shape returned to the client (system fields included). */
const sessionDoc = v.object({
  _id: v.id("sessions"),
  _creationTime: v.number(),
  ...sessionFields,
});

/**
 * All sessions, newest first (by the client-supplied createdAt timestamp).
 *
 * Called by the Swift app via:
 *   POST {deployment}/api/query
 *   {"path": "sessions:list", "args": {}, "format": "json"}
 */
export const list = query({
  args: {},
  returns: v.array(sessionDoc),
  handler: async (ctx) => {
    // Personal-notetaker scale: the sessions table is small and bounded, so a
    // full collect over the createdAt index is fine here.
    return await ctx.db
      .query("sessions")
      .withIndex("by_createdAt")
      .order("desc")
      .collect();
  },
});

/**
 * Insert or replace a session, keyed by the client-generated sessionId.
 * Replaying the same payload is idempotent (same key, same fields).
 *
 *   POST {deployment}/api/mutation
 *   {"path": "sessions:upsert", "args": {...session fields...}, "format": "json"}
 */
export const upsert = mutation({
  args: sessionFields,
  returns: v.id("sessions"),
  handler: async (ctx, args) => {
    const existing = await ctx.db
      .query("sessions")
      .withIndex("by_sessionId", (q) => q.eq("sessionId", args.sessionId))
      .unique();
    if (existing !== null) {
      await ctx.db.replace(existing._id, args);
      return existing._id;
    }
    return await ctx.db.insert("sessions", args);
  },
});

/**
 * Delete the session with the given sessionId. No-op if it doesn't exist,
 * so a retried delete is safe.
 *
 *   POST {deployment}/api/mutation
 *   {"path": "sessions:remove", "args": {"sessionId": "..."}, "format": "json"}
 */
export const remove = mutation({
  args: { sessionId: v.string() },
  returns: v.null(),
  handler: async (ctx, args) => {
    const existing = await ctx.db
      .query("sessions")
      .withIndex("by_sessionId", (q) => q.eq("sessionId", args.sessionId))
      .unique();
    if (existing !== null) {
      await ctx.db.delete(existing._id);
    }
    return null;
  },
});
