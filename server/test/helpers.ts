import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { DB } from "../src/db/client.ts";
import { loadEnv } from "../src/env.ts";
import { createApp } from "../src/app.ts";
import { sequenceRng } from "../src/providers/rng.ts";
export async function fixture() {
  let now = Date.UTC(2026, 9, 17, 15, 59, 0);
  const directory = mkdtempSync(join(tmpdir(), "eastwind-test-"));
  const db = new DB(":memory:");
  const env = loadEnv({
    NODE_ENV: "test",
    DATA_DIR: directory,
    LOG_LEVEL: "silent",
    ADMIN_TOKEN: "test-admin-token-00000000000000000000",
  });
  const { app, ctx } = await createApp(
    { db, env, clock: { now: () => now }, rng: sequenceRng([0.99, 0.99]) },
    { logger: false },
  );
  return {
    app,
    ctx,
    db,
    directory,
    advance(ms: number) {
      now += ms;
    },
    async close() {
      await app.close();
      db.close();
      rmSync(directory, { recursive: true, force: true });
    },
    async register(username = "测试同学") {
      const r = await app.inject({
        method: "POST",
        url: "/v1/auth/register",
        payload: { username, password: "test-password-12345" },
      });
      if (r.statusCode !== 200) throw new Error(r.body);
      const auth = r.json() as { accessToken: string; userId: string };
      return {
        userId: auth.userId,
        headers: { authorization: "Bearer " + auth.accessToken },
      };
    },
  };
}
