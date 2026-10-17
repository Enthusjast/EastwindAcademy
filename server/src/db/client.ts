import Database from "better-sqlite3";
import { createHash, randomUUID } from "node:crypto";
import { mkdirSync, readdirSync, readFileSync } from "node:fs";
import { dirname } from "node:path";
import {
  Kysely,
  DummyDriver,
  SqliteAdapter,
  SqliteIntrospector,
  SqliteQueryCompiler,
} from "kysely";
import type { Clock } from "../providers/clock.ts";
export type Row = Record<string, unknown>;
export class AppError extends Error {
  code: string;
  status: number;
  constructor(code: string, message: string, status = 400) {
    super(message);
    this.code = code;
    this.status = status;
  }
}
// This synchronous connection belongs exclusively to the API process.
export class DB {
  raw: Database.Database;
  query: Kysely<Record<string, Record<string, unknown>>>;
  private statements = new Map<string, Database.Statement>();
  constructor(path: string) {
    if (path !== ":memory:") mkdirSync(dirname(path), { recursive: true });
    this.raw = new Database(path);
    this.raw.pragma("journal_mode=WAL");
    this.raw.pragma("synchronous=NORMAL");
    this.raw.pragma("busy_timeout=5000");
    this.raw.pragma("foreign_keys=ON");
    this.query = new Kysely({
      dialect: {
        createDriver: () => new DummyDriver(),
        createAdapter: () => new SqliteAdapter(),
        createIntrospector: (db) => new SqliteIntrospector(db),
        createQueryCompiler: () => new SqliteQueryCompiler(),
      },
    });
    this.migrate();
  }
  stmt(sql: string): Database.Statement {
    let s = this.statements.get(sql);
    if (!s) {
      s = this.raw.prepare(sql);
      this.statements.set(sql, s);
    }
    return s;
  }
  compiledGet<T = Row>(query: {
    sql: string;
    parameters: readonly unknown[];
  }): T | undefined {
    return this.get<T>(query.sql, ...query.parameters);
  }
  get<T = Row>(sql: string, ...args: unknown[]): T | undefined {
    return this.stmt(sql).get(...args) as T | undefined;
  }
  all<T = Row>(sql: string, ...args: unknown[]): T[] {
    return this.stmt(sql).all(...args) as T[];
  }
  run(sql: string, ...args: unknown[]) {
    return this.stmt(sql).run(...args);
  }
  transaction<T>(fn: () => T): T {
    return this.raw.transaction(fn).immediate();
  }
  migrate() {
    this.raw.exec(
      "CREATE TABLE IF NOT EXISTS migrations(version INTEGER PRIMARY KEY,name TEXT NOT NULL)",
    );
    const files = readdirSync(new URL("./migrations/", import.meta.url))
      .filter((n) => n.endsWith(".sql"))
      .sort();
    for (const name of files) {
      const version = Number(name.split("_")[0]);
      if (!this.get("SELECT version FROM migrations WHERE version=?", version))
        this.transaction(() => {
          this.raw.exec(
            readFileSync(
              new URL(`./migrations/${name}`, import.meta.url),
              "utf8",
            ),
          );
          this.run("INSERT INTO migrations VALUES(?,?)", version, name);
        });
    }
  }
  get migrationVersion() {
    return Number(
      this.get<{ v: number }>(
        "SELECT COALESCE(MAX(version),0) v FROM migrations",
      )?.v ?? 0,
    );
  }
  operation<T>(
    userId: string,
    operationId: string,
    kind: string,
    request: unknown,
    clock: Clock,
    execute: () => T,
  ): T {
    const requestHash = createHash("sha256")
      .update(JSON.stringify(request))
      .digest("hex");
    return this.transaction(() => {
      const old = this.get<{
        user_id: string;
        kind: string;
        request_hash: string;
        result_json: string;
      }>("SELECT * FROM operations WHERE operation_id=?", operationId);
      if (old) {
        if (old.user_id !== userId)
          throw new AppError("NOT_FOUND", "操作不存在", 404);
        if (old.kind !== kind || old.request_hash !== requestHash)
          throw new AppError(
            "OPERATION_CONFLICT",
            "操作编号已用于其他请求",
            409,
          );
        const stored = JSON.parse(old.result_json) as Record<string, unknown>;
        if (stored && stored.deleted === true)
          throw new AppError("RESOURCE_DELETED", "该操作的私有内容已删除", 410);
        return stored as T;
      }
      const result = execute();
      this.run(
        "INSERT INTO operations VALUES(?,?,?,?,?,?)",
        operationId,
        userId,
        kind,
        requestHash,
        JSON.stringify(result),
        clock.now(),
      );
      return result;
    });
  }
  credit(
    userId: string,
    amount: number,
    reason: string,
    rewardKey: string | null,
    clock: Clock,
  ): boolean {
    if (
      rewardKey &&
      this.get("SELECT id FROM ledger WHERE reward_key=?", rewardKey)
    )
      return false;
    const save = this.get<{ balance: number }>(
      "SELECT balance FROM saves WHERE user_id=?",
      userId,
    );
    if (!save) throw new AppError("NOT_FOUND", "存档不存在", 404);
    if (save.balance + amount < 0)
      throw new AppError("INSUFFICIENT_BALANCE", "星石不足", 409);
    this.run(
      "INSERT INTO ledger VALUES(?,?,?,?,?,?)",
      randomUUID(),
      userId,
      amount,
      reason,
      rewardKey,
      clock.now(),
    );
    this.run(
      "UPDATE saves SET balance=balance+?,revision=revision+1 WHERE user_id=?",
      amount,
      userId,
    );
    return true;
  }
  close() {
    this.raw.close();
  }
}
export function requireRow<T>(row: T | undefined, message = "记录不存在"): T {
  if (row === undefined) throw new AppError("NOT_FOUND", message, 404);
  return row;
}
