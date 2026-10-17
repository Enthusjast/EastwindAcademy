import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { DB } from "../src/db/client.ts";
import { loadContent, seed } from "../src/db/seed.ts";
import { loadEnv } from "../src/env.ts";
import type { Context } from "../src/context.ts";
import { sequenceRng } from "../src/providers/rng.ts";
import { seedQuestions } from "../src/modules/study/study.service.ts";
export function fixture() {
  const folder = mkdtempSync(join(tmpdir(), "eastwind-study-"));
  const time = { value: Date.parse("2026-10-18T04:00:00Z") };
  const db = new DB(":memory:");
  const content = loadContent();
  seed(db, content);
  const ctx: Context = {
    db,
    content,
    env: loadEnv({ NODE_ENV: "test", DATA_DIR: folder }),
    clock: { now: () => time.value },
    rng: sequenceRng([0.1, 0.6, 0.3, 0.9]),
    asr: {
      name: "unconfigured",
      available: false,
      async transcribe() {
        throw new Error("must not call");
      },
    },
    llm: {
      name: "unconfigured",
      available: false,
      async generate() {
        throw new Error("must not call");
      },
    },
  };
  for (const user of ["alice", "bob"]) {
    db.run(
      "INSERT INTO users VALUES(?,?,?,?)",
      user,
      user,
      "not-used",
      time.value,
    );
    db.run(
      "INSERT INTO saves(user_id,team_json) VALUES(?,?)",
      user,
      JSON.stringify(content.characters.slice(0, 3).map((c) => c.characterId)),
    );
    for (const c of content.characters.slice(0, 3))
      db.run(
        "INSERT INTO player_characters(user_id,character_id) VALUES(?,?)",
        user,
        c.characterId,
      );
    db.run("INSERT INTO pity(user_id) VALUES(?)", user);
  }
  seedQuestions(ctx);
  return { ctx, time, folder };
}
