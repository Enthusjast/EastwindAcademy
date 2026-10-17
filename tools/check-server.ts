import { spawn } from "node:child_process";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { createServer } from "node:net";
import { VERSION } from "@eastwind/shared";
const probe = createServer();
await new Promise<void>((resolvePromise, reject) => {
  probe.once("error", reject);
  probe.listen(0, "127.0.0.1", resolvePromise);
});
const address = probe.address();
if (!address || typeof address === "string")
  throw new Error("Missing test port");
const port = address.port;
await new Promise<void>((resolvePromise, reject) =>
  probe.close((error) => (error ? reject(error) : resolvePromise())),
);
const directory = await mkdtemp(join(tmpdir(), "eastwind-entry-"));
const target = process.argv.includes("--source")
  ? "server/src/server.ts"
  : "server/dist/server.js";
const child = spawn(process.execPath, [resolve(target)], {
  env: {
    ...process.env,
    DATA_DIR: directory,
    DATABASE_PATH: join(directory, "test.sqlite"),
    NODE_ENV: "test",
    HOST: "127.0.0.1",
    PORT: String(port),
    LOG_LEVEL: "silent",
    ASR_URL: "",
    ASR_KEY: "",
    LLM_URL: "",
    LLM_KEY: "",
  },
  stdio: ["ignore", "ignore", "pipe"],
});
let errorOutput = "";
child.stderr.on("data", (chunk: Buffer) => {
  errorOutput = (errorOutput + chunk.toString()).slice(-4000);
});
const exited = new Promise<void>((resolvePromise, reject) => {
  child.once("error", reject);
  child.once("exit", () => resolvePromise());
});
try {
  let health: { version: string; migrationVersion: number } | undefined;
  for (let i = 0; i < 100; i++) {
    if (child.exitCode !== null)
      throw new Error("Server exited before listening: " + errorOutput);
    try {
      const response = await fetch(`http://127.0.0.1:${port}/healthz`, {
        signal: AbortSignal.timeout(250),
      });
      if (response.ok) {
        health = (await response.json()) as typeof health;
        break;
      }
    } catch {}
    await new Promise((r) => setTimeout(r, 50));
  }
  if (!health || health.version !== VERSION || health.migrationVersion !== 2)
    throw new Error("Health check failed: " + errorOutput);
  console.log(JSON.stringify({ entrypoint: target, status: "PASS", health }));
} finally {
  if (child.exitCode === null) child.kill();
  await Promise.race([
    exited,
    new Promise<void>((resolvePromise) => {
      const timeout = setTimeout(() => {
        child.kill("SIGKILL");
        resolvePromise();
      }, 5000);
      timeout.unref();
    }),
  ]);
  await rm(directory, { recursive: true, force: true });
}
