import { readFileSync } from "node:fs";
import { contentSchema } from "@eastwind/shared";
import type { Content } from "../context.ts";
import type { DB } from "./client.ts";
export function loadContent(): Content {
  return contentSchema.parse(
    JSON.parse(
      readFileSync(
        new URL("../../../content/game.json", import.meta.url),
        "utf8",
      ),
    ),
  );
}
export function seed(db: DB, content: Content) {
  db.transaction(() => {
    for (const c of content.characters)
      db.run(
        "INSERT INTO character_definitions VALUES(?,?) ON CONFLICT(id) DO UPDATE SET data_json=excluded.data_json",
        c.characterId,
        JSON.stringify(c),
      );
    for (const c of content.courses)
      db.run(
        "INSERT INTO courses VALUES(?,?) ON CONFLICT(id) DO UPDATE SET data_json=excluded.data_json",
        c.courseId,
        JSON.stringify(c),
      );
  });
}
