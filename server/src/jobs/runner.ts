import { randomUUID } from "node:crypto";
import { rm } from "node:fs/promises";
import type { Context } from "../context.ts";
import { claim, recoverLeases } from "./claim.ts";
import { AUDIO_RETENTION_MS, processJob } from "../modules/ai/ai.service.ts";
export function startRunner(
  ctx: Context,
  reportError: (event: string, code: string) => void = (event, code) =>
    console.warn(JSON.stringify({ event, code })),
) {
  const owner = randomUUID(),
    active = new Map<
      string,
      { controller: AbortController; leaseOwner: string }
    >();
  let stopping = false,
    ticking = false,
    lastCleanup = -Infinity;
  const warn = (event: string, error: unknown) => {
    const value = (error as { code?: unknown } | null)?.code;
    // Filesystem messages may contain paths or filenames chosen by a user.
    // Report only bounded machine codes, never the raw error or private data.
    reportError(
      event,
      typeof value === "string" && /^[A-Z0-9_]{1,64}$/.test(value)
        ? value
        : "UNKNOWN",
    );
  };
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
            try {
              ctx.db.run(
                "UPDATE jobs SET status='failed',error='任务执行失败，可重试',lease_owner=NULL,lease_expires_at=NULL WHERE id=? AND lease_owner=? AND status NOT IN ('cancelled','succeeded')",
                id,
                leaseOwner,
              );
            } catch (error) {
              warn("JOB_RESULT_SAVE_FAILED", error);
            }
          })
          .finally(() => active.delete(id));
      }
      if (ctx.clock.now() - lastCleanup >= 3600000) {
        const excluded = [...active.keys()];
        const files = ctx.db.all<{ id: string; audio_path: string }>(
          "SELECT id,audio_path FROM jobs WHERE audio_path IS NOT NULL AND created_at<=? AND status NOT IN ('transcribing','generating','waiting')" +
            (excluded.length
              ? ` AND id NOT IN (${excluded.map(() => "?").join(",")})`
              : ""),
          ctx.clock.now() - AUDIO_RETENTION_MS,
          ...excluded,
        );
        lastCleanup = ctx.clock.now();
        for (const file of files) {
          if (stopping) break;
          try {
            await rm(file.audio_path, { force: true });
            await rm(file.audio_path + ".segments", {
              recursive: true,
              force: true,
              maxRetries: 10,
              retryDelay: 100,
            });
            ctx.db.run(
              "UPDATE jobs SET audio_path=NULL WHERE id=? AND audio_path=?",
              file.id,
              file.audio_path,
            );
          } catch (error) {
            // Keep the reference for the next retention pass and let other
            // records proceed; one locked file must not stop the API process.
            warn("AUDIO_CLEANUP_FAILED", error);
          }
        }
      }
    } catch (error) {
      warn("JOB_RUNNER_TICK_FAILED", error);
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
    while (ticking || active.size)
      await new Promise((resolve) => setTimeout(resolve, 20));
  };
}
