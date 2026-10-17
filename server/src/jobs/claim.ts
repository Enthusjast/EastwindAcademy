import { randomUUID } from "node:crypto";
import type { Context } from "../context.ts";
export function recoverLeases(ctx: Context) {
  ctx.db.run(
    "UPDATE jobs SET status='waiting',lease_owner=NULL,lease_expires_at=NULL WHERE status IN ('transcribing','generating') AND (lease_expires_at IS NULL OR lease_expires_at<=?)",
    ctx.clock.now(),
  );
}
export function claim(
  ctx: Context,
  owner: string,
  excluded: string[] = [],
): { id: string; leaseOwner: string } | undefined {
  return ctx.db.transaction(() => {
    const placeholders = excluded.map(() => "?").join(",");
    const job = ctx.db.get<{ id: string; stage: string }>(
      "SELECT id,stage FROM jobs WHERE status='waiting'" +
        (excluded.length ? ` AND id NOT IN (${placeholders})` : "") +
        " ORDER BY created_at LIMIT 1",
      ...excluded,
    );
    if (!job) return;
    const leaseOwner = owner + "_" + randomUUID();
    ctx.db.run(
      "UPDATE jobs SET status=?,lease_owner=?,lease_expires_at=?,attempt=attempt+1,updated_at=? WHERE id=?",
      job.stage === "transcribe" ? "transcribing" : "generating",
      leaseOwner,
      ctx.clock.now() + 300000,
      ctx.clock.now(),
      job.id,
    );
    return { id: job.id, leaseOwner };
  });
}
