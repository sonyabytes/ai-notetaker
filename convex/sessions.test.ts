/// <reference types="vite/client" />
import { convexTest } from "convex-test";
import { beforeEach, expect, test, vi } from "vitest";
import { api } from "./_generated/api";
import schema from "./schema";

const modules = import.meta.glob("./**/*.ts");

const AUTH = "test-token";

// The generated `env` export is process.env, so vi.stubEnv (which patches
// process.env and auto-restores between tests) is how tests provision
// AUTH_TOKEN.
beforeEach(() => {
  vi.stubEnv("AUTH_TOKEN", AUTH);
});

function session(overrides: Partial<{ sessionId: string; title: string; createdAt: number }> = {}) {
  return {
    sessionId: "s1",
    title: "Call",
    createdAt: 100,
    durationSec: 60,
    segments: [{ speaker: "Me", start: 0, end: 1, text: "hi" }],
    notes: { summary: "sum" },
    ...overrides,
  };
}

test("upsert inserts and never persists the auth token", async () => {
  const t = convexTest(schema, modules);
  const id = await t.mutation(api.sessions.upsert, { ...session(), authToken: AUTH });
  const docs = await t.query(api.sessions.list, { authToken: AUTH });
  expect(docs).toHaveLength(1);
  expect(docs[0]._id).toEqual(id);
  expect(docs[0].title).toEqual("Call");
  // Regression: the token must be stripped before the write.
  expect("authToken" in docs[0]).toBe(false);
});

test("upsert with the same sessionId replaces instead of duplicating", async () => {
  const t = convexTest(schema, modules);
  const first = await t.mutation(api.sessions.upsert, { ...session(), authToken: AUTH });
  const second = await t.mutation(api.sessions.upsert, {
    ...session({ title: "Renamed" }),
    authToken: AUTH,
  });
  expect(second).toEqual(first);
  const docs = await t.query(api.sessions.list, { authToken: AUTH });
  expect(docs).toHaveLength(1);
  expect(docs[0].title).toEqual("Renamed");
});

test("remove deletes an existing session and no-ops on unknown ids", async () => {
  const t = convexTest(schema, modules);
  await t.mutation(api.sessions.upsert, { ...session(), authToken: AUTH });
  await t.mutation(api.sessions.remove, { sessionId: "s1", authToken: AUTH });
  expect(await t.query(api.sessions.list, { authToken: AUTH })).toHaveLength(0);
  // Retried / unknown delete resolves without throwing.
  await expect(
    t.mutation(api.sessions.remove, { sessionId: "nope", authToken: AUTH }),
  ).resolves.toBeNull();
});

test("list returns sessions newest-first by createdAt", async () => {
  const t = convexTest(schema, modules);
  for (const [sessionId, createdAt] of [
    ["a", 1],
    ["c", 3],
    ["b", 2],
  ] as const) {
    await t.mutation(api.sessions.upsert, {
      ...session({ sessionId, createdAt }),
      authToken: AUTH,
    });
  }
  const docs = await t.query(api.sessions.list, { authToken: AUTH });
  expect(docs.map((d) => d.sessionId)).toEqual(["c", "b", "a"]);
});

test("calls with a wrong token are rejected", async () => {
  const t = convexTest(schema, modules);
  await expect(t.query(api.sessions.list, { authToken: "wrong" })).rejects.toThrow(
    /Invalid auth token/,
  );
  await expect(
    t.mutation(api.sessions.upsert, { ...session(), authToken: "wrong" }),
  ).rejects.toThrow(/Invalid auth token/);
  await expect(
    t.mutation(api.sessions.remove, { sessionId: "s1", authToken: "wrong" }),
  ).rejects.toThrow(/Invalid auth token/);
});

test("fails closed when AUTH_TOKEN is not configured", async () => {
  vi.stubEnv("AUTH_TOKEN", "");
  const t = convexTest(schema, modules);
  await expect(t.query(api.sessions.list, { authToken: AUTH })).rejects.toThrow(
    /not configured/,
  );
});
