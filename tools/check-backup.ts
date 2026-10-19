import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { createHash, randomUUID } from "node:crypto";
import { createRequire } from "node:module";
import { createServer } from "node:net";
import { copyFile, mkdtemp, readFile, rm, stat } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { endpoints, errorSchema, VERSION, z } from "@eastwind/shared";
import type { EndpointId, Job, Question } from "@eastwind/shared";
import type { DB } from "../server/src/db/client.ts";

// All writes are performed by the emitted server or its actual backup command.
// The verifier's native SQLite connection is read-only, including WAL inspection.
const runtime = resolve(process.argv[2] ?? ".");
const load = createRequire(join(runtime, "server/package.json"));
const SQLite = load("better-sqlite3") as new (
  path: string,
  options: { readonly: boolean; fileMustExist: boolean },
) => DB["raw"];
const directory = await mkdtemp(join(tmpdir(), "eastwind-backup-check-"));
const source = join(directory, "源数据.sqlite");
const snapshot = join(directory, "快照.sqlite");
const restored = join(directory, "恢复数据.sqlite");
const environment = {
  ...process.env,
  NODE_ENV: "production",
  HOST: "127.0.0.1",
  PORT: "8787",
  LOG_LEVEL: "silent",
  ADMIN_TOKEN: randomUUID() + randomUUID(),
  ASR_URL: "",
  ASR_KEY: "",
  LLM_URL: "",
  LLM_KEY: "",
};
type Running = Awaited<ReturnType<typeof start>>;
type Options = {
  body?: unknown;
  params?: Record<string, string>;
  token?: string;
};
type Response<K extends EndpointId> = z.infer<
  (typeof endpoints)[K]["response"]
>;

async function freePort() {
  const probe = createServer();
  await new Promise<void>((accept, reject) => {
    probe.once("error", reject);
    probe.listen(0, "127.0.0.1", accept);
  });
  const address = probe.address();
  assert(address && typeof address !== "string");
  await new Promise<void>((accept, reject) =>
    probe.close((error) => (error ? reject(error) : accept())),
  );
  return address.port;
}

async function start(database: string, data: string) {
  const port = await freePort();
  const child = spawn(process.execPath, ["server/dist/server.js"], {
    cwd: runtime,
    env: {
      ...environment,
      PORT: String(port),
      DATA_DIR: data,
      DATABASE_PATH: database,
    },
    stdio: ["ignore", "pipe", "pipe"],
  });
  let error: Error | undefined;
  let output = "";
  const append = (value: Buffer) => {
    output = (output + value.toString()).slice(-4000);
  };
  child.stdout.on("data", append);
  child.stderr.on("data", append);
  child.once("error", (value) => {
    error = value;
  });
  const closed = new Promise<void>((accept) => child.once("close", accept));
  const server = {
    url: `http://127.0.0.1:${port}`,
    token: "",
    async stop() {
      if (child.exitCode === null && child.signalCode === null) child.kill();
      const timer = setTimeout(() => child.kill("SIGKILL"), 5000);
      timer.unref();
      try {
        await closed;
      } finally {
        clearTimeout(timer);
      }
    },
  };
  try {
    for (let attempt = 0; attempt < 200; attempt++) {
      if (error) throw error;
      assert(
        child.exitCode === null && child.signalCode === null,
        "Emitted server stopped before listening: " + output,
      );
      try {
        const response = await fetch(server.url + "/healthz", {
          signal: AbortSignal.timeout(250),
        });
        if (response.ok) {
          const health = endpoints.health.response.parse(await response.json());
          assert.equal(health.version, VERSION);
          assert.equal(health.migrationVersion, 3);
          assert.deepEqual(health.providers, { asr: false, llm: false });
          return server;
        }
      } catch {}
      await delay(50);
    }
    throw new Error("Emitted server did not become ready: " + output);
  } catch (error) {
    await server.stop();
    throw error;
  }
}

async function raw(server: Running, name: EndpointId, options: Options = {}) {
  const endpoint = endpoints[name];
  let path: string = endpoint.path;
  for (const [key, value] of Object.entries(options.params ?? {}))
    path = path.replace(":" + key, encodeURIComponent(value));
  assert(!path.includes(":"), "Endpoint parameter missing");
  const body =
    "body" in endpoint ? endpoint.body.parse(options.body ?? {}) : undefined;
  const token = options.token ?? server.token;
  return fetch(server.url + path, {
    method: endpoint.method,
    headers: {
      ...(body === undefined ? {} : { "Content-Type": "application/json" }),
      ...(token ? { Authorization: "Bearer " + token } : {}),
    },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
    signal: AbortSignal.timeout(10000),
  });
}

async function call<K extends EndpointId>(
  server: Running,
  name: K,
  options: Options = {},
) {
  const response = await raw(server, name, options);
  assert.equal(response.status, 200, `${name} returned ${response.status}`);
  return endpoints[name].response.parse(await response.json()) as Response<K>;
}

async function rejected(
  server: Running,
  name: EndpointId,
  options: Options,
  status: number,
) {
  const response = await raw(server, name, options);
  assert.equal(response.status, status);
  errorSchema.parse(await response.json());
}

function inspect(database: string) {
  const db = new SQLite(database, { readonly: true, fileMustExist: true });
  try {
    assert.equal(db.pragma("integrity_check", { simple: true }), "ok");
    assert.deepEqual(db.pragma("foreign_key_check"), []);
    const tables = db
      .prepare(
        "SELECT name FROM sqlite_schema WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
      )
      .all() as { name: string }[];
    return Object.fromEntries(
      tables.map(({ name }) => {
        assert(/^[a-z][a-z0-9_]*$/.test(name));
        return [
          name,
          db
            .prepare(`SELECT * FROM "${name}"`)
            .all()
            .map((row) => JSON.stringify(row))
            .sort(),
        ];
      }),
    );
  } finally {
    db.close();
  }
}

async function digest(file: string) {
  return createHash("sha256")
    .update(await readFile(file))
    .digest("hex");
}

async function backup(output: string, database = source) {
  const child = spawn(process.execPath, ["server/dist/db/backup.js", output], {
    cwd: runtime,
    env: {
      ...environment,
      DATA_DIR: join(directory, "source-data"),
      DATABASE_PATH: database,
    },
    stdio: ["ignore", "pipe", "pipe"],
  });
  let text = "";
  let failure: Error | undefined;
  child.stdout.on("data", (value: Buffer) => {
    text += value.toString();
  });
  child.stderr.on("data", (value: Buffer) => {
    text += value.toString();
  });
  child.once("error", (error) => {
    failure = error;
  });
  const timeout = setTimeout(() => child.kill("SIGKILL"), 20000);
  try {
    const code = await new Promise<number | null>((accept) =>
      child.once("close", accept),
    );
    if (failure) throw failure;
    return { code, text };
  } finally {
    clearTimeout(timeout);
  }
}

let live: Running | undefined;
let replacement: Running | undefined;
try {
  live = await start(source, join(directory, "source-data"));
  const credentials = {
    username: "备份验收账号",
    password: "local-backup-check-12345",
  };
  const owner = await call(live, "register", { body: credentials });
  live.token = owner.accessToken;
  const outsiderCredentials = {
    username: "另一个备份账号",
    password: "local-backup-other-12345",
  };
  await call(live, "register", { body: outsiderCredentials });
  const courseId = "calculus";
  const sample = await call(live, "aiSample", {
    body: { operationId: randomUUID(), courseId },
  });
  await call(live, "aiConfirm", {
    params: { jobId: sample.jobId },
    body: { operationId: randomUUID(), segments: sample.segments },
  });
  let generated: Job | undefined;
  for (let attempt = 0; attempt < 20; attempt++) {
    const job = await call(live, "aiJob", { params: { jobId: sample.jobId } });
    assert(!["failed", "cancelled"].includes(job.status));
    if (job.status === "succeeded") {
      generated = job;
      break;
    }
    await delay(500);
  }
  assert(generated?.minutes, "Sample worker did not finish");
  const paper = await call(live, "paper", { params: { courseId } });
  const content = JSON.parse(
    await readFile(join(runtime, "content/questions.json"), "utf8"),
  ) as { questions: Question[] };
  const answers = paper.questions.map((question) => {
    const original = content.questions.find(
      (item) => item.questionId === question.questionId,
    );
    assert(original);
    return original.answer;
  });
  answers[0] = (answers[0]! + 1) % paper.questions[0]!.options.length;
  const answerBody = {
    operationId: randomUUID(),
    paperId: paper.paperId,
    answers,
  };
  const grade = await call(live, "answer", {
    params: { courseId },
    body: answerBody,
  });
  assert.equal(grade.score, 80);
  assert.equal(grade.rewarded, true);
  assert.equal(grade.balance, 1050);
  const drawBody = { operationId: randomUUID(), count: 1 };
  const draw = await call(live, "gacha", { body: drawBody });
  assert.equal(draw.balance, 950);
  const team = (await call(live, "save")).team.toReversed();
  await call(live, "team", { body: { team } });
  await call(live, "position", { body: { x: 1088, y: 1152 } });
  const event = async (body: Record<string, unknown>, eventId = "pendulum") =>
    call(live!, "eventAdvance", {
      params: { eventId },
      body: { operationId: randomUUID(), ...body },
    });
  await event({ action: "start" }, "youth");
  await event({ action: "complete" }, "youth");
  for (const length of [0.4, 0.6, 0.8]) {
    const modelTime = 20 * Math.PI * Math.sqrt(length / 9.8);
    await event({ action: "start", length });
    await delay(modelTime * 250 + 30);
    await event({ action: "record", length, modelTime });
  }
  for (const question of [0, 1, 2])
    await event({ action: "answer", question, answer: question });
  const completed = await event({ action: "complete" });
  assert.equal(completed.data.gpa, 3.3);
  const battle = await call(live, "battleStart", {
    body: { operationId: randomUUID(), difficulty: "tutorial" },
  });
  const activeBattle = await call(live, "battleAction", {
    params: { battleId: battle.battleId },
    body: { operationId: randomUUID(), action: "auto" },
  });
  assert.equal(activeBattle.status, "active");
  const manual = await call(live, "aiText", {
    body: {
      operationId: randomUUID(),
      courseId,
      transcriptText:
        "仅用于本机备份恢复验收的合成课堂文字，不含真实课堂或个人资料。",
    },
  });
  const before = {
    save: await call(live, "save"),
    courses: await call(live, "courses"),
    mistakes: await call(live, "mistakes", { params: { courseId } }),
    history: await call(live, "gachaHistory"),
    jobs: await call(live, "aiJobs"),
  };
  assert.equal(before.mistakes.questions.length, 1);
  assert(before.save.characters.some((character) => character.xp === 20));
  assert.equal((await call(live, "health")).queue, 0);
  assert(
    (await stat(source + "-wal")).size > 0,
    "Fixture did not exercise live WAL data",
  );
  const rows = inspect(source);
  for (const name of [
    "users",
    "sessions",
    "saves",
    "player_characters",
    "papers",
    "answers",
    "mistakes",
    "operations",
    "ledger",
    "pity",
    "gacha_history",
    "battles",
    "events",
    "experiments",
    "jobs",
    "transcripts",
    "minutes",
  ])
    assert(rows[name]?.length, "Missing backup fixture: " + name);
  const copied = await backup(snapshot);
  assert.equal(copied.code, 0, "Emitted backup command failed: " + copied.text);
  assert.equal(JSON.parse(copied.text).migrationVersion, 3);
  assert.deepEqual(
    inspect(snapshot),
    rows,
    "Live backup lost durable table contents",
  );
  assert.deepEqual(inspect(source), rows, "Backup changed the live source");
  const hash = await digest(snapshot);
  assert.notEqual(
    (await backup(snapshot)).code,
    0,
    "Backup overwrote an existing snapshot",
  );
  assert.equal(await digest(snapshot), hash);
  const missing = join(directory, "missing-source.sqlite");
  assert.notEqual(
    (await backup(join(directory, "missing-backup.sqlite"), missing)).code,
    0,
  );
  await assert.rejects(stat(missing), { code: "ENOENT" });
  assert.deepEqual(inspect(source), rows);
  console.log(
    JSON.stringify({
      probe: "live emitted backup",
      status: "PASS",
      walPresent: true,
      tables: Object.keys(rows).length,
      sourceUnchanged: true,
      existingSnapshotProtected: true,
      missingSourceNotCreated: true,
    }),
  );
  await call(live, "position", { body: { x: 1094, y: 1152 } });
  await call(live, "gacha", { body: { operationId: randomUUID(), count: 1 } });
  assert.equal((await call(live, "save")).balance, 850);
  await live.stop();
  await copyFile(snapshot, restored);
  replacement = await start(restored, join(directory, "restored-data"));
  assert.deepEqual(
    inspect(restored),
    rows,
    "Startup or migration changed restored contents",
  );
  const auth = await call(replacement, "login", { body: credentials });
  replacement.token = auth.accessToken;
  assert.equal(auth.userId, owner.userId);
  assert.deepEqual(await call(replacement, "save"), before.save);
  assert.deepEqual(await call(replacement, "gachaHistory"), before.history);
  assert.deepEqual(await call(replacement, "aiJobs"), before.jobs);
  assert.deepEqual(
    await call(replacement, "mistakes", { params: { courseId } }),
    before.mistakes,
  );
  assert.deepEqual(
    await call(replacement, "eventGet", { params: { eventId: "pendulum" } }),
    completed,
  );
  assert.deepEqual(
    await call(replacement, "battleGet", {
      params: { battleId: battle.battleId },
    }),
    activeBattle,
  );
  assert.deepEqual(await call(replacement, "gacha", { body: drawBody }), draw);
  assert.deepEqual(
    await call(replacement, "answer", {
      params: { courseId },
      body: answerBody,
    }),
    grade,
  );
  assert.equal((await call(replacement, "save")).balance, 950);
  const courses = await call(replacement, "courses");
  if (courses.date === before.courses.date) {
    assert.deepEqual(courses, before.courses);
    assert.deepEqual(
      await call(replacement, "paper", { params: { courseId } }),
      paper,
    );
    const retry = await call(replacement, "answer", {
      params: { courseId },
      body: { ...answerBody, operationId: randomUUID() },
    });
    assert.equal(retry.rewarded, false);
    assert.equal(retry.onboardingRewarded, false);
    assert.equal(retry.balance, 950);
  } else {
    await rejected(
      replacement,
      "answer",
      {
        params: { courseId },
        body: { ...answerBody, operationId: randomUUID() },
      },
      409,
    );
  }
  await rejected(replacement, "save", { token: owner.accessToken }, 401);
  const outsider = await call(replacement, "login", {
    body: outsiderCredentials,
  });
  await rejected(
    replacement,
    "aiJob",
    { params: { jobId: manual.jobId }, token: outsider.accessToken },
    404,
  );
  await rejected(
    replacement,
    "operation",
    {
      params: { operationId: drawBody.operationId },
      token: outsider.accessToken,
    },
    404,
  );
  assert.equal(
    await digest(snapshot),
    hash,
    "Restored service wrote into the backup artifact",
  );
  console.log(
    JSON.stringify({
      probe: "restored emitted service",
      status: "PASS",
      platform: process.platform,
      migrationVersion: 3,
      restoredBalance: before.save.balance,
      restoredExperimentGpa: 3.3,
      fullTablesMatch: true,
      accountLogin: true,
      privateJobsIsolated: true,
      originalOperationsReplay: true,
      separateRestoreDatabase: true,
      providersCalled: false,
    }),
  );
} finally {
  await replacement?.stop();
  await live?.stop();
  await rm(directory, {
    recursive: true,
    force: true,
    maxRetries: 10,
    retryDelay: 100,
  });
}
