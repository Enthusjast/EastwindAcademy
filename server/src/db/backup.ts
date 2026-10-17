import { resolve, join } from "node:path";
import { existsSync, mkdirSync } from "node:fs";
import Database from "better-sqlite3";
import { loadEnv } from "../env.ts";
const output = process.argv[2];
if (!output)
  throw new Error("Usage: pnpm backup /absolute/path/snapshot.sqlite");
const env = loadEnv(),
  path = resolve(output);
if (existsSync(path)) throw new Error("Refusing to overwrite backup");
mkdirSync(resolve(path, ".."), { recursive: true });
// A backup process only reads the live database; it never migrates or writes it.
const source = new Database(
  env.DATABASE_PATH ?? join(env.DATA_DIR, "eastwind.sqlite"),
  { readonly: true, fileMustExist: true },
);
try {
  source.prepare("VACUUM INTO ?").run(path);
  const restored = new Database(path, { readonly: true, fileMustExist: true });
  try {
    const sourceVersion = source
      .prepare("SELECT MAX(version) version FROM migrations")
      .get() as { version: number };
    const restoredVersion = restored
      .prepare("SELECT MAX(version) version FROM migrations")
      .get() as { version: number };
    if (
      restored.pragma("integrity_check", { simple: true }) !== "ok" ||
      sourceVersion.version !== restoredVersion.version
    )
      throw new Error("Snapshot verification failed");
    console.log(
      JSON.stringify({
        backup: path,
        migrationVersion: restoredVersion.version,
        integrity: "ok",
      }),
    );
  } finally {
    restored.close();
  }
} finally {
  source.close();
}
