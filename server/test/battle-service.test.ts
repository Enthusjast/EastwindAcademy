import { randomUUID } from "node:crypto";
import { afterEach, describe, expect, it } from "vitest";
import { battleSchema } from "@eastwind/shared";
import type { Battle } from "@eastwind/shared";
import { fixture } from "./battle-fixture.ts";
import {
  battleAction,
  getBattle,
  startBattle,
} from "../src/modules/battle/battle.service.ts";
const databases: ReturnType<typeof fixture>["db"][] = [];
function setup() {
  const f = fixture();
  databases.push(f.db);
  return f;
}
afterEach(() => {
  for (const db of databases.splice(0)) db.close();
});
function win(f: ReturnType<typeof fixture>, state: Battle) {
  while (state.status === "active")
    state = battleAction(f.ctx, f.userId, state.battleId, {
      operationId: randomUUID(),
      action: "auto",
    });
  return state;
}
describe("battle durable service", () => {
  it("persists immutable team statistics and skills, and readback never advances combat", () => {
    const f = setup();
    const request = {
      operationId: randomUUID(),
      difficulty: "standard" as const,
    };
    const state = startBattle(f.ctx, f.userId, request);
    expect(startBattle(f.ctx, f.userId, request)).toEqual(state);
    f.db.run(
      "UPDATE player_characters SET xp=1080,stars=3 WHERE user_id=?",
      f.userId,
    );
    f.ctx.content.skills[0]!.effects = [{ type: "damage", multiplier: 1000 }];
    expect(getBattle(f.ctx, f.userId, state.battleId)).toEqual(state);
    const action = { operationId: randomUUID(), action: "skill" as const };
    const after = battleAction(f.ctx, f.userId, state.battleId, action);
    expect(after.dragon.hp).toBe(568);
    expect(battleAction(f.ctx, f.userId, state.battleId, action)).toEqual(
      after,
    );
    expect(battleSchema.parse(after)).toEqual(after);
    expect(() => getBattle(f.ctx, "other-user", state.battleId)).toThrow(
      "战斗不存在",
    );
    expect(() =>
      battleAction(f.ctx, f.userId, state.battleId, {
        ...action,
        action: "guard",
      }),
    ).toThrow("其他请求");
  });
  it("awards standard first victory once per Beijing day to the snapshot team, tutorial never rewards", () => {
    const f = setup();
    const start = (difficulty: "tutorial" | "standard") =>
      startBattle(f.ctx, f.userId, { operationId: randomUUID(), difficulty });
    expect(win(f, start("tutorial")).rewarded).toBe(false);
    expect(win(f, start("standard")).rewarded).toBe(true);
    expect(win(f, start("standard")).rewarded).toBe(false);
    expect(
      f.db.get<{ balance: number }>(
        "SELECT balance FROM saves WHERE user_id=?",
        f.userId,
      )!.balance,
    ).toBe(2050);
    expect(
      f.db
        .all<{
          xp: number;
        }>("SELECT xp FROM player_characters WHERE user_id=?", f.userId)
        .map((a) => a.xp),
    ).toEqual([20, 20, 20]);
    f.setTime(Date.parse("2026-10-17T16:01:00Z"));
    expect(win(f, start("standard")).rewarded).toBe(true);
    expect(
      f.db.all("SELECT * FROM ledger WHERE user_id=?", f.userId),
    ).toHaveLength(2);
  });
  it("rolls back victory, currency and XP if settlement fails", () => {
    const f = setup();
    let state = startBattle(f.ctx, f.userId, {
      operationId: randomUUID(),
      difficulty: "standard",
    });
    while (!(state.round === 9 && state.turn === 2))
      state = battleAction(f.ctx, f.userId, state.battleId, {
        operationId: randomUUID(),
        action: "auto",
      });
    f.db.raw.exec(
      "CREATE TRIGGER stop_xp BEFORE UPDATE OF xp ON player_characters BEGIN SELECT RAISE(ABORT,'test failure'); END",
    );
    const op = { operationId: randomUUID(), action: "auto" as const };
    expect(() => battleAction(f.ctx, f.userId, state.battleId, op)).toThrow(
      "test failure",
    );
    expect(getBattle(f.ctx, f.userId, state.battleId)).toEqual(state);
    expect(f.db.all("SELECT * FROM ledger")).toHaveLength(0);
    expect(
      f.db.get("SELECT * FROM operations WHERE operation_id=?", op.operationId),
    ).toBeUndefined();
    f.db.raw.exec("DROP TRIGGER stop_xp");
    expect(battleAction(f.ctx, f.userId, state.battleId, op).rewarded).toBe(
      true,
    );
  });
  it("loads both dragon difficulties and victory rewards from content, retaining a battle snapshot", () => {
    const f = setup();
    f.ctx.content.rules.dragons = {
      tutorial: { hp: 47, attack: 5, defense: 2 },
      standard: { hp: 70, attack: 7, defense: 3 },
    };
    f.ctx.content.rules.rewards.dragonStones = 17;
    f.ctx.content.rules.rewards.dragonXp = 9;
    const tutorial = startBattle(f.ctx, f.userId, {
      operationId: randomUUID(),
      difficulty: "tutorial",
    });
    expect(tutorial.dragon).toEqual({
      hp: 47,
      maxHp: 47,
      attack: 5,
      defense: 2,
    });
    const standard = startBattle(f.ctx, f.userId, {
      operationId: randomUUID(),
      difficulty: "standard",
    });
    expect(standard.dragon).toEqual({
      hp: 70,
      maxHp: 70,
      attack: 7,
      defense: 3,
    });
    f.ctx.content.rules.dragons.standard.hp = 99999;
    expect(getBattle(f.ctx, f.userId, standard.battleId).dragon.hp).toBe(70);
    expect(win(f, standard).rewarded).toBe(true);
    expect(f.db.get("SELECT balance FROM saves")).toEqual({ balance: 2017 });
    expect(
      f.db
        .all<{ xp: number }>("SELECT xp FROM player_characters")
        .map((c) => c.xp),
    ).toEqual([9, 9, 9]);
  });
  it("dragon daily limit zero disables both currencies and XP; enabling it preserves replay and first-win uniqueness", () => {
    const f = setup();
    f.ctx.content.rules.dragons.standard.hp = 1;
    f.ctx.content.rules.rewards.dragonDailyLimit = 0;
    const start = () => startBattle(f.ctx, f.userId, { operationId: randomUUID(), difficulty: "standard" });
    const disabledBattle = start();
    const disabledAction = { operationId: randomUUID(), action: "auto" as const };
    f.db.raw.exec("CREATE TRIGGER forbid_disabled_xp BEFORE UPDATE OF xp ON player_characters BEGIN SELECT RAISE(ABORT,'XP must not update while rewards are disabled'); END");
    const disabledResult = battleAction(f.ctx, f.userId, disabledBattle.battleId, disabledAction);
    expect(disabledResult).toMatchObject({ status: "won", rewarded: false });
    expect(f.db.get("SELECT balance FROM saves")).toEqual({ balance: 2000 });
    expect(f.db.all("SELECT xp FROM player_characters")).toEqual([{ xp: 0 }, { xp: 0 }, { xp: 0 }]);
    expect(f.db.all("SELECT * FROM ledger")).toHaveLength(0);
    f.db.raw.exec("DROP TRIGGER forbid_disabled_xp");
    f.ctx.content.rules.rewards.dragonDailyLimit = 1;
    // A completed operation stays unchanged even when its former reward setting changes.
    expect(battleAction(f.ctx, f.userId, disabledBattle.battleId, disabledAction)).toEqual(disabledResult);
    expect(win(f, start()).rewarded).toBe(true);
    expect(win(f, start()).rewarded).toBe(false);
    expect(f.db.get("SELECT balance FROM saves")).toEqual({ balance: 2050 });
    expect(f.db.all("SELECT xp FROM player_characters")).toEqual([{ xp: 20 }, { xp: 20 }, { xp: 20 }]);
    expect(f.db.all("SELECT * FROM ledger")).toHaveLength(1);
    f.ctx.content.rules.rewards.dragonDailyLimit = 0;
    expect(win(f, start()).rewarded).toBe(false);
    expect(f.db.all("SELECT * FROM ledger")).toHaveLength(1);
  });
});
