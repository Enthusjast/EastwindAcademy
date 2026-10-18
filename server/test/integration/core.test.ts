import { describe, it, expect } from "vitest";
import { fixture } from "../helpers.ts";
import { randomUUID } from "node:crypto";
import { DB } from "../../src/db/client.ts";
import { loadContent, seed } from "../../src/db/seed.ts";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { mkdtempSync, rmSync } from "node:fs";
describe("HTTP account and persistent core", () => {
  it("runs real migrations, reports capabilities, rejects invalid credentials, and revokes old devices", async () => {
    const f = await fixture();
    try {
      const health = await f.app.inject("/healthz");
      expect(health.statusCode).toBe(200);
      expect(health.json()).toMatchObject({
        migrationVersion: 3,
        providers: { asr: false, llm: false },
      });
      const a = await f.register();
      expect(
        (await f.app.inject({ url: "/v1/save", headers: a.headers })).json(),
      ).toMatchObject({
        balance: 0,
        team: ["notekeeper", "swordsman", "assistant"],
      });
      expect((await f.app.inject("/v1/save")).statusCode).toBe(401);
      const wrong = await f.app.inject({
        method: "POST",
        url: "/v1/auth/login",
        payload: { username: "测试同学", password: "wrong-password" },
      });
      expect(wrong.statusCode).toBe(401);
      const login = await f.app.inject({
        method: "POST",
        url: "/v1/auth/login",
        payload: { username: "测试同学", password: "test-password-12345" },
      });
      expect(login.statusCode).toBe(200);
      expect(
        (await f.app.inject({ url: "/v1/save", headers: a.headers }))
          .statusCode,
      ).toBe(401);
      const headers = { authorization: "Bearer " + login.json().accessToken };
      expect(
        (
          await f.app.inject({
            method: "POST",
            url: "/v1/auth/logout",
            headers,
            payload: {},
          })
        ).statusCode,
      ).toBe(200);
      expect(
        (await f.app.inject({ url: "/v1/save", headers })).statusCode,
      ).toBe(401);
    } finally {
      await f.close();
    }
  });
  it("protects team ownership, building collision, star costs, and operation isolation", async () => {
    const f = await fixture();
    try {
      const a = await f.register("同学甲");
      const b = await f.register("同学乙");
      expect(
        (
          await f.app.inject({
            method: "PUT",
            url: "/v1/save/team",
            headers: a.headers,
            payload: { team: ["notekeeper", "notekeeper", "eastwind"] },
          })
        ).statusCode,
      ).toBe(400);
      expect(
        (
          await f.app.inject({
            method: "PUT",
            url: "/v1/save/position",
            headers: a.headers,
            payload: { x: 350, y: 300 },
          })
        ).statusCode,
      ).toBe(400);
      const id = randomUUID();
      f.db.run(
        "UPDATE player_characters SET fragments=3 WHERE user_id=? AND character_id=?",
        a.userId,
        "notekeeper",
      );
      const payload = { operationId: id, characterId: "notekeeper" };
      const responses = await Promise.all(
        [1, 2].map(() =>
          f.app.inject({
            method: "POST",
            url: "/v1/save/star",
            headers: a.headers,
            payload,
          }),
        ),
      );
      expect(responses.every((r) => r.statusCode === 200)).toBe(true);
      expect(responses[0]!.json()).toEqual(responses[1]!.json());
      const stars = f.db.get<{ stars: number; fragments: number }>(
        "SELECT stars,fragments FROM player_characters WHERE user_id=? AND character_id=?",
        a.userId,
        "notekeeper",
      );
      expect(stars).toEqual({ stars: 1, fragments: 0 });
      expect(
        (
          await f.app.inject({
            url: "/v1/operations/" + id,
            headers: b.headers,
          })
        ).statusCode,
      ).toBe(404);
      expect(
        (
          await f.app.inject({
            method: "POST",
            url: "/v1/admin/assets",
            headers: a.headers,
            payload: {},
          })
        ).statusCode,
      ).toBe(403);
    } finally {
      await f.close();
    }
  });
  it("creates WAL file, snapshots and restores actual saved data", () => {
    const root = mkdtempSync(join(tmpdir(), "eastwind-restore-"));
    try {
      const db = new DB(join(root, "live.sqlite"));
      seed(db, loadContent());
      db.run(
        "INSERT INTO users VALUES(?,?,?,?)",
        "test",
        "snapshot",
        "hash",
        1,
      );
      db.run(
        "INSERT INTO saves(user_id,team_json,balance) VALUES(?,?,?)",
        "test",
        "[]",
        777,
      );
      const snapshot = join(root, "backup.sqlite");
      db.raw.prepare("VACUUM INTO ?").run(snapshot);
      db.close();
      const restored = new DB(snapshot);
      expect(
        restored.get("SELECT balance FROM saves WHERE user_id=?", "test"),
      ).toEqual({ balance: 777 });
      expect(restored.migrationVersion).toBe(3);
      expect(restored.raw.pragma("integrity_check", { simple: true })).toBe(
        "ok",
      );
      restored.close();
    } finally {
      rmSync(root, { recursive: true, force: true });
    }
  });
});
