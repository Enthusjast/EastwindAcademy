import { z } from "zod";
import { id } from "./primitives.ts";

export const worldRectSchema = z.object({
  x: z.number().nonnegative(),
  y: z.number().nonnegative(),
  width: z.number().positive(),
  height: z.number().positive(),
});
export type WorldRect = z.infer<typeof worldRectSchema>;
const tileIndex = z.int().min(-1).max(16383);
const cell = z.object({
  x: z.int().min(0).max(63),
  y: z.int().min(0).max(47),
  tile: tileIndex,
});
const stamp = cell.extend({
  width: z.int().min(1).max(64),
  height: z.int().min(1).max(48),
});
export const mapLayerSchema = z.discriminatedUnion("kind", [
  z.object({
    layerId: z.enum(["ground", "buildings", "decorations"]),
    kind: z.literal("tiles"),
    assetId: id.nullable(),
    fill: tileIndex,
    stamps: z.array(stamp).max(256),
    cells: z.array(cell).max(3072),
    temporary: z.boolean(),
  }),
  z.object({
    layerId: z.literal("collision"),
    kind: z.literal("collision"),
    includeBuildings: z.literal(true),
    regions: z.array(worldRectSchema).max(3072),
  }),
  z.object({
    layerId: z.literal("events"),
    kind: z.literal("events"),
    interactionRadius: z.number().min(16).max(256),
    regions: z
      .array(worldRectSchema.extend({ placeId: id }))
      .min(7)
      .max(200),
  }),
]);
export const mapSchema = z
  .object({
    mapId: id,
    tileSize: z.literal(32),
    width: z.literal(64),
    height: z.literal(48),
    spawn: z.object({ x: z.number(), y: z.number() }),
    layers: z.array(mapLayerSchema).length(5),
    temporary: z.boolean(),
  })
  .superRefine((map, ctx) => {
    const ids = map.layers.map((l) => l.layerId);
    if (new Set(ids).size !== 5)
      ctx.addIssue({
        code: "custom",
        message: "map requires five distinct layers",
      });
    const inside = (r: WorldRect) =>
      r.x >= 0 && r.y >= 0 && r.x + r.width <= 2048 && r.y + r.height <= 1536;
    for (const layer of map.layers) {
      if (layer.kind === "tiles") {
        const cells = new Set<string>();
        for (const s of layer.stamps)
          if (s.x + s.width > 64 || s.y + s.height > 48)
            ctx.addIssue({
              code: "custom",
              message: `stamp outside map: ${layer.layerId}`,
            });
        for (const c of layer.cells) {
          const key = c.x + "," + c.y;
          if (cells.has(key))
            ctx.addIssue({
              code: "custom",
              message: `duplicate cell: ${layer.layerId}/${key}`,
            });
          cells.add(key);
        }
      } else
        for (const r of layer.regions)
          if (!inside(r))
            ctx.addIssue({
              code: "custom",
              message: `region outside map: ${layer.layerId}`,
            });
    }
  });
export type MapDefinition = z.infer<typeof mapSchema>;
export type TileLayerDefinition = Extract<
  MapDefinition["layers"][number],
  { kind: "tiles" }
>;

export const eventStepSchema = z.discriminatedUnion("action", [
  z
    .object({
      stepId: id,
      action: z.literal("dialogue"),
      text: z.string().min(1).max(10000),
    })
    .strict(),
  z
    .object({
      stepId: id,
      action: z.literal("audio"),
      text: z.string().min(1).max(1000),
      audioKey: z.literal("schoolSong"),
    })
    .strict(),
  z
    .object({
      stepId: id,
      action: z.literal("scene"),
      text: z.string().min(1).max(3000),
      sceneId: z.enum(["campus", "pendulum"]),
    })
    .strict(),
  z
    .object({
      stepId: id,
      action: z.literal("experiment"),
      text: z.string().min(1).max(3000),
    })
    .strict(),
  z
    .object({
      stepId: id,
      action: z.literal("complete"),
      text: z.string().min(1).max(3000),
    })
    .strict(),
]);
export const eventDefinitionSchema = z
  .object({
    eventId: id,
    version: z.int().positive(),
    kind: z.enum(["dialogue", "audio", "experiment"]),
    title: z.string().min(1).max(200),
    trigger: z
      .object({
        mode: z.literal("first_enter"),
        placeId: id,
        radius: z.number().min(8).max(128),
      })
      .strict(),
    steps: z.array(eventStepSchema).min(1).max(100),
    completionFlag: id,
    repeat: z.enum(["manual", "review"]),
    autoplayOnFirstVisit: z.boolean(),
  })
  .strict()
  .superRefine((event, ctx) => {
    if (event.eventId === "minutes_guide")
      ctx.addIssue({
        code: "custom",
        message: "event ID is reserved for the study guide",
      });
    if (new Set(event.steps.map((s) => s.stepId)).size !== event.steps.length)
      ctx.addIssue({ code: "custom", message: "duplicate event step ID" });
    const actions = event.steps.map((s) => s.action);
    if (event.kind === "dialogue" && actions.some((a) => a !== "dialogue"))
      ctx.addIssue({
        code: "custom",
        message: "dialogue event accepts dialogue steps only",
      });
    if (
      event.kind === "audio" &&
      (actions.length !== 1 || actions[0] !== "audio")
    )
      ctx.addIssue({
        code: "custom",
        message: "audio event requires one audio step",
      });
    if (
      event.kind === "experiment" &&
      (actions.length !== 6 ||
        actions[0] !== "scene" ||
        actions[5] !== "complete" ||
        event.steps[0]?.action !== "scene" ||
        event.steps[0].sceneId !== "pendulum" ||
        actions.slice(1, 5).some((a) => a !== "experiment"))
    )
      ctx.addIssue({
        code: "custom",
        message: "pendulum event requires six predefined experiment steps",
      });
    if (event.kind !== "audio" && event.autoplayOnFirstVisit)
      ctx.addIssue({
        code: "custom",
        message: "autoplay applies to audio events only",
      });
    if (
      (event.kind === "experiment" && event.repeat !== "review") ||
      (event.kind !== "experiment" && event.repeat !== "manual")
    )
      ctx.addIssue({
        code: "custom",
        message: "repeat policy does not match the predefined event behavior",
      });
  });
export type EventDefinition = z.infer<typeof eventDefinitionSchema>;

export function collisionRects(
  map: MapDefinition,
  places: readonly WorldRect[],
): WorldRect[] {
  const layer = map.layers.find((l) => l.kind === "collision");
  return [...places, ...(layer?.kind === "collision" ? layer.regions : [])];
}
export function isWorldPositionWalkable(
  map: MapDefinition,
  places: readonly WorldRect[],
  position: { x: number; y: number },
): boolean {
  const radius = 10,
    width = map.width * map.tileSize,
    height = map.height * map.tileSize;
  if (
    !Number.isFinite(position.x) ||
    !Number.isFinite(position.y) ||
    position.x < radius ||
    position.y < radius ||
    position.x > width - radius ||
    position.y > height - radius
  )
    return false;
  return !collisionRects(map, places).some(
    (r) =>
      position.x >= r.x - radius &&
      position.x < r.x + r.width + radius &&
      position.y >= r.y - radius &&
      position.y < r.y + r.height + radius,
  );
}
export function tileCells(layer: TileLayerDefinition): Map<string, number> {
  const cells = new Map<string, number>();
  const set = (x: number, y: number, tile: number) => {
    const key = x + "," + y;
    if (tile < 0) cells.delete(key);
    else cells.set(key, tile);
  };
  if (layer.fill >= 0)
    for (let y = 0; y < 48; y++)
      for (let x = 0; x < 64; x++) set(x, y, layer.fill);
  for (const s of layer.stamps)
    for (let y = s.y; y < s.y + s.height; y++)
      for (let x = s.x; x < s.x + s.width; x++) set(x, y, s.tile);
  for (const c of layer.cells) set(c.x, c.y, c.tile);
  return cells;
}
