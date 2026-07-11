import { v } from "convex/values";
import { query, mutation, env } from "./_generated/server";
import { sessionFields } from "./schema";

/** Full document shape returned to the client (system fields included). */
const sessionDoc = v.object({
  _id: v.id("sessions"),
  _creationTime: v.number(),
  ...sessionFields,
});

/** Newest sessions returned to the client; a personal notetaker never needs more. */
const MAX_SESSIONS = 200;

/**
 * Shared-secret check. Fails closed: a deployment with no AUTH_TOKEN set
 * rejects every call (provision with `bunx convex env set AUTH_TOKEN ...`).
 *
 * The plain !== is not constant-time; with a 32-byte random token and remote
 * HTTP timing that's acceptable for this single-user threat model.
 */
function requireAuth(authToken: string): void {
  const expected = env.AUTH_TOKEN;
  if (expected === undefined || expected === "") {
    throw new Error(
      "AUTH_TOKEN is not configured on this deployment; rejecting all calls.",
    );
  }
  if (authToken !== expected) {
    throw new Error("Invalid auth token.");
  }
}

/**
 * The newest MAX_SESSIONS sessions, newest first (by the client-supplied
 * createdAt timestamp).
 *
 * Called by the Swift app via:
 *   POST {deployment}/api/query
 *   {"path": "sessions:list", "args": {"authToken": "..."}, "format": "json"}
 */
export const list = query({
  args: { authToken: v.string() },
  returns: v.array(sessionDoc),
  handler: async (ctx, args) => {
    requireAuth(args.authToken);
    return await ctx.db
      .query("sessions")
      .withIndex("by_createdAt")
      .order("desc")
      .take(MAX_SESSIONS);
  },
});

/**
 * Insert or replace a session, keyed by the client-generated sessionId.
 * Replaying the same payload is idempotent (same key, same fields).
 *
 *   POST {deployment}/api/mutation
 *   {"path": "sessions:upsert", "args": {...session fields..., "authToken": "..."}, "format": "json"}
 */
export const upsert = mutation({
  args: { ...sessionFields, authToken: v.string() },
  returns: v.id("sessions"),
  handler: async (ctx, args) => {
    requireAuth(args.authToken);
    // Strip the token so it is never persisted onto the document.
    const { authToken: _authToken, ...session } = args;
    const existing = await ctx.db
      .query("sessions")
      .withIndex("by_sessionId", (q) => q.eq("sessionId", session.sessionId))
      .unique();
    if (existing !== null) {
      await ctx.db.replace(existing._id, session);
      return existing._id;
    }
    return await ctx.db.insert("sessions", session);
  },
});

/**
 * Delete the session with the given sessionId. No-op if it doesn't exist,
 * so a retried delete is safe.
 *
 *   POST {deployment}/api/mutation
 *   {"path": "sessions:remove", "args": {"sessionId": "...", "authToken": "..."}, "format": "json"}
 */
export const remove = mutation({
  args: { sessionId: v.string(), authToken: v.string() },
  returns: v.null(),
  handler: async (ctx, args) => {
    requireAuth(args.authToken);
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
