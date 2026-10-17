import type { Context } from "../../context.ts";
import type { Save, EventProgress } from "@eastwind/shared";
import { AppError, requireRow } from "../../db/client.ts";
import { stats } from "../../db/rewards.ts";
export function getSave(ctx: Context, userId: string): Save {
  const s = requireRow(
    ctx.db.get<{
      balance: number;
      position_json: string;
      team_json: string;
      onboarding: number;
      revision: number;
    }>("SELECT * FROM saves WHERE user_id=?", userId),
  );
  const user = requireRow(
    ctx.db.get<{ username: string }>(
      "SELECT username FROM users WHERE id=?",
      userId,
    ),
  );
  const characters = ctx.db
    .all<{
      character_id: string;
      xp: number;
      stars: number;
      fragments: number;
    }>("SELECT * FROM player_characters WHERE user_id=?", userId)
    .map((c) => {
      const def = ctx.content.characters.find(
        (d) => d.characterId === c.character_id,
      );
      if (!def) throw new AppError("CONTENT_MISSING", "角色配置缺失", 500);
      return { ...stats(def, c.xp, c.stars), fragments: c.fragments };
    });
  const events = ctx.db
    .all<{
      event_id: string;
      status: EventProgress["status"];
      step: number;
      data_json: string;
    }>("SELECT * FROM events WHERE user_id=?", userId)
    .map((e) => ({
      eventId: e.event_id,
      status: e.status,
      step: e.step,
      data: JSON.parse(e.data_json),
    }));
  const pity = requireRow(
    ctx.db.get<{ purple: number; gold: number }>(
      "SELECT purple,gold FROM pity WHERE user_id=?",
      userId,
    ),
  );
  return {
    schemaVersion: 1,
    userId,
    username: user.username,
    balance: s.balance,
    position: JSON.parse(s.position_json),
    team: JSON.parse(s.team_json),
    characters,
    events,
    pity,
    onboarding: !!s.onboarding,
    revision: s.revision,
  };
}
export function position(
  ctx: Context,
  userId: string,
  body: { x: number; y: number },
) {
  if (
    ctx.content.places.some(
      (p) =>
        body.x > p.x - 10 &&
        body.x < p.x + p.width + 10 &&
        body.y > p.y - 10 &&
        body.y < p.y + p.height + 10,
    )
  )
    throw new AppError("COLLISION", "该位置位于建筑内");
  ctx.db.run(
    "UPDATE saves SET position_json=?,revision=revision+1 WHERE user_id=?",
    JSON.stringify(body),
    userId,
  );
  return { ok: true };
}
export function team(ctx: Context, userId: string, body: { team: string[] }) {
  return ctx.db.transaction(() => {
    if (
      new Set(body.team).size !== 3 ||
      body.team.some(
        (cid) =>
          !ctx.db.get(
            "SELECT 1 FROM player_characters WHERE user_id=? AND character_id=?",
            userId,
            cid,
          ),
      )
    )
      throw new AppError("INVALID_TEAM", "编队需要三名不同的已拥有角色");
    ctx.db.run(
      "UPDATE saves SET team_json=?,revision=revision+1 WHERE user_id=?",
      JSON.stringify(body.team),
      userId,
    );
    return getSave(ctx, userId);
  });
}
export function star(
  ctx: Context,
  userId: string,
  body: { operationId: string; characterId: string },
) {
  return ctx.db.operation(
    userId,
    body.operationId,
    "star",
    body,
    ctx.clock,
    () => {
      const c = requireRow(
        ctx.db.get<{ stars: number; fragments: number }>(
          "SELECT stars,fragments FROM player_characters WHERE user_id=? AND character_id=?",
          userId,
          body.characterId,
        ),
      );
      if (c.stars >= 3 || c.fragments < 3)
        throw new AppError("CANNOT_STAR", "需要3枚碎片，且星级小于3", 409);
      ctx.db.run(
        "UPDATE player_characters SET stars=stars+1,fragments=fragments-3 WHERE user_id=? AND character_id=?",
        userId,
        body.characterId,
      );
      return getSave(ctx, userId);
    },
  );
}
export function operation(ctx: Context, userId: string, operationId: string) {
  const op = requireRow(
    ctx.db.get<{ operation_id: string; kind: string; result_json: string }>(
      "SELECT operation_id,kind,result_json FROM operations WHERE operation_id=? AND user_id=?",
      operationId,
      userId,
    ),
  );
  return {
    operationId: op.operation_id,
    kind: op.kind,
    result: JSON.parse(op.result_json),
  };
}
