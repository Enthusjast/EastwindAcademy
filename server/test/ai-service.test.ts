import { afterEach, describe, expect, it } from "vitest";
import { randomUUID } from "node:crypto";
import { mkdirSync, existsSync, writeFileSync, rmSync } from "node:fs";
import { join } from "node:path";
import type { Minutes, Segment } from "@eastwind/shared";
import { fixture } from "./study-fixture.ts";
import * as ai from "../src/modules/ai/ai.service.ts";
import { claim } from "../src/jobs/claim.ts";
import {
  ruleSummary,
  validateMinutes,
  mergeSegments,
  confirmSegments,
} from "../src/modules/ai/ai.rules.ts";
let f: ReturnType<typeof fixture> | undefined;
afterEach(() => {
  f?.ctx.db.close();
  if (f) rmSync(f.folder, { recursive: true, force: true });
  f = undefined;
});
const manualText =
  "这是用户提供的课堂文字。合外力等于质量乘以加速度。请复核原始讲义。";
const signal = () => new AbortController().signal;
function create() {
  f = fixture();
  const job = ai.text(f.ctx, "alice", {
    operationId: randomUUID(),
    courseId: "calculus",
    transcriptText: manualText,
  });
  return { ctx: f.ctx, job };
}
describe("AI truthful modes, confirmation, isolation and recovery", () => {
  it("requires explicit transcript confirmation and preserves original text", async () => {
    const { ctx, job } = create();
    expect(job.source).toBe("manual");
    expect(job.status).toBe("awaiting_confirmation");
    expect(claim(ctx, "worker")).toBeUndefined();
    const original = job.segments[0]!;
    const confirmed = ai.confirm(ctx, "alice", job.jobId, {
      operationId: randomUUID(),
      segments: [
        {
          ...original,
          text: "修订后的课堂文字，合外力 F=ma。",
          originalText: "伪造原文",
        },
      ],
    });
    expect(confirmed.segments[0]!.originalText).toBe(manualText);
    expect(claim(ctx, "worker")!.id).toBe(job.jobId);
    await ai.processJob(ctx, job.jobId, signal());
    const done = ai.get(ctx, "alice", job.jobId);
    expect(done.status).toBe("succeeded");
    expect(done.source).toBe("rule");
    expect(done.minutes!.questions).toEqual([]);
    expect(done.provider).toContain("规则");
    expect(
      ctx.db.get<{ lease_owner: string | null }>(
        "SELECT lease_owner FROM jobs WHERE id=?",
        job.jobId,
      )!.lease_owner,
    ).toBeNull();
  });
  it("clearly labels sample courses and uses five sourced sample questions", async () => {
    f = fixture();
    const { ctx } = f;
    const job = ai.sample(ctx, "alice", {
      operationId: randomUUID(),
      courseId: "physics",
    });
    ai.confirm(ctx, "alice", job.jobId, {
      operationId: randomUUID(),
      segments: job.segments,
    });
    claim(ctx, "worker");
    await ai.processJob(ctx, job.jobId, signal());
    const done = ai.get(ctx, "alice", job.jobId);
    expect(done.source).toBe("sample");
    expect(done.provider).toContain("非录音识别");
    expect(done.minutes!.questions).toHaveLength(5);
    expect(() =>
      validateMinutes(done.minutes, done.segments, true),
    ).not.toThrow();
    expect(
      ctx.db.get(
        "SELECT 1 FROM events WHERE user_id=? AND event_id=?",
        "alice",
        "minutes_guide",
      ),
    ).toBeDefined();
  });
  it("enforces ownership on read, edits, report, cancel and delete", async () => {
    const { ctx, job } = create();
    expect(() => ai.get(ctx, "bob", job.jobId)).toThrow();
    expect(() =>
      ai.confirm(ctx, "bob", job.jobId, {
        operationId: randomUUID(),
        segments: job.segments,
      }),
    ).toThrow();
    expect(() => ai.cancel(ctx, "bob", job.jobId)).toThrow();
    await expect(ai.remove(ctx, "bob", job.jobId)).rejects.toThrow();
    expect(ai.list(ctx, "bob").jobs).toEqual([]);
  });
  it("can cancel an in-flight provider without late success or guide reward", async () => {
    const { ctx, job } = create();
    ai.confirm(ctx, "alice", job.jobId, {
      operationId: randomUUID(),
      segments: job.segments,
    });
    let resolve: (m: Minutes) => void = () => {};
    ctx.llm = {
      name: "fake service",
      available: true,
      generate: () =>
        new Promise<Minutes>((r) => {
          resolve = r;
        }),
    };
    claim(ctx, "worker");
    const promise = ai.processJob(ctx, job.jobId, signal());
    ai.cancel(ctx, "alice", job.jobId);
    resolve({
      ...ruleSummary("测试", job.segments),
      questions: Array.from({ length: 5 }, (_, i) => ({
        questionId: "q" + i,
        kind: "boolean",
        prompt: "该公式是否为课堂原文？",
        options: ["是", "否"],
        answer: 0,
        explanation: "课堂原文给出公式。",
        sources: ["manual_0"],
        version: 1,
        reviewed: true,
      })),
    });
    await promise;
    expect(ai.get(ctx, "alice", job.jobId).status).toBe("cancelled");
    expect(
      ctx.db.get("SELECT * FROM minutes WHERE job_id=?", job.jobId),
    ).toBeUndefined();
    expect(
      ctx.db.get("SELECT 1 FROM events WHERE user_id=?", "alice"),
    ).toBeUndefined();
    expect(
      ai.retry(ctx, "alice", job.jobId, { operationId: randomUUID() }).stage,
    ).toBe("generate");
  });
  it("forces model questions pending review", async () => {
    const { ctx, job } = create();
    ai.confirm(ctx, "alice", job.jobId, {
      operationId: randomUUID(),
      segments: job.segments,
    });
    ctx.llm = {
      name: "test-adapter",
      available: true,
      async generate() {
        return {
          ...ruleSummary("测试", job.segments),
          questions: Array.from({ length: 5 }, (_, i) => ({
            questionId: "q" + i,
            kind: "boolean" as const,
            prompt: "题" + i,
            options: ["是", "否"],
            answer: 0,
            explanation: "测试来源",
            sources: ["manual_0"],
            version: 1,
            reviewed: true,
          })),
        };
      },
    };
    claim(ctx, "worker");
    await ai.processJob(ctx, job.jobId, signal());
    expect(
      ai
        .get(ctx, "alice", job.jobId)
        .minutes!.questions.every((q) => q.reviewed === false),
    ).toBe(true);
  });
  it("never lets a stale generation overwrite a new claim", async () => {
    const { ctx, job } = create();
    ai.confirm(ctx, "alice", job.jobId, {
      operationId: randomUUID(),
      segments: job.segments,
    });
    let release: (m: Minutes) => void = () => {};
    ctx.llm = {
      name: "deferred-adapter",
      available: true,
      generate: () =>
        new Promise<Minutes>((r) => {
          release = r;
        }),
    };
    claim(ctx, "old-worker");
    const pending = ai.processJob(ctx, job.jobId, signal());
    ctx.db.run(
      "UPDATE jobs SET lease_owner='new-worker',attempt=attempt+1 WHERE id=?",
      job.jobId,
    );
    release({
      ...ruleSummary("测试", job.segments),
      questions: Array.from({ length: 5 }, (_, i) => ({
        questionId: "new" + i,
        kind: "boolean",
        prompt: "测试题" + i,
        options: ["是", "否"],
        answer: 0,
        explanation: "测试依据",
        sources: ["manual_0"],
        version: 1,
        reviewed: false,
      })),
    });
    await pending;
    const row = ctx.db.get<{
      status: string;
      lease_owner: string;
      error: string | null;
    }>("SELECT status,lease_owner,error FROM jobs WHERE id=?", job.jobId)!;
    expect(row).toEqual({
      status: "generating",
      lease_owner: "new-worker",
      error: null,
    });
    expect(
      ctx.db.get("SELECT * FROM minutes WHERE job_id=?", job.jobId),
    ).toBeUndefined();
  });
  it("allows one regeneration request and retains input provenance across model configuration", async () => {
    const { ctx, job } = create();
    ai.confirm(ctx, "alice", job.jobId, {
      operationId: randomUUID(),
      segments: job.segments,
    });
    claim(ctx, "worker");
    await ai.processJob(ctx, job.jobId, signal());
    expect(ai.get(ctx, "alice", job.jobId).source).toBe("rule");
    expect(
      ai.retry(ctx, "alice", job.jobId, { operationId: randomUUID() }).status,
    ).toBe("waiting");
    expect(() =>
      ai.retry(ctx, "alice", job.jobId, { operationId: randomUUID() }),
    ).toThrow(/只有/);
    ctx.llm = {
      name: "configured test adapter",
      available: true,
      async generate() {
        return {
          ...ruleSummary("重新生成", job.segments),
          questions: Array.from({ length: 5 }, (_, i) => ({
            questionId: "regen" + i,
            kind: "boolean" as const,
            prompt: "测试题" + i,
            options: ["是", "否"],
            answer: 0,
            explanation: "测试依据",
            sources: ["manual_0"],
            version: 1,
            reviewed: false,
          })),
        };
      },
    };
    claim(ctx, "worker");
    await ai.processJob(ctx, job.jobId, signal());
    const done = ai.get(ctx, "alice", job.jobId);
    expect(done.source).toBe("live");
    expect(done.inputSource).toBe("manual");
    expect(done.provider).toContain("手工转写");
    expect(
      ctx.db.get<{ version: number }>(
        "SELECT version FROM minutes WHERE job_id=?",
        job.jobId,
      )!.version,
    ).toBe(2);
  });
  it("edits sourced minutes and stores scoped error reports", async () => {
    f = fixture();
    const { ctx } = f;
    const job = ai.sample(ctx, "alice", {
      operationId: randomUUID(),
      courseId: "calculus",
    });
    ai.confirm(ctx, "alice", job.jobId, {
      operationId: randomUUID(),
      segments: job.segments,
    });
    claim(ctx, "worker");
    await ai.processJob(ctx, job.jobId, signal());
    const done = ai.get(ctx, "alice", job.jobId);
    const minutes = structuredClone(done.minutes!);
    minutes.title = "我的复习笔记";
    expect(ai.edit(ctx, "alice", job.jobId, { minutes }).minutes!.title).toBe(
      "我的复习笔记",
    );
    expect(
      ai.report(ctx, "alice", job.jobId, {
        questionId: minutes.questions[0]!.questionId,
        reason: "示例报告，待人工检查",
      }),
    ).toEqual({ ok: true });
    expect(ctx.db.get<{ n: number }>("SELECT COUNT(*) n FROM reports")!.n).toBe(
      1,
    );
    expect(() =>
      ai.report(ctx, "bob", job.jobId, {
        questionId: minutes.questions[0]!.questionId,
        reason: "跨用户",
      }),
    ).toThrow();
    expect(() =>
      ai.report(ctx, "alice", job.jobId, {
        questionId: "nonexistent",
        reason: "没有这道题",
      }),
    ).toThrow();
    minutes.keyPoints[0]!.sources = ["invented"];
    expect(() => ai.edit(ctx, "alice", job.jobId, { minutes })).toThrow(/片段/);
  });
  it("deletes derived audio and operation replay content, keeps other users data", async () => {
    const { ctx, job } = create();
    const operation = ctx.db.get<{ operation_id: string }>(
      "SELECT operation_id FROM operations WHERE user_id=?",
      "alice",
    )!;
    const dir = join(f!.folder, "audio", "alice", job.jobId);
    mkdirSync(join(dir, "source.wav.segments"), { recursive: true });
    writeFileSync(join(dir, "source.wav"), "private");
    writeFileSync(
      join(dir, "source.wav.segments", "segment_0000.wav"),
      "private",
    );
    ctx.db.run(
      "UPDATE jobs SET audio_path=? WHERE id=?",
      join(dir, "source.wav"),
      job.jobId,
    );
    const other = ai.text(ctx, "bob", {
      operationId: randomUUID(),
      courseId: "calculus",
      transcriptText: manualText,
    });
    await ai.remove(ctx, "alice", job.jobId);
    expect(existsSync(dir)).toBe(false);
    expect(
      JSON.parse(
        ctx.db.get<{ result_json: string }>(
          "SELECT result_json FROM operations WHERE user_id=?",
          "alice",
        )!.result_json,
      ),
    ).toEqual({ deleted: true, jobId: job.jobId });
    expect(() => ai.get(ctx, "alice", job.jobId)).toThrow();
    expect(() =>
      ai.text(ctx, "alice", {
        operationId: operation.operation_id,
        courseId: "calculus",
        transcriptText: manualText,
      }),
    ).toThrow(/删除/);
    expect(
      ctx.db.get("SELECT 1 FROM jobs WHERE user_id=?", "alice"),
    ).toBeUndefined();
    expect(ai.get(ctx, "bob", other.jobId).jobId).toBe(other.jobId);
  });
  it("validates source references, segment identity, uniqueness and de-duplication", () => {
    const s: Segment = {
      segmentId: "s0",
      start: 0,
      end: 2,
      text: "公式",
      originalText: "公式",
    };
    expect(() => confirmSegments([s], [{ ...s, segmentId: "s1" }])).toThrow();
    expect(() => confirmSegments([s], [{ ...s, start: 1 }])).toThrow();
    expect(() => mergeSegments([s, s])).toThrow();
    expect(
      mergeSegments([s, { ...s, segmentId: "s1", start: 2, end: 3 }]),
    ).toHaveLength(2);
    expect(
      mergeSegments([s, { ...s, segmentId: "overlap", start: 1, end: 3 }]),
    ).toHaveLength(1);
    expect(
      mergeSegments([s, { ...s, segmentId: "overlap", start: 1, end: 3 }])[0]!
        .end,
    ).toBe(3);
    const summary = ruleSummary("标题", [s]);
    summary.keyPoints[0]!.sources = ["missing"];
    expect(() => validateMinutes(summary, [s])).toThrow(/片段/);
  });
});
