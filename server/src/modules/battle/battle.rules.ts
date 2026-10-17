import type { Battle, BattleEvent, Character } from "@eastwind/shared";
import type { Skill } from "../../context.ts";

export type BattleAction = "attack" | "skill" | "guard" | "auto";
/** Private persistence fields never go into the public contract. */
export interface BattleState extends Battle {
  skills: Skill[];
  shieldSources: Record<string, string>;
}
export class BattleRuleError extends Error {}
export type DragonConfig = Record<
  Battle["difficulty"],
  { hp: number; attack: number; defense: number }
>;
export const DRAGONS = {
  tutorial: { hp: 300, maxHp: 300, attack: 24, defense: 8 },
  standard: { hp: 600, maxHp: 600, attack: 30, defense: 10 },
} as const;
const AREA_ROUNDS = [3, 6, 9];

export function damage(
  attack: number,
  multiplier: number,
  defense: number,
): number {
  return Math.max(1, Math.round(attack * multiplier - defense * 0.6));
}

export function createBattle(
  battleId: string,
  difficulty: Battle["difficulty"],
  team: Character[],
  skills: Skill[],
  dragonConfig: DragonConfig = DRAGONS,
): BattleState {
  if (team.length !== 3 || new Set(team.map((c) => c.characterId)).size !== 3)
    throw new BattleRuleError("需要三名不同的角色");
  for (const actor of team)
    if (!skills.some((s) => s.skillId === actor.skillId))
      throw new BattleRuleError("技能配置缺失");
  return {
    battleId,
    difficulty,
    status: "active",
    round: 1,
    turn: 0,
    targetCursor: 0,
    actors: team.map((c) => ({
      characterId: c.characterId,
      name: c.name,
      hp: c.hp,
      maxHp: c.hp,
      attack: c.attack,
      defense: c.defense,
      skillId: c.skillId,
      cooldown: 0,
      guard: false,
      shield: 0,
    })),
    dragon: { ...dragonConfig[difficulty], maxHp: dragonConfig[difficulty].hp },
    events: [],
    rewarded: false,
    skills: structuredClone(skills),
    shieldSources: {},
  };
}

export function publicBattle(state: BattleState): Battle {
  const { skills: _skills, shieldSources: _sources, ...battle } = state;
  return battle;
}

/** A request commits exactly one living character's choice and, if due, the dragon turn. */
export function act(
  previous: BattleState,
  requested: BattleAction,
): BattleState {
  if (previous.status !== "active") throw new BattleRuleError("战斗已经结束");
  const state = structuredClone(previous);
  const actor = state.actors[state.turn];
  if (!actor || actor.hp <= 0) throw new BattleRuleError("行动顺序异常");
  const skill = state.skills.find((s) => s.skillId === actor.skillId);
  if (!skill) throw new BattleRuleError("技能配置缺失");
  if (requested === "skill" && actor.cooldown > 0)
    throw new BattleRuleError("技能还在冷却中");
  // Shield expiry is tied to the caster, not the recipient or wall clock.
  for (const target of state.actors) {
    if (state.shieldSources[target.characterId] === actor.characterId) {
      target.shield = 0;
      delete state.shieldSources[target.characterId];
    }
  }
  const shieldSkill = skill.effects.some((e) => e.type === "shield");
  const action =
    requested === "auto"
      ? actor.cooldown === 0 &&
        (!shieldSkill || !state.actors.some((a) => a.hp > 0 && a.shield > 0))
        ? "skill"
        : "attack"
      : requested;
  const emit = (
    type: BattleEvent["type"],
    from: string,
    target: string,
    amount = 0,
  ) =>
    state.events.push({
      type,
      actor: from,
      target,
      amount,
      round: state.round,
    });
  if (action === "guard") {
    actor.guard = true;
    emit("guard", actor.characterId, actor.characterId);
  } else if (action === "attack") {
    emit("attack", actor.characterId, "dragon");
    const amount = Math.min(
      state.dragon.hp,
      damage(actor.attack, 1, state.dragon.defense),
    );
    state.dragon.hp -= amount;
    emit("hit", actor.characterId, "dragon", amount);
  } else {
    emit("skill", actor.characterId, "dragon");
    for (const effect of skill.effects) {
      if (effect.type === "damage") {
        const amount = Math.min(
          state.dragon.hp,
          damage(actor.attack, effect.multiplier, state.dragon.defense),
        );
        state.dragon.hp -= amount;
        emit("hit", actor.characterId, "dragon", amount);
      } else if (effect.type === "shield") {
        for (const target of state.actors.filter((a) => a.hp > 0)) {
          if (effect.amount > target.shield) {
            target.shield = effect.amount;
            state.shieldSources[target.characterId] = actor.characterId;
          }
          emit("shield", actor.characterId, target.characterId, target.shield);
        }
      } else if (effect.type === "heal") {
        const target = state.actors
          .filter((a) => a.hp > 0)
          .sort((a, b) => a.hp / a.maxHp - b.hp / b.maxHp)[0];
        if (target) {
          const amount = Math.min(target.maxHp - target.hp, effect.amount);
          target.hp += amount;
          emit("heal", actor.characterId, target.characterId, amount);
        }
      }
    }
    actor.cooldown = skill.cooldown;
  }
  if (action !== "skill") actor.cooldown = Math.max(0, actor.cooldown - 1);
  if (state.dragon.hp <= 0) {
    state.status = "won";
    emit("down", "dragon", "dragon");
    emit("victory", "party", "dragon");
    return state;
  }
  const next = state.actors.findIndex((a, i) => i > state.turn && a.hp > 0);
  if (next !== -1) {
    state.turn = next;
    return state;
  }
  const area =
    state.difficulty === "standard" && AREA_ROUNDS.includes(state.round);
  let targets: BattleState["actors"];
  if (area) {
    targets = state.actors.filter((a) => a.hp > 0);
    emit("skill", "dragon", "party");
  } else {
    let index = state.targetCursor % state.actors.length;
    while (state.actors[index]!.hp <= 0)
      index = (index + 1) % state.actors.length;
    targets = [state.actors[index]!];
    state.targetCursor = (index + 1) % state.actors.length;
    emit("attack", "dragon", targets[0]!.characterId);
  }
  for (const target of targets) {
    let amount = damage(state.dragon.attack, 1, target.defense);
    if (target.guard) {
      amount = Math.max(1, Math.ceil(amount / 2));
      target.guard = false;
    }
    const absorbed = Math.min(target.shield, amount);
    target.shield -= absorbed;
    amount = Math.min(target.hp, amount - absorbed);
    target.hp -= amount;
    emit("hit", "dragon", target.characterId, amount);
    if (target.hp <= 0) {
      target.shield = 0;
      target.guard = false;
      emit("down", target.characterId, target.characterId);
    }
  }
  if (state.actors.every((a) => a.hp <= 0)) {
    state.status = "lost";
    emit("defeat", "dragon", "party");
    return state;
  }
  state.round++;
  state.turn = state.actors.findIndex((a) => a.hp > 0);
  if (state.difficulty === "standard" && AREA_ROUNDS.includes(state.round + 1))
    emit("charge", "dragon", "party");
  return state;
}
