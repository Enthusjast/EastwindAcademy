import { it, expect } from "vitest";
import { contentSchema, tileCells } from "@eastwind/shared";
import { fixture } from "../helpers.ts";

it("validates five map layers, references, reachable entrances and ordered tile overrides", async () => {
  const f = await fixture();
  try {
    const valid = structuredClone(f.ctx.content);
    const ground = valid.map.layers.find((l) => l.kind === "tiles")!;
    if (ground.kind !== "tiles") throw new Error("missing tile layer");
    ground.stamps.push({ x: 4, y: 4, width: 2, height: 2, tile: 2 });
    ground.cells.push({ x: 4, y: 4, tile: -1 }, { x: 5, y: 4, tile: 3 });
    const cells = tileCells(ground);
    expect(cells.has("4,4")).toBe(false);
    expect(cells.get("5,4")).toBe(3);
    expect(cells.get("4,5")).toBe(2);
    expect(contentSchema.safeParse(valid).success).toBe(true);
    const cases = [
      (c: typeof valid) => {
        c.map.layers[1] = c.map.layers[0]!;
      },
      (c: typeof valid) => {
        c.places[0]!.mapId = "unknown";
      },
      (c: typeof valid) => {
        c.places[0]!.eventId = "unknown";
      },
      (c: typeof valid) => {
        c.events[0]!.steps = [];
      },
      (c: typeof valid) => {
        c.events[1]!.autoplayOnFirstVisit = true;
      },
      (c: typeof valid) => {
        c.events[0]!.trigger.placeId = "missing_place";
      },
      (c: typeof valid) => {
        c.events[0]!.completionFlag = c.events[1]!.completionFlag;
      },
      (c: typeof valid) => {
        c.map.spawn = { x: c.places[0]!.x + 10, y: c.places[0]!.y + 10 };
      },
      (c: typeof valid) => {
        const l = c.map.layers.find((v) => v.kind === "events")!;
        if (l.kind === "events") l.regions[0]!.x = 2000;
      },
      (c: typeof valid) => {
        const l = c.map.layers.find((v) => v.kind === "collision")!;
        if (l.kind === "collision")
          l.regions.push({ x: 20, y: 1200, width: 2000, height: 32 });
        c.map.spawn = { x: 1024, y: 1400 };
      },
    ];
    for (const mutate of cases) {
      const bad = structuredClone(valid);
      mutate(bad);
      expect(contentSchema.safeParse(bad).success).toBe(false);
    }
  } finally {
    await f.close();
  }
});

it("uses the configured spawn and extra collision geometry in real save routes", async () => {
  const f = await fixture();
  try {
    f.ctx.content.map.spawn = { x: 1088, y: 1184 };
    const collision = f.ctx.content.map.layers.find(
      (l) => l.kind === "collision",
    )!;
    if (collision.kind !== "collision")
      throw new Error("missing collision layer");
    collision.regions.push({ x: 1760, y: 1280, width: 96, height: 64 });
    contentSchema.parse(f.ctx.content);
    const account = await f.register();
    const save = async () =>
      (
        await f.app.inject({ url: "/v1/save", headers: account.headers })
      ).json();
    const before = await save();
    expect(before.position).toEqual({ x: 1088, y: 1184 });
    for (const position of [
      { x: 1770, y: 1300 },
      { x: 1755, y: 1300 },
      { x: 5, y: 1200 },
    ]) {
      const response = await f.app.inject({
        method: "PUT",
        url: "/v1/save/position",
        headers: account.headers,
        payload: position,
      });
      expect(response.statusCode).toBe(400);
      expect(response.json().error.code).toBe("COLLISION");
    }
    expect((await save()).position).toEqual(before.position);
    expect(
      (
        await f.app.inject({
          method: "PUT",
          url: "/v1/save/position",
          headers: account.headers,
          payload: { x: 1720, y: 1300 },
        })
      ).statusCode,
    ).toBe(200);
    const after = await save();
    expect(after.position).toEqual({ x: 1720, y: 1300 });
    expect(after.characters).toEqual(before.characters);
    expect(after.team).toEqual(before.team);
  } finally {
    await f.close();
  }
});
