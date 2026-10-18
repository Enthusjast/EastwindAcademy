import { it, expect } from "vitest";
import { contentSchema } from "@eastwind/shared";
import { fixture } from "../helpers.ts";
import { seed } from "../../src/db/seed.ts";
it("validates configurable rules and rejects removing a character owned by existing saves", async () => {
  const f = await fixture();
  try {
    await f.register();
    const valid = structuredClone(f.ctx.content);
    expect(contentSchema.safeParse(valid).success).toBe(true);
    const odds = structuredClone(valid);
    odds.rules.gacha.probabilities.gold = 0.9;
    expect(contentSchema.safeParse(odds).success).toBe(false);
    const layout = structuredClone(valid);
    layout.places[0]!.entranceX = layout.places[0]!.x + 32;
    layout.places[0]!.entranceY = layout.places[0]!.y + 32;
    expect(contentSchema.safeParse(layout).success).toBe(false);
    const replacement = structuredClone(valid);
    replacement.characters[0]!.characterId = "replacement";
    expect(() => seed(f.db, replacement)).toThrow("still referenced");
    expect(
      f.db.get<{ n: number }>("SELECT COUNT(*) n FROM character_definitions")!
        .n,
    ).toBe(6);
    const owner = await f.register("剧情引用同学");
    const started = await f.app.inject({
      method: "POST",
      url: "/v1/events/youth",
      headers: owner.headers,
      payload: {
        action: "start",
        operationId: "7bff82ee-e112-449f-a2f9-5138e60cb250",
      },
    });
    expect(started.statusCode).toBe(200);
    const removedEvent = structuredClone(valid);
    removedEvent.events = removedEvent.events.filter(
      (e) => e.eventId !== "youth",
    );
    expect(() => seed(f.db, removedEvent)).toThrow("event still referenced");
  } finally {
    await f.close();
  }
});
