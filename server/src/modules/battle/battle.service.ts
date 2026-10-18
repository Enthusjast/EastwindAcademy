import { randomUUID } from "node:crypto";
import type { Context } from "../../context.ts";
import { AppError, requireRow } from "../../db/client.ts";
import { grantXp, stats } from "../../db/rewards.ts";
import { beijingDay } from "../../providers/clock.ts";
import {
  act,
  createBattle,
  publicBattle,
  BattleRuleError,
} from "./battle.rules.ts";
import type { BattleAction, BattleState } from "./battle.rules.ts";

export function startBattle(
  ctx: Context,
  userId: string,
  body: { operationId: string; difficulty: "tutorial" | "standard" },
) {
  return ctx.db.operation(
    userId,
    body.operationId,
    "battleStart",
    body,
    ctx.clock,
    () => {
      const save = requireRow(
        ctx.db.get<{ team_json: string }>(
          "SELECT team_json FROM saves WHERE user_id=?",
          userId,
        ),
        "存档不存在",
      );
      const ids = JSON.parse(save.team_json) as string[];
      const team = ids.map((characterId) => {
        const owned = requireRow(
          ctx.db.get<{ xp: number; stars: number }>(
            "SELECT xp,stars FROM player_characters WHERE user_id=? AND character_id=?",
            userId,
            characterId,
          ),
          "编队角色不存在",
        );
        const definition = requireRow(
          ctx.content.characters.find((c) => c.characterId === characterId),
          "角色配置缺失",
        );
        return stats(definition, owned.xp, owned.stars);
      });
      const state = createBattle(
        randomUUID(),
        body.difficulty,
        team,
        ctx.content.skills,
        ctx.content.rules.dragons,
      );
      ctx.db.run(
        "INSERT INTO battles VALUES(?,?,?,?)",
        state.battleId,
        userId,
        JSON.stringify(state),
        ctx.clock.now(),
      );
      return publicBattle(state);
    },
  );
}
export function loadBattle(
  ctx: Context,
  userId: string,
  battleId: string,
): BattleState {
  const row = requireRow(
    ctx.db.get<{ state_json: string }>(
      "SELECT state_json FROM battles WHERE id=? AND user_id=?",
      battleId,
      userId,
    ),
    "战斗不存在",
  );
  return JSON.parse(row.state_json) as BattleState;
}
export function getBattle(ctx: Context, userId: string, battleId: string) {
  return publicBattle(loadBattle(ctx, userId, battleId));
}
export function battleAction(
  ctx: Context,
  userId: string,
  battleId: string,
  body: { operationId: string; action: BattleAction },
) {
  return ctx.db.operation(
    userId,
    body.operationId,
    "battleAction",
    { battleId, ...body },
    ctx.clock,
    () => {
      let state: BattleState;
      try {
        state = act(loadBattle(ctx, userId, battleId), body.action);
      } catch (error) {
        if (error instanceof BattleRuleError)
          throw new AppError("INVALID_BATTLE_ACTION", error.message, 409);
        throw error;
      }
      if (
        state.status === "won" &&
        state.difficulty === "standard" &&
        ctx.content.rules.rewards.dragonDailyLimit > 0
      ) {
        const rewardKey = `battle:${userId}:${beijingDay(ctx.clock.now())}`;
        state.rewarded = ctx.db.credit(
          userId,
          ctx.content.rules.rewards.dragonStones,
          "标准恶龙每日首胜",
          rewardKey,
          ctx.clock,
        );
        if (state.rewarded)
          grantXp(
            ctx,
            userId,
            state.actors.map((a) => a.characterId),
            ctx.content.rules.rewards.dragonXp,
          );
      }
      ctx.db.run(
        "UPDATE battles SET state_json=? WHERE id=? AND user_id=?",
        JSON.stringify(state),
        battleId,
        userId,
      );
      return publicBattle(state);
    },
  );
}
