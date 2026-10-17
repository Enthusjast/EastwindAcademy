import type { Context } from "../../context.ts";
import type { Handlers } from "../../http.ts";
import * as service from "./save.service.ts";
export function createHandlers(ctx: Context): Handlers {
  return {
    save: ({ userId }) => service.getSave(ctx, userId),
    position: ({ userId, body }) => service.position(ctx, userId, body),
    team: ({ userId, body }) => service.team(ctx, userId, body),
    star: ({ userId, body }) => service.star(ctx, userId, body),
    operation: ({ userId, params }) =>
      service.operation(ctx, userId, params.operationId!),
  };
}
