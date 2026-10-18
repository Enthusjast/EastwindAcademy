import type { DrawResult } from "@eastwind/shared";
import type { Context } from "../../context.ts";
import { AppError, requireRow } from "../../db/client.ts";
import { drawOne } from "./gacha.rules.ts";
import type { Pity } from "./gacha.rules.ts";

export function recruit(
  ctx: Context,
  userId: string,
  body: { operationId: string; count: 1 | 10 },
): DrawResult {
  return ctx.db.operation(
    userId,
    body.operationId,
    "gacha",
    body,
    ctx.clock,
    () => {
      if (body.count !== 1 && body.count !== 10)
        throw new AppError("INVALID_COUNT", "招募次数必须为 1 或 10");
      // The debit is inside the same immediate transaction as pity, collection, history, and operation result.
      const config = ctx.content.rules.gacha;
      ctx.db.credit(
        userId,
        -config.price * body.count,
        `肥西路招募 ${body.count} 次`,
        null,
        ctx.clock,
      );
      let pity = requireRow(
        ctx.db.get<Pity>(
          "SELECT purple,gold FROM pity WHERE user_id=?",
          userId,
        ),
        "保底存档不存在",
      );
      const results: DrawResult["results"] = [];
      for (let i = 0; i < body.count; i++) {
        const drawn = drawOne(pity, ctx.content.characters, ctx.rng, config);
        pity = drawn.pity;
        const c = drawn.character;
        const owned = ctx.db.get<{ fragments: number }>(
          "SELECT fragments FROM player_characters WHERE user_id=? AND character_id=?",
          userId,
          c.characterId,
        );
        const fragmentGain = owned ? config.duplicateFragments : 0;
        if (owned)
          ctx.db.run(
            "UPDATE player_characters SET fragments=fragments+? WHERE user_id=? AND character_id=?",
            fragmentGain,
            userId,
            c.characterId,
          );
        else
          ctx.db.run(
            "INSERT INTO player_characters(user_id,character_id) VALUES(?,?)",
            userId,
            c.characterId,
          );
        results.push({
          characterId: c.characterId,
          name: c.name,
          quality: c.quality,
          duplicate: !!owned,
          fragments: owned ? owned.fragments + fragmentGain : 0,
          fragmentGain,
          index: i + 1,
        });
      }
      ctx.db.run(
        "UPDATE pity SET purple=?,gold=? WHERE user_id=?",
        pity.purple,
        pity.gold,
        userId,
      );
      const balance = requireRow(
        ctx.db.get<{ balance: number }>(
          "SELECT balance FROM saves WHERE user_id=?",
          userId,
        ),
      ).balance;
      const result: DrawResult = {
        operationId: body.operationId,
        poolId: config.poolId,
        balance,
        results,
        pity,
      };
      ctx.db.run(
        "INSERT INTO gacha_history VALUES(?,?,?,?)",
        body.operationId,
        userId,
        JSON.stringify(result),
        ctx.clock.now(),
      );
      return result;
    },
  );
}
export function history(ctx: Context, userId: string) {
  return {
    history: ctx.db
      .all<{
        result_json: string;
      }>("SELECT result_json FROM gacha_history WHERE user_id=? ORDER BY created_at DESC,rowid DESC LIMIT 100", userId)
      .map((r) => JSON.parse(r.result_json) as DrawResult),
  };
}
