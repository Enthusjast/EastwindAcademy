import { readFileSync } from "node:fs";
import { randomUUID } from "node:crypto";
import { questionSchema } from "@eastwind/shared";
import type { Question } from "@eastwind/shared";
import type { Context } from "../../context.ts";
import { AppError, requireRow } from "../../db/client.ts";
import { ensureCourse, grantOnboarding } from "../../db/learning.ts";
export { ensureCourse, grantOnboarding } from "../../db/learning.ts";
import { grantXp } from "../../db/rewards.ts";
import { beijingDay } from "../../providers/clock.ts";
import {
  courseGpa,
  scoreAnswers,
  selectQuestions,
  withoutAnswers,
} from "./study.rules.ts";
interface Paper {
  id: string;
  user_id: string;
  course_id: string;
  day: string;
  question_ids_json: string;
  questions_json: string | null;
  best_score: number;
  rewarded: number;
}
export function seedQuestions(ctx: Context) {
  const content = JSON.parse(
    readFileSync(
      new URL("../../../../content/questions.json", import.meta.url),
      "utf8",
    ),
  ) as { questions: (Question & { courseId: string })[] };
  ctx.db.transaction(() => {
    for (const q of content.questions) {
      questionSchema.parse(q);
      if (!ctx.content.courses.some((c) => c.courseId === q.courseId))
        throw new Error("Unknown question course");
      ctx.db.run(
        "INSERT INTO questions VALUES(?,?,?,?) ON CONFLICT(id) DO UPDATE SET course_id=excluded.course_id,data_json=excluded.data_json,reviewed=excluded.reviewed",
        q.questionId,
        q.courseId,
        JSON.stringify(q),
        q.reviewed ? 1 : 0,
      );
    }
  });
}
function questionsFor(ctx: Context, p: Paper): Question[] {
  const questions: unknown = p.questions_json
    ? JSON.parse(p.questions_json)
    : null;
  const checked = questionSchema.array().length(5).safeParse(questions);
  const ids = JSON.parse(p.question_ids_json) as string[];
  if (
    !checked.success ||
    checked.data.some((question, index) => question.questionId !== ids[index])
  )
    throw new AppError(
      "PAPER_SNAPSHOT_INVALID",
      "试卷版本记录不可用，请联系服务管理员。",
      409,
    );
  return questions as Question[];
}
function currentQuestions(ctx: Context, ids: string[]): Question[] {
  return ids.map(
    (id) =>
      JSON.parse(
        requireRow(
          ctx.db.get<{ data_json: string }>(
            "SELECT data_json FROM questions WHERE id=?",
            id,
          ),
        ).data_json,
      ) as Question,
  );
}
export function courses(ctx: Context, userId: string) {
  const date = beijingDay(ctx.clock.now());
  return {
    date,
    courses: ctx.content.courses.map((c) => {
      const p = ctx.db.get<Paper>(
        "SELECT * FROM papers WHERE user_id=? AND course_id=? AND day=?",
        userId,
        c.courseId,
        date,
      );
      return {
        ...c,
        source: "sample" as const,
        todayCompleted: (p?.best_score ?? 0) >= 60,
        bestScore: p?.best_score ?? 0,
        gpa: courseGpa(p?.best_score ?? 0),
        minutesReady: !!ctx.db.get(
          "SELECT 1 FROM jobs WHERE user_id=? AND course_id=? AND status=?",
          userId,
          c.courseId,
          "succeeded",
        ),
      };
    }),
  };
}
export function paper(ctx: Context, userId: string, courseId: string) {
  ensureCourse(ctx, courseId);
  const date = beijingDay(ctx.clock.now());
  return ctx.db.transaction(() => {
    let p = ctx.db.get<Paper>(
      "SELECT * FROM papers WHERE user_id=? AND course_id=? AND day=?",
      userId,
      courseId,
      date,
    );
    if (!p) {
      const options = ctx.db.all<{ id: string; lastDay: string | null }>(
        "SELECT q.id,u.last_day lastDay FROM questions q LEFT JOIN question_usage u ON u.question_id=q.id AND u.user_id=? WHERE q.course_id=? AND q.reviewed=1",
        userId,
        courseId,
      );
      const ids = selectQuestions(options, date, ctx.rng);
      p = {
        id: randomUUID(),
        user_id: userId,
        course_id: courseId,
        day: date,
        question_ids_json: JSON.stringify(ids),
        questions_json: JSON.stringify(currentQuestions(ctx, ids)),
        best_score: 0,
        rewarded: 0,
      };
      ctx.db.run(
        "INSERT INTO papers(id,user_id,course_id,day,question_ids_json,best_score,rewarded,questions_json) VALUES(?,?,?,?,?,?,?,?)",
        p.id,
        userId,
        courseId,
        date,
        p.question_ids_json,
        0,
        0,
        p.questions_json,
      );
      for (const id of ids)
        ctx.db.run(
          "INSERT INTO question_usage VALUES(?,?,?) ON CONFLICT(user_id,question_id) DO UPDATE SET last_day=excluded.last_day",
          userId,
          id,
          date,
        );
    }
    return {
      paperId: p.id,
      date,
      courseId,
      questions: questionsFor(ctx, p).map(withoutAnswers),
    };
  });
}
export function answer(
  ctx: Context,
  userId: string,
  courseId: string,
  body: { operationId: string; paperId: string; answers: number[] },
) {
  const course = ensureCourse(ctx, courseId);
  return ctx.db.operation(
    userId,
    body.operationId,
    "study.answer",
    { courseId, ...body },
    ctx.clock,
    () => {
      const p = requireRow(
        ctx.db.get<Paper>(
          "SELECT * FROM papers WHERE id=? AND user_id=? AND course_id=?",
          body.paperId,
          userId,
          courseId,
        ),
      );
      if (p.day !== beijingDay(ctx.clock.now()))
        throw new AppError(
          "PAPER_EXPIRED",
          "试卷日期已过，请领取今日试卷",
          409,
        );
      const building = ctx.content.places.find(
        (place) => place.placeId === course.buildingId,
      );
      const prerequisite = ctx.content.events.find(
        (event) =>
          event.eventId === building?.eventId && event.kind === "experiment",
      );
      if (
        prerequisite &&
        !ctx.db.get(
          "SELECT 1 FROM experiments WHERE user_id=? AND event_id=?",
          userId,
          prerequisite.eventId,
        )
      )
        throw new AppError(
          "EXPERIMENT_REQUIRED",
          "请先完成课程建筑关联的实验：" + prerequisite.title,
          409,
        );
      const questions = questionsFor(ctx, p);
      const score = scoreAnswers(questions, body.answers);
      ctx.db.run(
        "INSERT INTO answers VALUES(?,?,?,?,?,?)",
        randomUUID(),
        userId,
        p.id,
        JSON.stringify(body.answers),
        score,
        ctx.clock.now(),
      );
      questions.forEach((q, i) => {
        if (q.answer !== body.answers[i])
          ctx.db.run(
            "INSERT INTO mistakes(user_id,question_id,created_at,course_id,question_json) VALUES(?,?,?,?,?) ON CONFLICT(user_id,question_id) DO UPDATE SET created_at=excluded.created_at,course_id=excluded.course_id,question_json=excluded.question_json",
            userId,
            q.questionId,
            ctx.clock.now(),
            courseId,
            JSON.stringify(q),
          );
      });
      let rewarded = false;
      const rewardedToday = ctx.db.get<{ n: number }>(
        "SELECT COUNT(*) n FROM papers WHERE user_id=? AND day=? AND rewarded=1",
        userId,
        p.day,
      )!.n;
      if (
        score >= 60 &&
        !p.rewarded &&
        rewardedToday < ctx.content.rules.rewards.courseDailyLimit
      ) {
        rewarded = ctx.db.credit(
          userId,
          ctx.content.rules.rewards.courseStones,
          `${courseId} 每日首次通过`,
          `study:${userId}:${p.day}:${courseId}`,
          ctx.clock,
        );
        if (rewarded) {
          const save = requireRow(
            ctx.db.get<{ team_json: string }>(
              "SELECT team_json FROM saves WHERE user_id=?",
              userId,
            ),
          );
          grantXp(
            ctx,
            userId,
            JSON.parse(save.team_json),
            ctx.content.rules.rewards.courseXp,
          );
        }
        if (rewarded)
          ctx.db.run("UPDATE papers SET rewarded=1 WHERE id=?", p.id);
      }
      ctx.db.run(
        "UPDATE papers SET best_score=MAX(best_score,?) WHERE id=?",
        score,
        p.id,
      );
      const onboardingRewarded = grantOnboarding(ctx, userId);
      const balance = requireRow(
        ctx.db.get<{ balance: number }>(
          "SELECT balance FROM saves WHERE user_id=?",
          userId,
        ),
      ).balance;
      return {
        score,
        gpa: courseGpa(score),
        rewarded,
        onboardingRewarded,
        balance,
        questions,
      };
    },
  );
}
export function mistakes(ctx: Context, userId: string, courseId: string) {
  ensureCourse(ctx, courseId);
  return {
    questions: ctx.db
      .all<{
        question_json: string;
      }>(
        "SELECT question_json FROM mistakes WHERE user_id=? AND course_id=? ORDER BY created_at DESC,question_id",
        userId,
        courseId,
      )
      .map((q) => JSON.parse(q.question_json) as Question),
  };
}
