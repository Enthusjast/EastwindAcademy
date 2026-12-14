import { spawn } from "node:child_process";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { createApp } from "../server/src/app.ts";
import { loadEnv } from "../server/src/env.ts";
import { startRunner } from "../server/src/jobs/runner.ts";
const directory = await mkdtemp(join(tmpdir(), "eastwind-native-"));
const executable =
  process.env.GODOT_BIN ??
  resolve(".local/toolchain/Godot_v4.7-stable_linux.x86_64");
const { app, ctx } = await createApp(
  {
    env: loadEnv({
      NODE_ENV: "test",
      DATA_DIR: join(directory, "server"),
      LOG_LEVEL: "silent",
    }),
  },
  { logger: false },
);
const stop = startRunner(ctx);
function run(
  args: string[],
  extra: Record<string, string> = {},
): Promise<void> {
  return new Promise((resolvePromise, reject) => {
    const child = spawn(executable, args, {
      stdio: ["ignore", "pipe", "pipe"],
      env: {
        ...process.env,
        XDG_DATA_HOME: join(directory, "godot"),
        EASTWIND_QUESTION_FIXTURE: resolve("content/questions.json"),
        ...extra,
      },
      shell: false,
    });
    let output = "";
    const timeout = setTimeout(() => child.kill(), 150000);
    child.stdout.on("data", (v: Buffer) => {
      output += v.toString();
    });
    child.stderr.on("data", (v: Buffer) => {
      output += v.toString();
    });
    child.on("error", reject);
    child.on("exit", (code) => {
      clearTimeout(timeout);
      console.log(output.trim());
      if (code !== 0 || /SCRIPT ERROR|Parse Error|ERROR:/.test(output))
        reject(new Error("Godot failed: " + args.join(" ")));
      else resolvePromise();
    });
  });
}
try {
  await app.listen({ host: "127.0.0.1", port: 0 });
  const address = app.server.address();
  if (!address || typeof address === "string")
    throw new Error("Missing test listener");
  const url = "http://127.0.0.1:" + address.port;
  await run([
    "--headless",
    "--path",
    "godot",
    "--editor",
    "--import",
    "--quit",
  ]);
  // Xvfb supplies a display but the hosted runner has no ALSA device.
  const renderArgs =
    process.env.GITHUB_ACTIONS === "true" && process.platform === "linux"
      ? ["--audio-driver", "Dummy"]
      : [];
  for (const script of [
    "world/campus_smoke.gd",
    "events/event_smoke.gd",
    "study/recorder_smoke.gd",
    "study/review_cache_smoke.gd",
    "tests/network_smoke.gd",
    "tests/e2e.gd",
    "tests/ui_smoke.gd",
  ])
    await run(
      [
        ...(script === "tests/ui_smoke.gd" && process.env.GODOT_RENDER_TESTS
          ? renderArgs
          : ["--headless"]),
        "--path",
        "godot",
        "--script",
        script,
      ],
      {
        EASTWIND_TEST_URL: url,
        EASTWIND_SCREENSHOT_DIR: resolve(".local/validation/ui"),
      },
    );
  console.log("Native Godot checks and end-to-end flow passed");
} finally {
  await stop();
  await app.close();
  ctx.db.close();
  await rm(directory, { recursive: true, force: true });
}
