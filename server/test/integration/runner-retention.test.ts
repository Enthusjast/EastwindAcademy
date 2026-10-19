import { expect, it, vi, afterEach } from "vitest";
import { randomUUID } from "node:crypto";
import { existsSync, mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { setImmediate as nextTurn } from "node:timers/promises";
import { fixture } from "../helpers.ts";
import { startRunner } from "../../src/jobs/runner.ts";
import { claim } from "../../src/jobs/claim.ts";
import * as ai from "../../src/modules/ai/ai.service.ts";

const io = vi.hoisted(() => ({ remove: vi.fn() }));
vi.mock("node:fs/promises", async (original) => ({
  ...(await original<typeof import("node:fs/promises")>()),
  rm: io.remove,
}));
const actual =
  await vi.importActual<typeof import("node:fs/promises")>("node:fs/promises");
io.remove.mockImplementation(actual.rm);
afterEach(() => {
  io.remove.mockReset().mockImplementation(actual.rm);
  vi.restoreAllMocks();
});
type Fixture = Awaited<ReturnType<typeof fixture>>;
function deferred() {
  let resolve!: () => void;
  const promise = new Promise<void>((done) => {
    resolve = done;
  });
  return { promise, resolve };
}
function recording(f: Fixture, userId: string, age = 8 * 86400000) {
  const job = ai.text(f.ctx, userId, {
    operationId: randomUUID(),
    courseId: "physics",
    transcriptText: "本地合成测试文字，不包含真实课堂资料。",
  });
  const path = join(f.directory, job.jobId, "private-classroom-name.wav");
  mkdirSync(join(f.directory, job.jobId));
  writeFileSync(path, "synthetic retention fixture, never sent to a decoder");
  mkdirSync(path + ".segments");
  writeFileSync(join(path + ".segments", "part.wav"), "synthetic part");
  f.db.run(
    "UPDATE jobs SET status='failed',audio_path=?,created_at=? WHERE id=?",
    path,
    f.ctx.clock.now() - age,
    job.jobId,
  );
  return { job, path };
}
function pathFor(f: Fixture, jobId: string) {
  return f.db.get<{ audio_path: string | null }>(
    "SELECT audio_path FROM jobs WHERE id=?",
    jobId,
  )!.audio_path;
}
const poll = { timeout: 5000, interval: 20 };

it("keeps a failed cleanup retryable, continues other files and preserves minutes", async () => {
  const f = await fixture();
  let stop: (() => Promise<void>) | undefined;
  try {
    const { userId } = await f.register();
    const broken = recording(f, userId);
    await actual.rm(broken.path);
    mkdirSync(broken.path); // A real cross-platform EISDIR, not a mocked error.
    const good = recording(f, userId);
    ai.retry(f.ctx, userId, good.job.jobId, {
      operationId: randomUUID(),
    });
    claim(f.ctx, "test-generation");
    await ai.processJob(f.ctx, good.job.jobId, new AbortController().signal);
    const minutes = ai.get(f.ctx, userId, good.job.jobId).minutes;
    expect(minutes).not.toBeNull();
    const fresh = recording(f, userId, ai.AUDIO_RETENTION_MS - 1);
    const warnings: { event: string; code: string }[] = [];
    stop = startRunner(f.ctx, (event, code) => warnings.push({ event, code }));
    await expect.poll(() => pathFor(f, good.job.jobId), poll).toBeNull();
    expect(pathFor(f, broken.job.jobId)).toBe(broken.path);
    expect(warnings).toContainEqual({
      event: "AUDIO_CLEANUP_FAILED",
      code: "ERR_FS_EISDIR",
    });
    expect(JSON.stringify(warnings)).not.toContain("private-classroom");
    expect(existsSync(good.path)).toBe(false);
    expect(existsSync(good.path + ".segments")).toBe(false);
    expect(existsSync(fresh.path)).toBe(true);
    expect(ai.get(f.ctx, userId, good.job.jobId).minutes).toEqual(minutes);
    expect((await f.app.inject("/healthz")).statusCode).toBe(200);
    // Repair the obstruction, then advance the injected retention clock.
    await actual.rm(broken.path, { recursive: true });
    writeFileSync(broken.path, "synthetic repaired file");
    f.advance(3600000);
    await expect.poll(() => pathFor(f, broken.job.jobId), poll).toBeNull();
    expect(existsSync(broken.path)).toBe(false);
    expect(existsSync(broken.path + ".segments")).toBe(false);
  } finally {
    await stop?.();
    await f.close();
  }
});

it("waits for an in-flight cleanup before stop permits the database to close", async () => {
  const f = await fixture();
  const entered = deferred(),
    release = deferred();
  let stop: (() => Promise<void>) | undefined;
  try {
    const { userId } = await f.register();
    const item = recording(f, userId);
    io.remove.mockImplementation(
      async (...args: Parameters<typeof actual.rm>) => {
        if (args[0] === item.path) {
          entered.resolve();
          await release.promise;
        }
        return actual.rm(...args);
      },
    );
    stop = startRunner(f.ctx);
    await entered.promise;
    let stopped = false;
    const closing = stop().then(() => {
      stopped = true;
    });
    await nextTurn();
    expect(stopped).toBe(false);
    release.resolve();
    await closing;
    expect(pathFor(f, item.job.jobId)).toBeNull();
    expect(existsSync(item.path + ".segments")).toBe(false);
    // Any write by an unfinished cleanup after this point would now fail.
    f.db.close();
    await nextTurn();
  } finally {
    release.resolve();
    await stop?.();
    if (f.db.raw.open) await f.close();
    else {
      await f.app.close();
      await actual.rm(f.directory, { recursive: true, force: true });
    }
  }
});

it("rejects an expired transcription retry while its file deletion is awaiting I/O", async () => {
  const f = await fixture();
  const entered = deferred(),
    release = deferred();
  let stop: (() => Promise<void>) | undefined;
  try {
    const { userId } = await f.register();
    const item = recording(f, userId, ai.AUDIO_RETENTION_MS);
    const fresh = recording(f, userId, ai.AUDIO_RETENTION_MS - 1);
    f.db.run(
      "UPDATE jobs SET stage='transcribe' WHERE id IN (?,?)",
      item.job.jobId,
      fresh.job.jobId,
    );
    io.remove.mockImplementation(
      async (...args: Parameters<typeof actual.rm>) => {
        if (args[0] === item.path) {
          entered.resolve();
          await release.promise;
        }
        return actual.rm(...args);
      },
    );
    stop = startRunner(f.ctx);
    await entered.promise;
    expect(() =>
      ai.retry(f.ctx, userId, item.job.jobId, {
        operationId: randomUUID(),
      }),
    ).toThrow(expect.objectContaining({ code: "AUDIO_EXPIRED" }));
    expect(ai.get(f.ctx, userId, item.job.jobId).status).toBe("failed");
    // A file just inside the same seven-day boundary remains retryable.
    expect(
      ai.retry(f.ctx, userId, fresh.job.jobId, {
        operationId: randomUUID(),
      }).status,
    ).toBe("waiting");
    release.resolve();
    await expect.poll(() => pathFor(f, item.job.jobId), poll).toBeNull();
  } finally {
    release.resolve();
    await stop?.();
    await f.close();
  }
});

it("retains cancelled worker files until the owning provider call has returned", async () => {
  const f = await fixture();
  const release = deferred();
  let stop: (() => Promise<void>) | undefined;
  try {
    const { userId } = await f.register();
    const item = recording(f, userId);
    const other = recording(f, userId);
    f.ctx.llm = {
      name: "local gated adapter",
      available: true,
      async generate() {
        ai.cancel(f.ctx, userId, item.job.jobId);
        await release.promise;
        throw new Error("synthetic cancelled provider");
      },
    };
    ai.retry(f.ctx, userId, item.job.jobId, {
      operationId: randomUUID(),
    });
    stop = startRunner(f.ctx);
    await expect.poll(() => pathFor(f, other.job.jobId), poll).toBeNull();
    expect(ai.get(f.ctx, userId, item.job.jobId).status).toBe("cancelled");
    expect(existsSync(item.path)).toBe(true);
    expect(existsSync(item.path + ".segments")).toBe(true);
    release.resolve();
    await nextTurn();
    f.advance(3600000);
    await expect.poll(() => pathFor(f, item.job.jobId), poll).toBeNull();
  } finally {
    release.resolve();
    await stop?.();
    await f.close();
  }
});

it("recovers the next tick after a database error and reports only a safe code", async () => {
  const f = await fixture();
  let stop: (() => Promise<void>) | undefined;
  try {
    const { userId } = await f.register();
    const item = recording(f, userId);
    const originalAll = f.db.all.bind(f.db);
    let cleanupCalls = 0;
    vi.spyOn(f.db, "all").mockImplementation((sql, ...args) => {
      if (
        sql.startsWith("SELECT id,audio_path FROM jobs") &&
        ++cleanupCalls === 1
      )
        throw Object.assign(new Error("private-classroom diagnostic"), {
          code: "SQLITE_BUSY",
        });
      return originalAll(sql, ...args);
    });
    const warnings: { event: string; code: string }[] = [];
    stop = startRunner(f.ctx, (event, code) => warnings.push({ event, code }));
    await expect.poll(() => pathFor(f, item.job.jobId), poll).toBeNull();
    expect(warnings).toEqual([
      { event: "JOB_RUNNER_TICK_FAILED", code: "SQLITE_BUSY" },
    ]);
    expect(JSON.stringify(warnings)).not.toContain("private-classroom");
  } finally {
    await stop?.();
    await f.close();
  }
});
