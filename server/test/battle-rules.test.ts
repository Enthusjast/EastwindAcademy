import { describe, expect, it } from "vitest";
import { stats } from "../src/db/rewards.ts";
import { loadContent } from "../src/db/seed.ts";
import {
  act,
  createBattle,
  damage,
} from "../src/modules/battle/battle.rules.ts";
import type { BattleState } from "../src/modules/battle/battle.rules.ts";
const content = loadContent();
function initial(difficulty: "tutorial" | "standard" = "standard") {
  return createBattle(
    "test-battle",
    difficulty,
    content.characters.slice(0, 3).map((c) => stats(c, 0, 0)),
    content.skills,
  );
}
function round(state: BattleState, action: "auto" | "guard" = "auto") {
  const current = state.round;
  while (state.status === "active" && state.round === current)
    state = act(state, action);
  return state;
}
describe("battle numerical rules", () => {
  it("rounds raw damage to nearest integer with a minimum of one", () => {
    expect(damage(24, 1.6, 10)).toBe(32);
    expect(damage(11, 1, 2.5)).toBe(10);
    expect(damage(1, 1, 999)).toBe(1);
  });
  it("skills are disabled for the next two own actions, with no mutation on rejection", () => {
    let state = act(initial(), "skill");
    expect(state.actors[0]!.cooldown).toBe(2);
    state = act(act(state, "attack"), "attack");
    expect(() => act(state, "skill")).toThrow("冷却");
    expect(state.actors[0]!.cooldown).toBe(2);
    state = round(state);
    expect(state.actors[0]!.cooldown).toBe(1);
    state = round(state);
    expect(state.actors[0]!.cooldown).toBe(0);
    expect(act(state, "skill").actors[0]!.cooldown).toBe(2);
  });
  it("guards halve one dragon hit, round up, and remain until the guarded actor is targeted", () => {
    let state = initial();
    state.dragon.attack = 31; // 25 damage -> 13 after guard
    state = round(state, "guard");
    expect(state.actors[0]!.hp).toBe(107);
    expect(state.actors.map((a) => a.guard)).toEqual([false, true, true]);
    expect(state.targetCursor).toBe(1);
  });
  it("rotates ordinary targets, warns one round ahead, and does not move pointer for area attacks", () => {
    let state = initial();
    state = round(state, "guard");
    expect(
      state.events.filter((e) => e.type === "charge").map((e) => e.round),
    ).toEqual([2]);
    expect(state.targetCursor).toBe(1);
    state = round(state, "guard");
    expect(state.targetCursor).toBe(2);
    state = round(state, "guard");
    expect(state.targetCursor).toBe(2);
    const third = state.events.filter(
      (e) => e.type === "hit" && e.actor === "dragon" && e.round === 3,
    );
    expect(third.map((e) => e.target)).toEqual(
      state.actors.map((a) => a.characterId),
    );
    state = round(state, "guard");
    expect(
      state.events
        .filter(
          (e) => e.type === "hit" && e.actor === "dragon" && e.round === 4,
        )
        .map((e) => e.target),
    ).toEqual(["assistant"]);
    for (const actor of state.actors) actor.hp = actor.maxHp = 1000;
    for (let i = 0; i < 6; i++) state = round(state, "guard");
    expect(
      state.events
        .filter((e) => e.type === "skill" && e.actor === "dragon")
        .map((e) => e.round),
    ).toEqual([3, 6, 9]);
    expect(
      state.events.filter((e) => e.type === "charge").map((e) => e.round),
    ).toEqual([2, 5, 8]);
  });
  it("skips defeated ordinary targets and losing has no further actions", () => {
    let state = initial();
    state.actors[0]!.hp = 0;
    state.turn = 1;
    state = round(state, "guard");
    expect(
      state.events.find((e) => e.type === "attack" && e.actor === "dragon")
        ?.target,
    ).toBe("swordsman");
    state.round = 3;
    for (const a of state.actors) a.hp = a.hp > 0 ? 1 : 0;
    state = round(state, "guard");
    expect(state.status).toBe("lost");
    expect(() => act(state, "auto")).toThrow("已经结束");
  });
  it("combines configured effects, shields max instead of stack, expires at caster turn, heals living lowest ratio", () => {
    let state = initial();
    state.skills.push({
      skillId: "test-combination",
      cooldown: 2,
      effects: [
        { type: "shield", amount: 18 },
        { type: "heal", amount: 12 },
        { type: "damage", multiplier: 1.8 },
      ],
    });
    state.actors[0]!.skillId = "test-combination";
    state.actors[1]!.hp = 50;
    state.actors[2]!.hp = 0;
    state.actors[1]!.shield = 25;
    state.shieldSources["swordsman"] = "swordsman";
    state = act(state, "skill");
    expect(state.actors.map((a) => a.shield)).toEqual([18, 25, 0]);
    expect(state.actors[1]!.hp).toBe(62);
    expect(state.dragon.hp).toBe(563);
    state = act(state, "attack");
    expect(state.actors[0]!.hp).toBe(114); // 24 incoming, 18 shield
    state = act(state, "attack");
    expect(state.actors[0]!.shield).toBe(0);
    expect(state.actors[2]!.hp).toBe(0);
  });
  it("shield-only auto avoids recast while another living shield remains", () => {
    const state = initial();
    state.actors[0]!.skillId = "barrier";
    state.actors[1]!.shield = 8;
    state.shieldSources["swordsman"] = "swordsman";
    expect(act(state, "auto").events[0]!.type).toBe("attack");
  });
  it.each([
    ["tutorial", 4],
    ["standard", 9],
  ] as const)(
    "initial level-one blue team wins %s in %i rounds with reproducible logs",
    (difficulty, rounds) => {
      let state = initial(difficulty);
      while (state.status === "active") state = act(state, "auto");
      expect(state.status).toBe("won");
      expect(state.round).toBe(rounds);
      expect(state.events.at(-1)!.type).toBe("victory");
      let replay = initial(difficulty);
      while (replay.status === "active") replay = act(replay, "auto");
      expect(replay).toEqual(state);
    },
  );
});
