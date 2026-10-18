import { afterEach, expect, it } from "vitest";
import { randomUUID } from "node:crypto";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import Database from "better-sqlite3";
import { DB } from "../../src/db/client.ts";
import { fixture } from "../study-fixture.ts";
import * as study from "../../src/modules/study/study.service.ts";
let f: ReturnType<typeof fixture> | undefined;
afterEach(() => {
  f?.ctx.db.close();
  if (f) rmSync(f.folder, { recursive: true, force: true });
  f = undefined;
});
it("keeps an issued paper and historical mistakes at their original question version across content edits", () => {
  f = fixture();
  const { ctx } = f;
  const paper = study.paper(ctx, "alice", "calculus");
  const original = paper.questions.map((question) =>
    JSON.parse(
      ctx.db.get<{ data_json: string }>(
        "SELECT data_json FROM questions WHERE id=?",
        question.questionId,
      )!.data_json,
    ),
  );
  for (const row of ctx.db.all<{ id: string; data_json: string }>(
    "SELECT id,data_json FROM questions WHERE course_id=?",
    "calculus",
  )) {
    const question = JSON.parse(row.data_json);
    question.version = 2;
    question.prompt = "新版题目：" + question.prompt;
    question.answer = (question.answer + 1) % question.options.length;
    question.explanation = "新版内容解析。";
    ctx.db.run(
      "UPDATE questions SET data_json=? WHERE id=?",
      JSON.stringify(question),
      row.id,
    );
  }
  expect(study.paper(ctx, "alice", "calculus")).toEqual(paper);
  const wrong = study.answer(ctx, "alice", "calculus", {
    operationId: randomUUID(),
    paperId: paper.paperId,
    answers: original.map((q) => (q.answer + 1) % q.options.length),
  });
  expect(wrong).toMatchObject({ score: 0, rewarded: false });
  expect(study.mistakes(ctx, "alice", "calculus").questions).toEqual(
    expect.arrayContaining(original),
  );
  expect(study.mistakes(ctx, "alice", "calculus").questions).toHaveLength(5);
  const correct = study.answer(ctx, "alice", "calculus", {
    operationId: randomUUID(),
    paperId: paper.paperId,
    answers: original.map((q) => q.answer),
  });
  expect(correct).toMatchObject({ score: 100, rewarded: true, balance: 50 });
  expect(correct.questions).toEqual(original);
  const newPaper = study.paper(ctx, "bob", "calculus");
  expect(
    newPaper.questions.every(
      (q) => q.version === 2 && q.prompt.startsWith("新版题目："),
    ),
  ).toBe(true);
  f.time.value += 86400000;
  expect(
    study
      .paper(ctx, "alice", "calculus")
      .questions.every((q) => q.version === 2),
  ).toBe(true);
  expect(study.mistakes(ctx, "alice", "calculus").questions).toEqual(
    expect.arrayContaining(original),
  );
});

it("upgrades a real version-2 database by freezing its last-known questions before new content is seeded", () => {
  const directory = mkdtempSync(join(tmpdir(), "eastwind-paper-upgrade-"));
  const path = join(directory, "legacy.sqlite");
  let migrated: DB | undefined;
  try {
    const old = new Database(path);
    old.exec(
      "CREATE TABLE migrations(version INTEGER PRIMARY KEY,name TEXT NOT NULL)",
    );
    for (const name of ["001_initial.sql", "002_job_provenance.sql"]) {
      old.exec(
        readFileSync(
          new URL("../../src/db/migrations/" + name, import.meta.url),
          "utf8",
        ),
      );
      old
        .prepare("INSERT INTO migrations VALUES(?,?)")
        .run(Number(name.split("_")[0]), name);
    }
    old
      .prepare("INSERT INTO users VALUES(?,?,?,?)")
      .run("legacy-user", "legacy-user", "fixture-hash", 1);
    old
      .prepare("INSERT INTO saves(user_id,balance,team_json) VALUES(?,?,?)")
      .run("legacy-user", 777, "[]");
    old.prepare("INSERT INTO courses VALUES(?,?)").run("calculus", "{}");
    const questions = Array.from({ length: 5 }, (_, i) => ({
      questionId: "legacy_q" + i,
      kind: "single",
      prompt: "原有题目" + i,
      options: ["甲", "乙"],
      answer: i % 2,
      explanation: "原有依据",
      sources: ["legacy_source"],
      version: 1,
      reviewed: true,
    }));
    for (const q of questions)
      old
        .prepare("INSERT INTO questions VALUES(?,?,?,1)")
        .run(q.questionId, "calculus", JSON.stringify(q));
    const ids = [4, 1, 0, 3, 2].map((index) => questions[index]!.questionId);
    old
      .prepare("INSERT INTO papers VALUES(?,?,?,?,?,?,?)")
      .run(
        "legacy-paper",
        "legacy-user",
        "calculus",
        "2026-10-18",
        JSON.stringify(ids),
        80,
        1,
      );
    old
      .prepare("INSERT INTO mistakes VALUES(?,?,?)")
      .run("legacy-user", "legacy_q4", 123);
    old.close();
    migrated = new DB(path);
    expect(migrated.migrationVersion).toBe(3);
    const row = migrated.get<{
      questions_json: string;
      best_score: number;
      rewarded: number;
    }>("SELECT * FROM papers WHERE id=?", "legacy-paper")!;
    expect(JSON.parse(row.questions_json)).toEqual(
      ids.map((id) => questions.find((q) => q.questionId === id)),
    );
    expect(row).toMatchObject({ best_score: 80, rewarded: 1 });
    const mistake = migrated.get<{ course_id: string; question_json: string }>(
      "SELECT * FROM mistakes WHERE user_id=?",
      "legacy-user",
    )!;
    expect(mistake.course_id).toBe("calculus");
    expect(JSON.parse(mistake.question_json)).toEqual(questions[4]);
    migrated.run(
      "UPDATE questions SET data_json=? WHERE id=?",
      JSON.stringify({ ...questions[4], prompt: "更新后题目", version: 2 }),
      "legacy_q4",
    );
    expect(
      migrated.get(
        "SELECT questions_json FROM papers WHERE id=?",
        "legacy-paper",
      ),
    ).toEqual({ questions_json: row.questions_json });
    expect(
      migrated.get("SELECT balance FROM saves WHERE user_id=?", "legacy-user"),
    ).toEqual({ balance: 777 });
  } finally {
    migrated?.close();
    rmSync(directory, { recursive: true, force: true });
  }
});
