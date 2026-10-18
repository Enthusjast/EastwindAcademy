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
    const owned = db.all<{ character_id: string }>(
      "SELECT DISTINCT character_id FROM player_characters",
    );
    for (const row of owned)
      if (!content.characters.some((c) => c.characterId === row.character_id))
        throw new Error(
          "Cannot remove a character still referenced by a save: " +
            row.character_id,
        );
    const eventIds = db.all<{ event_id: string }>(
      "SELECT DISTINCT event_id FROM events WHERE event_id<>'minutes_guide'",
    );
    for (const row of eventIds)
      if (!content.events.some((e) => e.eventId === row.event_id))
        throw new Error(
          "Cannot remove an event still referenced by a save: " + row.event_id,
        );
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
