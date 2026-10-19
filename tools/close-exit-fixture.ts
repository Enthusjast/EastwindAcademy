import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { isAbsolute, relative, resolve } from "node:path";
import type { Context } from "../server/src/context.ts";

/** Check durable state after the native process has actually terminated. */
export async function verifyClosedClient(
  ctx: Context,
  expectationFile: string,
  isolatedRoot: string,
) {
  const expected = JSON.parse(await readFile(expectationFile, "utf8")) as {
    mode: "save" | "force" | "login";
    userId: string;
    position: { x: number; y: number };
    modelTime: number;
    recordingPath: string;
  };
  assert.equal(typeof expected.userId, "string");
  const saved = ctx.db.get<{ position_json: string; balance: number }>(
    "SELECT position_json,balance FROM saves WHERE user_id=?",
    expected.userId,
  );
  assert(saved, "Closing client did not create a server save");
  assert.deepEqual(JSON.parse(saved.position_json), expected.position);
  assert.equal(
    saved.balance,
    0,
    "Closing client unexpectedly awarded resources",
  );
  const row = ctx.db.get<{ data_json: string; status: string }>(
    "SELECT data_json,status FROM events WHERE user_id=? AND event_id='pendulum'",
    expected.userId,
  );
  if (expected.mode === "save" || expected.mode === "login") {
    assert(expected.modelTime > 0 && Number.isFinite(expected.modelTime));
    assert(row, "Closing client lost the experiment");
    const data = JSON.parse(row.data_json) as {
      modelTime: number;
      running: boolean;
      records: unknown[];
    };
    assert.equal(row.status, "in_progress");
    assert.equal(data.running, false);
    assert(Math.abs(data.modelTime - expected.modelTime) < 0.01);
    assert.equal(data.records.length, 0);
  } else {
    assert.equal(expected.mode, "force");
    assert.equal(row, undefined);
  }
  assert.equal(
    ctx.db.get("SELECT 1 FROM experiments WHERE user_id=?", expected.userId),
    undefined,
  );
  const recording = resolve(expected.recordingPath);
  const path = relative(resolve(isolatedRoot), recording);
  assert(!isAbsolute(path) && !path.startsWith(".."));
  const wav = await readFile(recording);
  assert.equal(wav.subarray(0, 4).toString(), "RIFF");
  assert.equal(wav.subarray(8, 12).toString(), "WAVE");
  assert.equal(wav.length, wav.readUInt32LE(40) + 44);
  console.log(
    expected.mode === "login"
      ? "LOGIN_CLOSE PASS: unauthenticated window exited; previous account experiment checkpoint and local recording retained"
      : expected.mode === "save"
        ? "CLOSE_SMOKE PASS: process exited; durable final position and paused model time match, no GPA/reward, local synthetic recording retained"
        : "FORCE_CLOSE PASS: explicit exit after offline failure, previous server position retained, local synthetic recording finalized",
  );
}
