import type { Context } from "../../context.ts";
import type { Handlers } from "../../http.ts";
import { getEvent, advance } from "./event.service.ts";

export function createHandlers(ctx: Context): Handlers {
  return {
    eventGet: ({ userId, params }) => getEvent(ctx, userId, params.eventId!),
    eventAdvance: ({ userId, params, body }) =>
      advance(ctx, userId, params.eventId!, body),
  };
}
