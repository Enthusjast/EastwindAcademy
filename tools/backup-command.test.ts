import { spawn } from "node:child_process";
import { mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { join, resolve } from "node:path";
import { tmpdir } from "node:os";
import { expect, it } from "vitest";

it("runs the root backup command from server with server/.env and forwards the output path", async () => {
  const directory = await mkdtemp(join(tmpdir(), "eastwind-backup-command-"));
  try {
    const project = JSON.parse(
      await readFile(new URL("../package.json", import.meta.url), "utf8"),
    ) as { packageManager: string; scripts: { backup: string } };
    await mkdir(join(directory, "server/src/db"), { recursive: true });
    await writeFile(
      join(directory, "package.json"),
      JSON.stringify({
        name: "backup-command-check",
        private: true,
        packageManager: project.packageManager,
        scripts: { backup: project.scripts.backup },
      }),
    );
    await writeFile(
      join(directory, "pnpm-workspace.yaml"),
      "packages:\n  - server\n",
    );
    await writeFile(
      join(directory, "server/package.json"),
      JSON.stringify({
        name: "@eastwind/server",
        private: true,
        type: "module",
        version: "0.0.0",
      }),
    );
    await writeFile(join(directory, ".env"), "DATA_DIR=./wrong-root-data\n");
    await writeFile(
      join(directory, "server/.env"),
      "DATA_DIR=./configured-data\nDATABASE_PATH=./configured-data/selected.sqlite\n",
    );
    // The real snapshot/restore check covers SQLite. This probe isolates package
    // dispatch, cwd, env-file loading and the output path delivered to the CLI.
    await writeFile(
      join(directory, "server/src/db/backup.ts"),
      'import { writeFileSync } from "node:fs"; writeFileSync(process.argv[2], JSON.stringify({ cwd: process.cwd(), data: process.env.DATA_DIR, database: process.env.DATABASE_PATH, output: process.argv[2] }));\n',
    );
    const output = join(directory, "备份命令结果.json");
    const env: NodeJS.ProcessEnv = {
      ...process.env,
      COREPACK_ENABLE_NETWORK: "0",
    };
    delete env.DATA_DIR;
    delete env.DATABASE_PATH;
    const pnpm = process.env.npm_execpath;
    expect(pnpm, "Run this check through pnpm test").toBeTruthy();
    const command = /\.(?:c|m)?js$/.test(pnpm!) ? process.execPath : pnpm!;
    const args =
      command === process.execPath
        ? [pnpm!, "backup", output]
        : ["backup", output];
    const child = spawn(command, args, {
      cwd: directory,
      env,
      stdio: ["ignore", "pipe", "pipe"],
    });
    let log = "";
    let failure: Error | undefined;
    child.stdout.on("data", (value: Buffer) => {
      log += value.toString();
    });
    child.stderr.on("data", (value: Buffer) => {
      log += value.toString();
    });
    child.once("error", (error) => {
      failure = error;
    });
    const timeout = setTimeout(() => child.kill("SIGKILL"), 12000);
    let code: number | null;
    try {
      code = await new Promise<number | null>((accept) =>
        child.once("close", accept),
      );
    } finally {
      clearTimeout(timeout);
    }
    if (failure) throw failure;
    expect(code, log).toBe(0);
    const actual = JSON.parse(await readFile(output, "utf8")) as {
      output: string;
    };
    // Windows package runners may preserve duplicate separators. The backup CLI
    // resolves its argument, and the file must exist at the requested location.
    expect({ ...actual, output: resolve(actual.output) }).toEqual({
      cwd: join(directory, "server"),
      data: "./configured-data",
      database: "./configured-data/selected.sqlite",
      output: resolve(output),
    });
  } finally {
    await rm(directory, {
      recursive: true,
      force: true,
      maxRetries: 10,
      retryDelay: 100,
    });
  }
}, 15000);
