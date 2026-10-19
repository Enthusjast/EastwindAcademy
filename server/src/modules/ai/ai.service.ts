import { Transform } from "node:stream";
import { createHash, randomUUID } from "node:crypto";
import { mkdir, rm } from "node:fs/promises";
import { join, dirname, extname } from "node:path";
import { createWriteStream } from "node:fs";
import { pipeline } from "node:stream/promises";
import {
  operationId as operationIdSchema,
  id as idSchema,
} from "@eastwind/shared";
import type { Job, Segment, Minutes, Question } from "@eastwind/shared";
import type { FastifyRequest } from "fastify";
import type { Context } from "../../context.ts";
import { AppError, requireRow } from "../../db/client.ts";
import { probeAudio, transcodeAudio } from "../../providers/ffmpeg.ts";
import { ensureCourse, grantOnboarding } from "../../db/learning.ts";
import {
  confirmSegments,
  mergeSegments,
  normalizeSegments,
  ruleSummary,
  sampleMinutes,
  validateMinutes,
} from "./ai.rules.ts";
export const AUDIO_RETENTION_MS = 7 * 86400000;
interface JobRow {
  id: string;
  user_id: string;
  course_id: string;
  status: Job["status"];
  source: Job["source"];
  input_source: Job["inputSource"];
  provider: string;
  stage: Job["stage"];
  attempt: number;
  lease_owner: string | null;
  lease_expires_at: number | null;
  error: string | null;
  audio_path: string | null;
  segments_json: string;
  minutes_json: string | null;
  created_at: number;
  updated_at: number;
}
function ownJob(ctx: Context, userId: string, jobId: string): JobRow {
  return requireRow(
    ctx.db.get<JobRow>(
      "SELECT * FROM jobs WHERE id=? AND user_id=?",
      jobId,
      userId,
    ),
    "纪要任务不存在",
  );
}
function asJob(row: JobRow): Job {
  return {
    jobId: row.id,
    courseId: row.course_id,
    status: row.status,
    source: row.source,
    inputSource: row.input_source,
    provider: row.provider,
    stage: row.stage,
    attempt: row.attempt,
    error: row.error,
    segments: JSON.parse(row.segments_json) as Segment[],
    minutes: row.minutes_json
      ? (JSON.parse(row.minutes_json) as Minutes)
      : null,
    createdAt: row.created_at,
    audioAvailable: row.audio_path !== null,
  };
}
export function get(ctx: Context, userId: string, jobId: string): Job {
  return asJob(ownJob(ctx, userId, jobId));
}
export function list(ctx: Context, userId: string) {
  return {
    jobs: ctx.db
      .all<JobRow>(
        "SELECT * FROM jobs WHERE user_id=? ORDER BY created_at DESC,id DESC LIMIT 100",
        userId,
      )
      .map(asJob),
  };
}
function insertJob(
  ctx: Context,
  userId: string,
  courseId: string,
  source: Job["source"],
  provider: string,
  status: Job["status"],
  stage: Job["stage"],
  segments: Segment[],
  audioPath: string | null = null,
  jobId = randomUUID(),
): Job {
  ensureCourse(ctx, courseId);
  if (
    ctx.db.get<{ n: number }>(
      "SELECT COUNT(*) n FROM jobs WHERE user_id=? AND status IN ('waiting','uploading','transcribing','generating')",
      userId,
    )!.n >= 5
  )
    throw new AppError(
      "QUEUE_FULL",
      "已有5个活动任务，请等待或取消后继续",
      429,
    );
  ctx.db.run(
    "INSERT INTO jobs(id,user_id,course_id,status,source,provider,stage,audio_path,segments_json,created_at,updated_at,input_source) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)",
    jobId,
    userId,
    courseId,
    status,
    source,
    provider,
    stage,
    audioPath,
    JSON.stringify(segments),
    ctx.clock.now(),
    ctx.clock.now(),
    source === "rule" ? "manual" : source,
  );
  return get(ctx, userId, jobId);
}
export function text(
  ctx: Context,
  userId: string,
  body: { operationId: string; courseId: string; transcriptText: string },
) {
  return ctx.db.operation(
    userId,
    body.operationId,
    "ai.text",
    body,
    ctx.clock,
    () =>
      insertJob(
        ctx,
        userId,
        body.courseId,
        "manual",
        "用户手工文本，尚未调用模型",
        "awaiting_confirmation",
        "generate",
        [
          {
            segmentId: "manual_0",
            start: 0,
            end: 0,
            text: body.transcriptText,
            originalText: body.transcriptText,
          },
        ],
      ),
  );
}
function sampleQuestions(ctx: Context, courseId: string): Question[] {
  return ctx.db
    .all<{
      data_json: string;
    }>(
      "SELECT data_json FROM questions WHERE course_id=? AND reviewed=1 ORDER BY id LIMIT 5",
      courseId,
    )
    .map((row) => JSON.parse(row.data_json) as Question);
}
export function sample(
  ctx: Context,
  userId: string,
  body: { operationId: string; courseId: string },
) {
  return ctx.db.operation(
    userId,
    body.operationId,
    "ai.sample",
    body,
    ctx.clock,
    () => {
      ensureCourse(ctx, body.courseId);
      const questions = sampleQuestions(ctx, body.courseId);
      if (questions.length !== 5)
        throw new AppError("SAMPLE_MISSING", "示例题库尚未载入", 503);
      const segments = questions.map((q, i) => ({
        segmentId: `sample_s${i}`,
        start: i * 20,
        end: (i + 1) * 20,
        text: q.explanation,
        originalText: q.explanation,
      }));
      return insertJob(
        ctx,
        userId,
        body.courseId,
        "sample",
        "内置示例（非录音识别）",
        "awaiting_confirmation",
        "generate",
        segments,
      );
    },
  );
}
export async function upload(
  ctx: Context,
  userId: string,
  request: FastifyRequest,
): Promise<Job> {
  const jobId = randomUUID(),
    folder = join(ctx.env.DATA_DIR, "audio", userId, jobId);
  await mkdir(folder, { recursive: true });
  let audioPath: string | null = null;
  let courseId = "",
    operationId = "",
    fileCount = 0;
  const digest = createHash("sha256");
  try {
    for await (const part of request.parts({
      limits: { fileSize: 100 * 1024 * 1024, files: 1, fields: 2, parts: 3 },
    })) {
      if (part.type === "file") {
        fileCount++;
        if (part.fieldname !== "audio")
          throw new AppError("INVALID_UPLOAD", "文件字段须为 audio", 422);
        const extension = extname(part.filename).toLowerCase();
        if (
          ![".wav", ".mp3", ".m4a", ".mp4", ".flac", ".ogg", ".webm"].includes(
            extension,
          )
        )
          throw new AppError("UNSUPPORTED_AUDIO", "不支持的音频扩展名", 422);
        audioPath = join(folder, "source" + extension);
        await pipeline(
          part.file,
          new Transform({
            transform(chunk: Buffer, encoding, callback) {
              digest.update(chunk);
              callback(null, chunk);
            },
          }),
          createWriteStream(audioPath, { flags: "wx", mode: 0o600 }),
        );
        if (part.file.truncated)
          throw new AppError("AUDIO_TOO_LARGE", "音频不能超过100 MB", 413);
      } else if (part.fieldname === "courseId") courseId = String(part.value);
      else if (part.fieldname === "operationId")
        operationId = String(part.value);
      else throw new AppError("INVALID_UPLOAD", "不支持的上传字段", 422);
    }
    idSchema.parse(courseId);
    operationIdSchema.parse(operationId);
    ensureCourse(ctx, courseId);
    if (fileCount !== 1 || !audioPath)
      throw new AppError("MISSING_AUDIO", "请提交一个音频文件", 422);
    await probeAudio(ctx.env, audioPath);
    const job = ctx.db.operation(
      userId,
      operationId,
      "ai.upload",
      { courseId, audioHash: digest.digest("hex") },
      ctx.clock,
      () =>
        insertJob(
          ctx,
          userId,
          courseId,
          "live",
          ctx.asr.name,
          "waiting",
          "transcribe",
          [],
          audioPath,
          jobId,
        ),
    );
    if (job.jobId !== jobId) await rm(folder, { recursive: true, force: true });
    return job;
  } catch (e) {
    await rm(folder, { recursive: true, force: true });
    throw e;
  }
}
export function confirm(
  ctx: Context,
  userId: string,
  jobId: string,
  body: { operationId: string; segments: Segment[] },
) {
  return ctx.db.operation(
    userId,
    body.operationId,
    "ai.confirm",
    { jobId, ...body },
    ctx.clock,
    () => {
      const row = ownJob(ctx, userId, jobId);
      if (row.status !== "awaiting_confirmation")
        throw new AppError("JOB_STATE", "只有待确认的转写可提交", 409);
      const segments = confirmSegments(
        JSON.parse(row.segments_json),
        body.segments,
      );
      if (!segments.length)
        throw new AppError("EMPTY_TRANSCRIPT", "至少保留一段非空转写", 422);
      ctx.db.run(
        "UPDATE jobs SET segments_json=?,status='waiting',stage='generate',error=NULL,updated_at=? WHERE id=?",
        JSON.stringify(segments),
        ctx.clock.now(),
        jobId,
      );
      for (const s of segments)
        ctx.db.run(
          "INSERT INTO transcripts VALUES(?,?,?,?,?,?) ON CONFLICT(job_id,segment_id) DO UPDATE SET revised_text=excluded.revised_text",
          jobId,
          s.segmentId,
          s.start,
          s.end,
          s.originalText,
          s.text,
        );
      return get(ctx, userId, jobId);
    },
  );
}
export function retry(
  ctx: Context,
  userId: string,
  jobId: string,
  body: { operationId: string },
) {
  return ctx.db.operation(
    userId,
    body.operationId,
    "ai.retry",
    { jobId, ...body },
    ctx.clock,
    () => {
      const row = ownJob(ctx, userId, jobId);
      if (!["failed", "cancelled", "succeeded"].includes(row.status))
        throw new AppError(
          "JOB_STATE",
          "只有失败、已取消或已完成的任务可重试生成",
          409,
        );
      if (
        row.stage === "transcribe" &&
        (!row.audio_path ||
          row.created_at <= ctx.clock.now() - AUDIO_RETENTION_MS)
      )
        throw new AppError("AUDIO_EXPIRED", "音频已清除，请重新上传", 409);
      ctx.db.run(
        "UPDATE jobs SET status='waiting',lease_owner=NULL,lease_expires_at=NULL,error=NULL,updated_at=? WHERE id=?",
        ctx.clock.now(),
        jobId,
      );
      return get(ctx, userId, jobId);
    },
  );
}
export function cancel(ctx: Context, userId: string, jobId: string) {
  const row = ownJob(ctx, userId, jobId);
  if (row.status === "succeeded")
    throw new AppError("JOB_STATE", "已完成任务可直接删除", 409);
  ctx.db.run(
    "UPDATE jobs SET status='cancelled',lease_owner=NULL,lease_expires_at=NULL,error=NULL,updated_at=? WHERE id=?",
    ctx.clock.now(),
    jobId,
  );
  return get(ctx, userId, jobId);
}
export async function remove(ctx: Context, userId: string, jobId: string) {
  const row = ownJob(ctx, userId, jobId);
  ctx.db.run(
    "UPDATE jobs SET status='cancelled',lease_owner=NULL,lease_expires_at=NULL,updated_at=? WHERE id=?",
    ctx.clock.now(),
    jobId,
  );
  if (row.audio_path)
    await rm(dirname(row.audio_path), {
      recursive: true,
      force: true,
      maxRetries: 10,
      retryDelay: 100,
    });
  ctx.db.transaction(() => {
    ctx.db.run(
      "UPDATE operations SET result_json=? WHERE user_id=? AND kind LIKE ? AND json_extract(result_json,?)=?",
      JSON.stringify({ deleted: true, jobId }),
      userId,
      "ai.%",
      "$.jobId",
      jobId,
    );
    ctx.db.run("DELETE FROM jobs WHERE id=? AND user_id=?", jobId, userId);
  });
  return { ok: true };
}
export function edit(
  ctx: Context,
  userId: string,
  jobId: string,
  body: { minutes: Minutes },
) {
  return ctx.db.transaction(() => {
    const row = ownJob(ctx, userId, jobId);
    if (row.status !== "succeeded")
      throw new AppError("JOB_STATE", "仅已完成的纪要可以编辑", 409);
    const minutes = validateMinutes(
      body.minutes,
      JSON.parse(row.segments_json),
    );
    for (const q of minutes.questions) q.reviewed = false;
    ctx.db.run(
      "UPDATE minutes SET version=version+1,data_json=? WHERE job_id=?",
      JSON.stringify(minutes),
      jobId,
    );
    ctx.db.run(
      "UPDATE jobs SET minutes_json=?,provider=?,updated_at=? WHERE id=?",
      JSON.stringify(minutes),
      row.provider + " · 用户修订",
      ctx.clock.now(),
      jobId,
    );
    return get(ctx, userId, jobId);
  });
}
export function report(
  ctx: Context,
  userId: string,
  jobId: string,
  body: { questionId: string; reason: string },
) {
  const row = ownJob(ctx, userId, jobId);
  const minutes = row.minutes_json
    ? (JSON.parse(row.minutes_json) as Minutes)
    : null;
  if (!minutes?.questions.some((q) => q.questionId === body.questionId))
    throw new AppError("QUESTION_MISSING", "该纪要不存在此题目", 404);
  ctx.db.run(
    "INSERT INTO reports VALUES(?,?,?,?,?,?)",
    randomUUID(),
    userId,
    jobId,
    body.questionId,
    body.reason,
    ctx.clock.now(),
  );
  return { ok: true };
}
function claimed(ctx: Context, initial: JobRow, signal: AbortSignal): JobRow {
  if (signal.aborted) throw new AppError("JOB_CANCELLED", "任务已暂停", 409);
  const row = requireRow(
    ctx.db.get<JobRow>("SELECT * FROM jobs WHERE id=?", initial.id),
  );
  if (
    !initial.lease_owner ||
    row.lease_owner !== initial.lease_owner ||
    row.attempt !== initial.attempt ||
    !row.lease_expires_at ||
    row.lease_expires_at <= ctx.clock.now() ||
    !["transcribing", "generating"].includes(row.status)
  )
    throw new AppError("LEASE_LOST", "任务租约已失效", 409);
  return row;
}
export async function processJob(
  ctx: Context,
  jobId: string,
  signal: AbortSignal,
): Promise<void> {
  const initial = requireRow(
    ctx.db.get<JobRow>("SELECT * FROM jobs WHERE id=?", jobId),
  );
  try {
    const row = claimed(ctx, initial, signal);
    if (row.stage === "transcribe") {
      if (!ctx.asr.available)
        throw new AppError(
          "ASR_NOT_CONFIGURED",
          "语音服务待配置；可改用手工转写或示例课程",
          503,
        );
      if (!row.audio_path)
        throw new AppError("AUDIO_EXPIRED", "录音已过期，请重新上传", 409);
      const audio = await probeAudio(ctx.env, row.audio_path, signal);
      claimed(ctx, initial, signal);
      const parts = await transcodeAudio(
        ctx.env,
        row.audio_path,
        row.audio_path + ".segments",
        signal,
      );
      if (!parts.length)
        throw new AppError("EMPTY_AUDIO", "音频解码后没有片段", 422);
      const results: Segment[] = [];
      for (const part of parts) {
        claimed(ctx, initial, signal);
        const segments = await ctx.asr.transcribe(
          part.path,
          part.offset,
          signal,
          part.duration,
        );
        results.push(
          ...segments.map((s) => ({
            ...s,
            end: Math.min(s.end, audio.duration),
          })),
        );
      }
      const segments = mergeSegments(results);
      if (!segments.length)
        throw new AppError("EMPTY_TRANSCRIPT", "语音服务未识别到文字", 422);
      ctx.db.transaction(() => {
        claimed(ctx, initial, signal);
        for (const s of segments)
          ctx.db.run(
            "INSERT OR REPLACE INTO transcripts VALUES(?,?,?,?,?,?)",
            jobId,
            s.segmentId,
            s.start,
            s.end,
            s.originalText,
            s.text,
          );
        ctx.db.run(
          "UPDATE jobs SET status='awaiting_confirmation',stage='generate',segments_json=?,lease_owner=NULL,lease_expires_at=NULL,error=NULL,updated_at=? WHERE id=?",
          JSON.stringify(segments),
          ctx.clock.now(),
          jobId,
        );
      });
    } else {
      const segments = normalizeSegments(JSON.parse(row.segments_json));
      const course = ensureCourse(ctx, row.course_id);
      let minutes: Minutes;
      let source = row.source;
      let provider = row.provider;
      if (row.input_source === "sample") {
        minutes = sampleMinutes(
          course.name,
          segments,
          sampleQuestions(ctx, row.course_id),
        );
        provider = "内置示例（非录音识别）";
      } else if (ctx.llm.available) {
        minutes = validateMinutes(
          await ctx.llm.generate(course.name, segments, signal),
          segments,
          true,
        );
        for (const q of minutes.questions) q.reviewed = false;
        source = "live";
        provider =
          ctx.llm.name +
          (row.input_source === "manual"
            ? " · 手工转写"
            : " · 用户确认语音转写");
      } else {
        minutes = ruleSummary(course.name, segments);
        source = "rule";
        provider =
          "规则摘录 · " +
          (row.input_source === "manual" ? "手工文本" : "用户确认语音转写") +
          "（未配置文本模型）";
      }
      validateMinutes(minutes, segments);
      ctx.db.transaction(() => {
        claimed(ctx, initial, signal);
        ctx.db.run(
          "INSERT INTO minutes(job_id,data_json) VALUES(?,?) ON CONFLICT(job_id) DO UPDATE SET version=version+1,data_json=excluded.data_json",
          jobId,
          JSON.stringify(minutes),
        );
        ctx.db.run(
          "UPDATE jobs SET status='succeeded',source=?,provider=?,minutes_json=?,lease_owner=NULL,lease_expires_at=NULL,error=NULL,updated_at=? WHERE id=?",
          source,
          provider,
          JSON.stringify(minutes),
          ctx.clock.now(),
          jobId,
        );
        ctx.db.run(
          "INSERT INTO events VALUES(?,?,'completed',1,'{}') ON CONFLICT(user_id,event_id) DO UPDATE SET status='completed',step=1",
          row.user_id,
          "minutes_guide",
        );
        grantOnboarding(ctx, row.user_id);
      });
    }
  } catch (e) {
    const message =
      e instanceof AppError
        ? e.message
        : "任务执行失败，请检查服务配置或稍后重试";
    ctx.db.run(
      "UPDATE jobs SET status='failed',error=?,lease_owner=NULL,lease_expires_at=NULL,updated_at=? WHERE id=? AND lease_owner=? AND status IN ('transcribing','generating')",
      message,
      ctx.clock.now(),
      jobId,
      initial.lease_owner,
    );
  }
}
