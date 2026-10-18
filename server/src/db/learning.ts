import type { Context } from "../context.ts";
import { requireRow } from "./client.ts";
export function ensureCourse(ctx: Context, courseId: string) {
  return requireRow(
    ctx.content.courses.find((c) => c.courseId === courseId),
    "课程不存在",
  );
}
export function grantOnboarding(ctx: Context, userId: string): boolean {
  const guide = ctx.db.get(
    "SELECT 1 FROM events WHERE user_id=? AND event_id=? AND status=?",
    userId,
    "minutes_guide",
    "completed",
  );
  const passed = ctx.db.get(
    "SELECT 1 FROM papers WHERE user_id=? AND best_score>=60 LIMIT 1",
    userId,
  );
  if (!guide || !passed) return false;
  const rewarded = ctx.db.credit(
    userId,
    ctx.content.rules.rewards.onboardingStones,
    "新手任务：纪要引导和首次课程通过",
    `onboarding:${userId}`,
    ctx.clock,
  );
  if (rewarded)
    ctx.db.run("UPDATE saves SET onboarding=1 WHERE user_id=?", userId);
  return rewarded;
}
