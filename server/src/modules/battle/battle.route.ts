import type { Context } from "../../context.ts";
import type { Handlers } from "../../http.ts";
import { battleAction, getBattle, startBattle } from "./battle.service.ts";
export function createHandlers(ctx: Context): Handlers {
  return {
    battleStart: ({ userId, body }) => startBattle(ctx, userId, body),
    battleGet: ({ userId, params }) => getBattle(ctx, userId, params.battleId!),
    battleAction: ({ userId, params, body }) =>
      battleAction(ctx, userId, params.battleId!, body),
  };
}
