import type { EventProgress } from "@eastwind/shared";
import type { Context } from "../../context.ts";
import {
  initialEvent,
  advanceEvent,
  type EventCommand,
} from "./event.rules.ts";

export function getEvent(
  ctx: Context,
  userId: string,
  eventId: string,
): EventProgress {
  const initial = initialEvent(eventId);
  const row = ctx.db.get<{
    status: EventProgress["status"];
    step: number;
    data_json: string;
  }>(
    "SELECT status,step,data_json FROM events WHERE user_id=? AND event_id=?",
    userId,
    eventId,
  );
  return row
    ? {
        eventId,
        status: row.status,
        step: row.step,
        data: JSON.parse(row.data_json),
      }
    : initial;
}
export function advance(
  ctx: Context,
  userId: string,
  eventId: string,
  body: EventCommand & { operationId: string },
): EventProgress {
  return ctx.db.operation(
    userId,
    body.operationId,
    "event",
    { eventId, ...body },
    ctx.clock,
    () => {
      const previous = getEvent(ctx, userId, eventId);
      const next = advanceEvent(previous, body, ctx.clock.now());
      ctx.db.run(
        "INSERT INTO events(user_id,event_id,status,step,data_json) VALUES(?,?,?,?,?) ON CONFLICT(user_id,event_id) DO UPDATE SET status=excluded.status,step=excluded.step,data_json=excluded.data_json",
        userId,
        eventId,
        next.status,
        next.step,
        JSON.stringify(next.data),
      );
      if (eventId === "pendulum" && next.status === "completed")
        ctx.db.run(
          "INSERT INTO experiments(user_id,event_id,gpa,completed_at) VALUES(?,?,3.3,?) ON CONFLICT(user_id,event_id) DO NOTHING",
          userId,
          eventId,
          ctx.clock.now(),
        );
      if (JSON.stringify(next) !== JSON.stringify(previous))
        ctx.db.run(
          "UPDATE saves SET revision=revision+1 WHERE user_id=?",
          userId,
        );
      return next;
    },
  );
}
