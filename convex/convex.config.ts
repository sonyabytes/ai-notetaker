import { defineApp } from "convex/server";
import { v } from "convex/values";

const app = defineApp({
  env: {
    // Shared secret for this single-user deployment; every public function
    // rejects calls that don't present it. Optional so a fresh deployment
    // still pushes — but the functions fail closed until it is set:
    //   bunx convex env set AUTH_TOKEN "$(openssl rand -hex 32)"
    AUTH_TOKEN: v.optional(v.string()),
  },
});

export default app;
