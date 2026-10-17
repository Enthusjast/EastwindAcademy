import { randomUUID } from "node:crypto";
import { rm } from "node:fs/promises";
import type { Context } from "../context.ts";
import { claim, recoverLeases } from "./claim.ts";
import { processJob } from "../modules/ai/ai.service.ts";
export function startRunner(ctx: Context) {
  const owner = randomUUID(),
    active = new Map<
      string,
      { controller: AbortController; leaseOwner: string }
    >();
  let stopping = false,
    ticking = false,
    lastCleanup = 0;
  recoverLeases(ctx);
  const tick = async () => {
    if (stopping || ticking) return;
    ticking = true;
    try {
      recoverLeases(ctx);
      for (const [id, item] of active) {
        const job = ctx.db.get<{ status: string }>(
          "SELECT status FROM jobs WHERE id=?",
          id,
        );
        if (!job || job.status === "cancelled") item.controller.abort();
        else
          ctx.db.run(
            "UPDATE jobs SET lease_expires_at=? WHERE id=? AND lease_owner=?",
            ctx.clock.now() + 300000,
            id,
            item.leaseOwner,
          );
      }
      while (active.size < ctx.env.JOB_CONCURRENCY) {
        const claimed = claim(ctx, owner, [...active.keys()]);
        if (!claimed) break;
        const { id, leaseOwner } = claimed;
        const controller = new AbortController();
        active.set(id, { controller, leaseOwner });
        void processJob(ctx, id, controller.signal)
          .catch(() => {
            ctx.db.run(
              "UPDATE jobs SET status='failed',error='任务执行失败，可重试',lease_owner=NULL,lease_expires_at=NULL WHERE id=? AND lease_owner=? AND status NOT IN ('cancelled','succeeded')",
              id,
              leaseOwner,
            );
          })
          .finally(() => active.delete(id));
      }
      if (ctx.clock.now() - lastCleanup > 3600000) {
        lastCleanup = ctx.clock.now();
        const files = ctx.db.all<{ id: string; audio_path: string }>(
          "SELECT id,audio_path FROM jobs WHERE audio_path IS NOT NULL AND created_at<? AND status NOT IN ('transcribing','generating','waiting')",
          ctx.clock.now() - 7 * 86400000,
        );
        for (const file of files) {
          await rm(file.audio_path, { force: true });
          await rm(file.audio_path + ".segments", {
            recursive: true,
            force: true,
          });
          ctx.db.run("UPDATE jobs SET audio_path=NULL WHERE id=?", file.id);
        }
      }
    } finally {
      ticking = false;
    }
  };
  const interval = setInterval(() => void tick(), 500);
  interval.unref();
  void tick();
  return async () => {
    stopping = true;
    clearInterval(interval);
    for (const item of active.values()) item.controller.abort();
    while (active.size) await new Promise((resolve) => setTimeout(resolve, 20));
  };
}
