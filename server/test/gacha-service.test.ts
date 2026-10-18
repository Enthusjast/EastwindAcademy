import { randomUUID } from "node:crypto";
import { afterEach, describe, expect, it } from "vitest";
import { drawResult } from "@eastwind/shared";
import { fixture } from "./battle-fixture.ts";
import { history, recruit } from "../src/modules/gacha/gacha.service.ts";
import { sequenceRng } from "../src/providers/rng.ts";
const databases: ReturnType<typeof fixture>["db"][] = [];
function setup(balance = 2000) {
  const f = fixture(balance);
  databases.push(f.db);
  return f;
}
afterEach(() => {
  for (const db of databases.splice(0)) db.close();
});
describe("transactional recruitment", () => {
  it("sequential ten-draw changes guarantee immediately, and replay never spends or rolls again", () => {
    const f = setup();
    f.db.run("UPDATE pity SET purple=8,gold=45 WHERE user_id=?", f.userId);
    const request = { operationId: randomUUID(), count: 10 as const };
    const result = recruit(f.ctx, f.userId, request);
    expect(result.results.map((r) => r.quality)).toEqual([
      "blue",
      "purple",
      "blue",
      "blue",
      "gold",
      "blue",
      "blue",
      "blue",
      "blue",
      "blue",
    ]);
    expect(result.pity).toEqual({ purple: 5, gold: 5 });
    expect(result.balance).toBe(1000);
    expect(result.results[0]!.duplicate).toBe(true);
    expect(result.results[1]!.duplicate).toBe(false);
    expect(result.results[4]!.duplicate).toBe(false);
    f.ctx.rng = {
      next() {
        throw new Error("must not roll on retry");
      },
    };
    expect(recruit(f.ctx, f.userId, request)).toEqual(result);
    expect(drawResult.parse(result)).toEqual(result);
    expect(f.db.all("SELECT * FROM ledger")).toHaveLength(1);
    expect(history(f.ctx, f.userId).history).toEqual([result]);
    expect(history(f.ctx, "other-user").history).toEqual([]);
    expect(
      f.db.get<{ fragments: number }>(
        "SELECT fragments FROM player_characters WHERE user_id=? AND character_id=?",
        f.userId,
        "notekeeper",
      )!.fragments,
    ).toBe(8);
    expect(() => recruit(f.ctx, f.userId, { ...request, count: 1 })).toThrow(
      "其他请求",
    );
  });
  it("insufficient balance fails before RNG and does not leave history, characters, pity or operation", () => {
    const f = setup(99);
    f.ctx.rng = {
      next() {
        throw new Error("must not roll");
      },
    };
    expect(() =>
      recruit(f.ctx, f.userId, { operationId: randomUUID(), count: 1 }),
    ).toThrow("星石不足");
    expect(f.db.all("SELECT * FROM operations")).toHaveLength(0);
    expect(f.db.all("SELECT * FROM ledger")).toHaveLength(0);
    expect(history(f.ctx, f.userId).history).toHaveLength(0);
    expect(f.db.get("SELECT purple,gold FROM pity")).toEqual({
      purple: 0,
      gold: 0,
    });
  });
  it("rolls back all state when a later draw fails, allowing the same request to recover", () => {
    const f = setup();
    f.ctx.content.rules.gacha.duplicateFragments = 5;
    let calls = 0;
    f.ctx.rng = {
      next() {
        if (++calls === 5) throw new Error("test RNG failure");
        return 0.5;
      },
    };
    const request = { operationId: randomUUID(), count: 10 as const };
    expect(() => recruit(f.ctx, f.userId, request)).toThrow("test RNG failure");
    expect(f.db.all("SELECT * FROM ledger")).toHaveLength(0);
    expect(f.db.all("SELECT * FROM operations")).toHaveLength(0);
    expect(f.db.get("SELECT purple,gold FROM pity")).toEqual({
      purple: 0,
      gold: 0,
    });
    expect(
      f.db
        .all<{ fragments: number }>("SELECT fragments FROM player_characters")
        .map((r) => r.fragments),
    ).toEqual([0, 0, 0]);
    f.ctx.rng = sequenceRng([0.5, 0]);
    expect(recruit(f.ctx, f.userId, request).balance).toBe(1000);
  });
  it("keeps full-star duplicate fragments and caps history at the latest 100 operations", () => {
    const f = setup(11000);
    f.db.run("UPDATE player_characters SET stars=3 WHERE user_id=?", f.userId);
    for (let i = 0; i < 101; i++)
      recruit(f.ctx, f.userId, { operationId: randomUUID(), count: 1 });
    expect(history(f.ctx, f.userId).history).toHaveLength(100);
    expect(
      f.db.get<{ fragments: number }>(
        "SELECT fragments FROM player_characters WHERE user_id=? AND character_id=?",
        f.userId,
        "notekeeper",
      )!.fragments,
    ).toBeGreaterThan(3);
    expect(
      f.db.get<{ balance: number }>("SELECT balance FROM saves")!.balance,
    ).toBe(900);
  });
  it("loads recruitment price, probability and guarantee changes from content without code changes", () => {
    const f = setup(100);
    f.ctx.content.rules.gacha = {
      ...f.ctx.content.rules.gacha,
      price: 7,
      probabilities: { gold: 0.4, purple: 0.1, blue: 0.5 },
      purplePity: 2,
      goldPity: 3,
    };
    f.ctx.rng = sequenceRng([0.9, 0]);
    const result = recruit(f.ctx, f.userId, {
      operationId: randomUUID(),
      count: 10,
    });
    expect(result.balance).toBe(30);
    expect(result.results.map((r) => r.quality)).toEqual([
      "blue",
      "purple",
      "gold",
      "blue",
      "purple",
      "gold",
      "blue",
      "purple",
      "gold",
      "blue",
    ]);
    f.ctx.rng = sequenceRng([0.3, 0]);
    expect(
      recruit(f.ctx, f.userId, { operationId: randomUUID(), count: 1 })
        .results[0]!.quality,
    ).toBe("gold");
  });
  it("records actual configured duplicate gains, preserves full-star XP, and replays the committed configuration", () => {
    const f = setup();
    f.ctx.content.rules.gacha.duplicateFragments = 4;
    f.db.run("UPDATE player_characters SET xp=321,stars=3,fragments=6 WHERE user_id=? AND character_id=?", f.userId, "notekeeper");
    const request = { operationId: randomUUID(), count: 1 as const };
    const committed = recruit(f.ctx, f.userId, request);
    expect(committed.poolId).toBe("permanent");
    expect(committed.results[0]).toMatchObject({ characterId: "notekeeper", duplicate: true, fragmentGain: 4, fragments: 10 });
    const owned = f.db.all("SELECT * FROM player_characters WHERE user_id=? ORDER BY character_id", f.userId);
    f.ctx.content.rules.gacha.duplicateFragments = 99;
    f.ctx.rng = { next() { throw new Error("committed results must not reroll"); } };
    expect(recruit(f.ctx, f.userId, request)).toEqual(committed);
    expect(history(f.ctx, f.userId).history).toEqual([committed]);
    expect(f.db.all("SELECT * FROM player_characters WHERE user_id=? ORDER BY character_id", f.userId)).toEqual(owned);
    expect(f.db.get("SELECT xp,stars,fragments FROM player_characters WHERE user_id=? AND character_id=?", f.userId, "notekeeper")).toEqual({ xp: 321, stars: 3, fragments: 10 });
    f.ctx.rng = sequenceRng([.01, 0]);
    expect(recruit(f.ctx, f.userId, { operationId: randomUUID(), count: 1 }).results[0]).toMatchObject({ duplicate: false, fragmentGain: 0, fragments: 0 });
    expect(recruit(f.ctx, f.userId, { operationId: randomUUID(), count: 1 }).results[0]).toMatchObject({ duplicate: true, fragmentGain: 99, fragments: 99 });
  });
});
