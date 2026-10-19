import { spawn } from "node:child_process";
import { mkdir, mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { createApp } from "../server/src/app.ts";
import { loadEnv } from "../server/src/env.ts";
import { startRunner } from "../server/src/jobs/runner.ts";
import { createResponseGates } from "./response-gates.ts";
import { createServiceIsolationFixture } from "./service-isolation-fixture.ts";
import { createAudioImportFixtures } from "./audio-import-fixtures.ts";
import { verifyClosedClient } from "./close-exit-fixture.ts";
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
let responseGates: Awaited<ReturnType<typeof createResponseGates>> | undefined;
let serviceIsolation:
  | Awaited<ReturnType<typeof createServiceIsolationFixture>>
  | undefined;
const windowsData = join(directory, "windows-appdata");
if (process.platform === "win32") await mkdir(windowsData, { recursive: true });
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
        ...(process.platform === "win32"
          ? {
              APPDATA: windowsData,
              LOCALAPPDATA: join(directory, "windows-localappdata"),
              EASTWIND_REQUIRED_USER_ROOT: windowsData,
            }
          : {}),
        EASTWIND_QUESTION_FIXTURE: resolve("content/questions.json"),
        ...extra,
      },
      shell: false,
    });
    let output = "";
    const timeout = setTimeout(() => child.kill(), 150000);
    const append = (v: Buffer) => {
      output += v.toString();
      if (/SCRIPT ERROR|Parse Error|ERROR:/.test(output)) child.kill();
    };
    child.stdout.on("data", append);
    child.stderr.on("data", append);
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
  responseGates = await createResponseGates(app);
  serviceIsolation = await createServiceIsolationFixture(
    { app, ctx },
    join(directory, "secondary-server"),
  );
  await run([
    "--headless",
    "--path",
    "godot",
    "--editor",
    "--import",
    "--quit",
  ]);
  const scripts = [
    "world/campus_smoke.gd",
    "world/tiles_smoke.gd",
    "events/event_smoke.gd",
    "recruitment/config_smoke.gd",
    "tests/music_smoke.gd",
    "study/recorder_smoke.gd",
    "study/import_smoke.gd",
    "study/review_cache_smoke.gd",
    "tests/network_smoke.gd",
    "tests/session_privacy_smoke.gd",
    "tests/storage_scope_smoke.gd",
    "tests/e2e.gd",
    "tests/ui_smoke.gd",
    "tests/close_smoke.gd",
  ];
  const selected = process.argv
    .find((value) => value.startsWith("--only="))
    ?.slice(7);
  if (selected && !scripts.includes(selected))
    throw new Error("Unknown native check: " + selected);
  if (!selected || selected === "study/import_smoke.gd")
    await createAudioImportFixtures(
      join(directory, "audio-import-fixtures"),
      ctx.env.FFMPEG_PATH,
    );
  for (const script of scripts.filter(
    (value) => !selected || value === selected,
  )) {
    for (const mode of script === "tests/close_smoke.gd"
      ? ["save", "force", "login"]
      : [""]) {
      await run(
        [
          ...(["tests/ui_smoke.gd", "tests/close_smoke.gd"].includes(script) &&
          process.env.GODOT_RENDER_TESTS
            ? []
            : ["--headless"]),
          "--path",
          "godot",
          "--script",
          script,
        ],
        {
          EASTWIND_TEST_URL: url,
          EASTWIND_RESPONSE_GATES_URL: responseGates.url,
          EASTWIND_SCOPE_SECONDARY_URL: serviceIsolation.url,
          EASTWIND_SCOPE_USER: serviceIsolation.username,
          EASTWIND_SCOPE_PASSWORD: serviceIsolation.password,
          EASTWIND_SCREENSHOT_DIR: resolve(".local/validation/ui"),
          EASTWIND_CLOSE_MODE: mode,
          EASTWIND_CLOSE_EXPECTATION: join(
            directory,
            "close-" + mode + ".json",
          ),
          EASTWIND_IMPORT_FIXTURES: join(directory, "audio-import-fixtures"),
          EASTWIND_AUDIO_TOOL_DIR:
            process.env.EASTWIND_AUDIO_TOOL_DIR ??
            (process.platform === "win32"
              ? resolve("artifacts/windows/audio-tools")
              : ""),
        },
      );
      if (script === "tests/close_smoke.gd")
        await verifyClosedClient(
          ctx,
          join(directory, "close-" + mode + ".json"),
          directory,
        );
    }
  }
  console.log(
    selected
      ? "Native Godot check passed: " + selected
      : "Native Godot checks and end-to-end flow passed",
  );
} finally {
  await serviceIsolation?.close();
  await responseGates?.close();
  await stop();
  await app.close();
  ctx.db.close();
  await rm(directory, { recursive: true, force: true });
}
