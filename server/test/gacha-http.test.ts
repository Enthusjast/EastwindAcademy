import { randomUUID } from "node:crypto";
import { afterEach, describe, expect, it } from "vitest";
import { createApp } from "../src/app.ts";
import { tokenHash } from "../src/modules/auth/auth.service.ts";
import { fixture } from "./battle-fixture.ts";
const cleanup: (() => Promise<void>)[] = [];
afterEach(async () => {
  for (const close of cleanup.splice(0)) await close();
});
async function setup(balance = 2000) {
  const f = fixture(balance);
  const { app } = await createApp(f.ctx, { logger: false });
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
  return { ...f, app, headers };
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
});
