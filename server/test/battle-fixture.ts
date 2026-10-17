import { DB } from "../src/db/client.ts";
import { loadContent, seed } from "../src/db/seed.ts";
import { sequenceRng } from "../src/providers/rng.ts";
import type { Context } from "../src/context.ts";

export function fixture(balance = 2000) {
  const db = new DB(":memory:");
  const content = loadContent();
  seed(db, content);
  let now = Date.parse("2026-10-17T15:59:00Z");
  const userId = "battle-test-user";
  const blue = content.characters
    .filter((c) => c.quality === "blue")
    .map((c) => c.characterId);
  db.run(
    "INSERT INTO users VALUES(?,?,?,?)",
    userId,
    userId,
    "not-a-real-password",
    now,
  );
  db.run(
    "INSERT INTO saves(user_id,balance,team_json) VALUES(?,?,?)",
    userId,
    balance,
    JSON.stringify(blue),
  );
  db.run("INSERT INTO pity(user_id) VALUES(?)", userId);
  for (const characterId of blue)
    db.run(
      "INSERT INTO player_characters(user_id,character_id) VALUES(?,?)",
      userId,
      characterId,
    );
  const ctx = {
    db,
    content,
    clock: { now: () => now },
    rng: sequenceRng([0.5, 0]),
  } as Context;
  return {
    ctx,
    db,
    userId,
    setTime: (value: number) => {
      now = value;
    },
  };
}
