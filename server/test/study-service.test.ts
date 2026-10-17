import { afterEach, describe, expect, it } from "vitest";
import { randomUUID } from "node:crypto";
import { rmSync } from "node:fs";
import { beijingDay } from "../src/providers/clock.ts";
import {
  courseGpa,
  selectQuestions,
} from "../src/modules/study/study.rules.ts";
import * as study from "../src/modules/study/study.service.ts";
import { fixture } from "./study-fixture.ts";
let f: ReturnType<typeof fixture> | undefined;
afterEach(() => {
  f?.ctx.db.close();
  if (f) rmSync(f.folder, { recursive: true, force: true });
  f = undefined;
});
function answerKey(
  ctx: ReturnType<typeof fixture>["ctx"],
  paper: ReturnType<typeof study.paper>,
) {
  return paper.questions.map(
    (q) =>
      JSON.parse(
        ctx.db.get<{ data_json: string }>(
          "SELECT data_json FROM questions WHERE id=?",
          q.questionId,
        )!.data_json,
      ).answer as number,
  );
}
describe("study daily rules and durable economy", () => {
  it("has forty different sourced internal-review example questions per course", () => {
    f = fixture();
    for (const course of f.ctx.content.courses) {
      const qs = f.ctx.db
        .all<{
          data_json: string;
        }>("SELECT data_json FROM questions WHERE course_id=? AND reviewed=1", course.courseId)
        .map((r) => JSON.parse(r.data_json));
      expect(qs).toHaveLength(40);
      expect(new Set(qs.map((q) => q.prompt)).size).toBe(40);
      expect(
        qs.every(
          (q) =>
            q.sourceNote &&
            q.sources.length &&
            q.options[q.answer] &&
            q.explanation &&
            q.reviewStatus.includes("pending_owner"),
        ),
      ).toBe(true);
    }
  });
  it("uses Beijing midnight and fixes the paper across retries/restarts", () => {
    f = fixture();
    expect(beijingDay(Date.parse("2026-10-17T15:59:59Z"))).toBe("2026-10-17");
    expect(beijingDay(Date.parse("2026-10-17T16:00:00Z"))).toBe("2026-10-18");
    const p = study.paper(f.ctx, "alice", "calculus");
    expect(study.paper(f.ctx, "alice", "calculus")).toEqual(p);
    expect(
      p.questions.every((q) => !("answer" in q) && !("explanation" in q)),
    ).toBe(true);
  });
  it("avoids repeats in seven daily papers and rotates oldest when needed", () => {
    f = fixture();
    const seen = new Set<string>();
    for (let d = 0; d < 7; d++) {
      const p = study.paper(f.ctx, "alice", "programming");
      for (const q of p.questions) {
        expect(seen.has(q.questionId)).toBe(false);
        seen.add(q.questionId);
      }
      f.time.value += 86400000;
    }
    expect(seen.size).toBe(35);
    const fallback = selectQuestions(
      Array.from({ length: 5 }, (_, i) => ({
        id: String(i),
        lastDay: `2026-10-${14 + i}`,
      })),
      "2026-10-18",
      { next: () => 0.1 },
    );
    expect(fallback).toEqual(["0", "1", "2", "3", "4"]);
  });
  it("retries failed answers, pays once, preserves operation replay and highest score", () => {
    f = fixture();
    const { ctx } = f;
    const p = study.paper(ctx, "alice", "calculus");
    const correct = answerKey(ctx, p);
    const wrong = correct.map(
      (a, i) => (a + 1) % p.questions[i]!.options.length,
    );
    const bad = study.answer(ctx, "alice", "calculus", {
      operationId: randomUUID(),
      paperId: p.paperId,
      answers: wrong,
    });
    expect(bad.score).toBe(0);
    expect(bad.rewarded).toBe(false);
    expect(study.mistakes(ctx, "alice", "calculus").questions).toHaveLength(5);
    const body = {
      operationId: randomUUID(),
      paperId: p.paperId,
      answers: correct,
    };
    const good = study.answer(ctx, "alice", "calculus", body);
    expect(good.score).toBe(100);
    expect(good.balance).toBe(50);
    expect(study.answer(ctx, "alice", "calculus", body)).toEqual(good);
    expect(
      study.answer(ctx, "alice", "calculus", {
        ...body,
        operationId: randomUUID(),
      }).rewarded,
    ).toBe(false);
    expect(
      ctx.db
        .all<{
          xp: number;
        }>("SELECT xp FROM player_characters WHERE user_id=?", "alice")
        .map((c) => c.xp),
    ).toEqual([20, 20, 20]);
    expect(
      study
        .courses(ctx, "alice")
        .courses.find((c) => c.courseId === "calculus")!.gpa,
    ).toBe(4);
    expect(() =>
      study.answer(ctx, "alice", "calculus", { ...body, answers: wrong }),
    ).toThrow(/编号/);
  });
  it("gates physics reward on completed experiment and isolates user/date", () => {
    f = fixture();
    const { ctx } = f;
    const p = study.paper(ctx, "alice", "physics");
    const body = {
      operationId: randomUUID(),
      paperId: p.paperId,
      answers: answerKey(ctx, p),
    };
    expect(() => study.answer(ctx, "alice", "physics", body)).toThrow(/单摆/);
    expect(() => study.answer(ctx, "bob", "physics", body)).toThrow();
    ctx.db.run(
      "INSERT INTO experiments VALUES(?,?,?,?)",
      "alice",
      "pendulum",
      3.3,
      f.time.value,
    );
    expect(study.answer(ctx, "alice", "physics", body).balance).toBe(50);
    f.time.value += 86400000;
    expect(() =>
      study.answer(ctx, "alice", "physics", {
        ...body,
        operationId: randomUUID(),
      }),
    ).toThrow(/日期/);
  });
  it("awards onboarding once only after both guide and passing a course", () => {
    f = fixture();
    const { ctx } = f;
    expect(study.grantOnboarding(ctx, "alice")).toBe(false);
    ctx.db.run(
      "INSERT INTO events VALUES(?,?,?,1,?)",
      "alice",
      "minutes_guide",
      "completed",
      "{}",
    );
    expect(study.grantOnboarding(ctx, "alice")).toBe(false);
    const p = study.paper(ctx, "alice", "programming");
    const result = study.answer(ctx, "alice", "programming", {
      operationId: randomUUID(),
      paperId: p.paperId,
      answers: answerKey(ctx, p),
    });
    expect(result.onboardingRewarded).toBe(true);
    expect(result.balance).toBe(1050);
    expect(study.grantOnboarding(ctx, "alice")).toBe(false);
    expect([
      courseGpa(0),
      courseGpa(60),
      courseGpa(80),
      courseGpa(100),
    ]).toEqual([null, 2, 3.3, 4]);
  });
});
