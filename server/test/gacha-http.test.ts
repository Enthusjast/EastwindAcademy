import { randomUUID } from "node:crypto";
import { afterEach, describe, expect, it } from "vitest";
import { createApp } from "../src/app.ts";
import { tokenHash } from "../src/modules/auth/auth.service.ts";
import { fixture } from "./battle-fixture.ts";
import { sequenceRng } from "../src/providers/rng.ts";
const cleanup: (() => Promise<void>)[] = [];
afterEach(async () => {
  for (const close of cleanup.splice(0)) await close();
});
async function setup(balance = 2000) {
  const f = fixture(balance);
  const { app, ctx } = await createApp(f.ctx, { logger: false });
  const headers = { authorization: "Bearer combat-http-test-token" };
  f.db.run(
    "INSERT INTO sessions VALUES(?,?,?,?)",
    tokenHash("combat-http-test-token"),
    f.userId,
    f.ctx.clock.now() + 100000,
    f.ctx.clock.now(),
  );
  cleanup.push(async () => {
    await app.close();
    f.db.close();
  });
  return { ...f, ctx, app, headers };
}
describe("battle/recruitment HTTP integration", () => {
  it("concurrent replay of one UUID produces one debit, identical results and one history entry", async () => {
    const f = await setup();
    const payload = { operationId: randomUUID(), count: 10 };
    const replies = await Promise.all(
      Array.from({ length: 12 }, () =>
        f.app.inject({
          method: "POST",
          url: "/v1/gacha",
          headers: f.headers,
          payload,
        }),
      ),
    );
    expect(replies.map((r) => r.statusCode)).toEqual(Array(12).fill(200));
    for (const response of replies)
      expect(response.json()).toEqual(replies[0]!.json());
    expect(f.db.all("SELECT * FROM ledger")).toHaveLength(1);
    expect(f.db.all("SELECT * FROM gacha_history")).toHaveLength(1);
    expect(
      (
        await f.app.inject({
          method: "GET",
          url: `/v1/operations/${payload.operationId}`,
          headers: f.headers,
        })
      ).json().result,
    ).toEqual(replies[0]!.json());
  });
  it("different simultaneous UUIDs cannot overspend the last ten-draw balance", async () => {
    const f = await setup(1000);
    const replies = await Promise.all(
      Array.from({ length: 4 }, () =>
        f.app.inject({
          method: "POST",
          url: "/v1/gacha",
          headers: f.headers,
          payload: { operationId: randomUUID(), count: 10 },
        }),
      ),
    );
    expect(replies.filter((r) => r.statusCode === 200)).toHaveLength(1);
    expect(replies.filter((r) => r.statusCode === 409)).toHaveLength(3);
    expect(
      f.db.get("SELECT balance FROM saves WHERE user_id=?", f.userId),
    ).toEqual({ balance: 0 });
    expect(f.db.all("SELECT * FROM ledger")).toHaveLength(1);
    expect(f.db.all("SELECT * FROM operations")).toHaveLength(1);
  });
  it("enforces authentication, ownership, action validation and the shared response contract", async () => {
    const f = await setup();
    expect(
      (
        await f.app.inject({
          method: "POST",
          url: "/v1/gacha",
          payload: { operationId: randomUUID(), count: 1 },
        })
      ).statusCode,
    ).toBe(401);
    expect(
      (
        await f.app.inject({
          method: "POST",
          url: "/v1/gacha",
          headers: f.headers,
          payload: { operationId: randomUUID(), count: 2 },
        })
      ).statusCode,
    ).toBe(400);
    const operationId = randomUUID();
    const started = await f.app.inject({
      method: "POST",
      url: "/v1/battle",
      headers: f.headers,
      payload: { operationId, difficulty: "standard" },
    });
    expect(started.statusCode).toBe(200);
    const battleId = started.json().battleId;
    expect(started.json()).not.toHaveProperty("skills");
    expect(started.json()).not.toHaveProperty("shieldSources");
    const outsider = await f.app.inject({
      method: "POST",
      url: "/v1/auth/register",
      payload: { username: "outsider", password: "TestPassword_1234" },
    });
    const outsiderHeaders = {
      authorization: `Bearer ${outsider.json().accessToken}`,
    };
    expect(
      (
        await f.app.inject({
          method: "GET",
          url: `/v1/battle/${battleId}`,
          headers: outsiderHeaders,
        })
      ).statusCode,
    ).toBe(404);
    expect(
      (
        await f.app.inject({
          method: "GET",
          url: `/v1/operations/${operationId}`,
          headers: outsiderHeaders,
        })
      ).statusCode,
    ).toBe(404);
    expect(
      (
        await f.app.inject({
          method: "GET",
          url: "/v1/gacha/history",
          headers: outsiderHeaders,
        })
      ).json(),
    ).toEqual({ history: [] });
    expect(
      (
        await f.app.inject({
          method: "POST",
          url: `/v1/battle/${battleId}/action`,
          headers: outsiderHeaders,
          payload: { operationId: randomUUID(), action: "auto" },
        })
      ).statusCode,
    ).toBe(404);
    const action = await f.app.inject({
      method: "POST",
      url: `/v1/battle/${battleId}/action`,
      headers: f.headers,
      payload: { operationId: randomUUID(), action: "auto" },
    });
    expect(action.statusCode).toBe(200);
    expect(action.json().dragon.hp).toBe(568);
    expect(action.json().turn).toBe(1);
    expect(f.db.all("SELECT * FROM ledger")).toHaveLength(0);
  });
  it("changing enabled members preserves owned growth, committed history, and pity while new draws use the new list", async () => {
    const f = await setup();
    f.db.run("INSERT INTO player_characters(user_id,character_id,xp,stars,fragments) VALUES(?,?,?,?,?)", f.userId, "observer", 123, 2, 6);
    f.ctx.content.rules.gacha.duplicateFragments = 4;
    f.ctx.rng = sequenceRng([.1, .99]);
    const alpha = { operationId: randomUUID(), count: 1 };
    const firstReply = await f.app.inject({ method: "POST", url: "/v1/gacha", headers: f.headers, payload: alpha });
    expect(firstReply.statusCode).toBe(200);
    const first = firstReply.json();
    expect(first.poolId).toBe("permanent");
    expect(first.results[0]).toMatchObject({ characterId: "observer", duplicate: true, fragmentGain: 4, fragments: 10 });
    const owned = f.db.all("SELECT * FROM player_characters WHERE user_id=? ORDER BY character_id", f.userId);
    const pity = f.db.get("SELECT purple,gold FROM pity WHERE user_id=?", f.userId);
    f.ctx.content.rules.gacha.characterIds = f.ctx.content.rules.gacha.characterIds.filter((id) => id !== "observer");
    f.ctx.content.rules.gacha.duplicateFragments = 7;
    const contentReply = await f.app.inject({ method: "GET", url: "/v1/content" });
    expect(contentReply.statusCode).toBe(200);
    expect(contentReply.json().rules.gacha.characterIds).not.toContain("observer");
    expect(f.db.all("SELECT * FROM player_characters WHERE user_id=? ORDER BY character_id", f.userId)).toEqual(owned);
    expect(f.db.get("SELECT purple,gold FROM pity WHERE user_id=?", f.userId)).toEqual(pity);
    const replay = await f.app.inject({ method: "POST", url: "/v1/gacha", headers: f.headers, payload: alpha });
    expect(replay.json()).toEqual(first);
    expect(f.db.all("SELECT * FROM ledger")).toHaveLength(1);
    const second = await f.app.inject({ method: "POST", url: "/v1/gacha", headers: f.headers, payload: { operationId: randomUUID(), count: 1 } });
    expect(second.statusCode).toBe(200);
    expect(second.json().results[0]).toMatchObject({ characterId: "researcher", duplicate: false, fragmentGain: 0, fragments: 0 });
    expect(f.db.get("SELECT xp,stars,fragments FROM player_characters WHERE user_id=? AND character_id=?", f.userId, "observer")).toEqual({ xp: 123, stars: 2, fragments: 10 });
    const beforeEnable = f.db.get("SELECT purple,gold FROM pity WHERE user_id=?", f.userId);
    f.ctx.content.rules.gacha.characterIds.push("observer");
    expect(f.db.get("SELECT purple,gold FROM pity WHERE user_id=?", f.userId)).toEqual(beforeEnable);
    const third = await f.app.inject({ method: "POST", url: "/v1/gacha", headers: f.headers, payload: { operationId: randomUUID(), count: 1 } });
    expect(third.statusCode).toBe(200);
    expect(third.json().results[0]).toMatchObject({ characterId: "observer", duplicate: true, fragmentGain: 7, fragments: 17 });
    const save = await f.app.inject({ method: "GET", url: "/v1/save", headers: f.headers });
    expect(save.statusCode).toBe(200);
    expect(save.json().characters.find((c: { characterId: string }) => c.characterId === "observer")).toMatchObject({ xp: 123, stars: 2, fragments: 17 });
    const history = await f.app.inject({ method: "GET", url: "/v1/gacha/history", headers: f.headers });
    expect(history.json().history.find((r: { operationId: string }) => r.operationId === alpha.operationId)).toEqual(first);
  });
  it("legacy committed results without poolId or fragmentGain remain byte-for-byte unchanged after configuration edits", async () => {
    const f = await setup();
    const payload = { operationId: randomUUID(), count: 1 };
    const initial = await f.app.inject({ method: "POST", url: "/v1/gacha", headers: f.headers, payload });
    const legacy = initial.json();
    delete legacy.poolId;
    for (const outcome of legacy.results) delete outcome.fragmentGain;
    const json = JSON.stringify(legacy);
    f.db.run("UPDATE operations SET result_json=? WHERE operation_id=?", json, payload.operationId);
    f.db.run("UPDATE gacha_history SET result_json=? WHERE operation_id=?", json, payload.operationId);
    const owned = f.db.all("SELECT * FROM player_characters ORDER BY character_id");
    const pity = f.db.get("SELECT * FROM pity");
    f.ctx.content.rules.gacha.duplicateFragments = 100;
    f.ctx.content.rules.gacha.price = 1;
    f.ctx.content.rules.gacha.characterIds = f.ctx.content.rules.gacha.characterIds.filter((id) => id !== "observer");
    f.ctx.rng = { next() { throw new Error("legacy result must not reroll"); } };
    const replay = await f.app.inject({ method: "POST", url: "/v1/gacha", headers: f.headers, payload });
    expect(replay.statusCode).toBe(200);
    expect(replay.json()).toEqual(legacy);
    expect(replay.json()).not.toHaveProperty("poolId");
    expect(replay.json().results[0]).not.toHaveProperty("fragmentGain");
    const operation = await f.app.inject({ method: "GET", url: `/v1/operations/${payload.operationId}`, headers: f.headers });
    expect(operation.json().result).toEqual(legacy);
    const history = await f.app.inject({ method: "GET", url: "/v1/gacha/history", headers: f.headers });
    expect(history.json()).toEqual({ history: [legacy] });
    expect(f.db.get("SELECT result_json FROM operations WHERE operation_id=?", payload.operationId)).toEqual({ result_json: json });
    expect(f.db.get("SELECT result_json FROM gacha_history WHERE operation_id=?", payload.operationId)).toEqual({ result_json: json });
    expect(f.db.all("SELECT * FROM player_characters ORDER BY character_id")).toEqual(owned);
    expect(f.db.get("SELECT * FROM pity")).toEqual(pity);
    expect(f.db.all("SELECT * FROM ledger")).toHaveLength(1);
  });
  it("HTTP settlement failure atomically rolls back configured fragments, balance, pity and history, then retries the same UUID once", async () => {
    const f = await setup();
    f.ctx.content.rules.gacha.duplicateFragments = 6;
    const owned = f.db.all("SELECT * FROM player_characters ORDER BY character_id");
    const pity = f.db.get("SELECT * FROM pity");
    const payload = { operationId: randomUUID(), count: 10 };
    f.db.raw.exec("CREATE TRIGGER stop_gacha_history BEFORE INSERT ON gacha_history BEGIN SELECT RAISE(ABORT,'test history failure'); END");
    const failed = await f.app.inject({ method: "POST", url: "/v1/gacha", headers: f.headers, payload });
    expect(failed.statusCode).toBe(500);
    expect(f.db.get("SELECT balance FROM saves")).toEqual({ balance: 2000 });
    expect(f.db.all("SELECT * FROM player_characters ORDER BY character_id")).toEqual(owned);
    expect(f.db.get("SELECT * FROM pity")).toEqual(pity);
    for (const table of ["operations", "gacha_history", "ledger"]) expect(f.db.all(`SELECT * FROM ${table}`)).toHaveLength(0);
    f.db.raw.exec("DROP TRIGGER stop_gacha_history");
    const retried = await f.app.inject({ method: "POST", url: "/v1/gacha", headers: f.headers, payload });
    expect(retried.statusCode).toBe(200);
    expect(retried.json().poolId).toBe("permanent");
    expect(retried.json().results[0]).toMatchObject({ fragmentGain: 6 });
    const replay = await f.app.inject({ method: "POST", url: "/v1/gacha", headers: f.headers, payload });
    expect(replay.json()).toEqual(retried.json());
    expect(f.db.all("SELECT * FROM ledger")).toHaveLength(1);
    expect(f.db.all("SELECT * FROM operations")).toHaveLength(1);
    expect(f.db.all("SELECT * FROM gacha_history")).toHaveLength(1);
  });
});
