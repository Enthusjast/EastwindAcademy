import type { Context } from "../../context.ts";
import type { Handlers } from "../../http.ts";
import { history, recruit } from "./gacha.service.ts";
export function createHandlers(ctx: Context): Handlers {
  return {
    gacha: ({ userId, body }) => recruit(ctx, userId, body),
    gachaHistory: ({ userId }) => history(ctx, userId),
  };
}
