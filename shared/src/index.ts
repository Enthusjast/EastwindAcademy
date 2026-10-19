import { z } from "zod";
import { id } from "./primitives.ts";
import {
  eventDefinitionSchema,
  mapSchema,
  isWorldPositionWalkable,
} from "./world.ts";
export { id } from "./primitives.ts";
export * from "./world.ts";
export { isServiceUrl } from "./transport.ts";
export { z };
export const VERSION = "0.1.0";
export const SCHEMA_VERSION = 1;
export const operationId = z.string().uuid();
export const quality = z.enum(["blue", "purple", "gold"]);
export const jobStatus = z.enum([
  "waiting",
  "uploading",
  "transcribing",
  "awaiting_confirmation",
  "generating",
  "succeeded",
  "failed",
  "cancelled",
]);
export const sourceKind = z.enum(["sample", "manual", "live", "rule"]);
export const errorSchema = z.object({
  error: z.object({ code: z.string(), message: z.string() }),
});
export const characterSchema = z.object({
  characterId: id,
  name: z.string(),
  quality,
  level: z.int().min(1).max(10),
  xp: z.int().nonnegative(),
  stars: z.int().min(0).max(3),
  fragments: z.int().nonnegative(),
  hp: z.int(),
  attack: z.int(),
  defense: z.int(),
  skillId: id,
  spriteId: id,
  posterId: id,
});
export const eventProgress = z.object({
  eventId: id,
  status: z.enum(["undiscovered", "in_progress", "completed"]),
  step: z.int().nonnegative(),
  data: z.record(z.string(), z.json()),
});
export const saveSchema = z.object({
  schemaVersion: z.literal(1),
  userId: z.string(),
  username: z.string(),
  balance: z.int().nonnegative(),
  position: z.object({ x: z.number(), y: z.number() }),
  team: z.array(id).length(3),
  characters: z.array(characterSchema),
  events: z.array(eventProgress),
  pity: z.object({
    purple: z.int().nonnegative(),
    gold: z.int().nonnegative(),
  }),
  onboarding: z.boolean(),
  revision: z.int().nonnegative(),
});
export const segmentSchema = z.object({
  segmentId: id,
  start: z.number().nonnegative(),
  end: z.number().nonnegative(),
  text: z.string().max(100000),
  originalText: z.string().max(100000),
});
export const conclusionSchema = z.object({
  text: z.string().min(1).max(3000),
  sources: z.array(id).min(1),
});
const questionBase = z.object({
  questionId: id,
  kind: z.enum(["single", "boolean"]),
  prompt: z.string().min(1).max(2000),
  options: z.array(z.string().max(1000)).min(2).max(6),
  answer: z.int().nonnegative(),
  explanation: z.string().min(1).max(3000),
  sources: z.array(id).min(1),
  version: z.int().positive(),
  reviewed: z.boolean(),
});
export const questionSchema = questionBase.superRefine((v, c) => {
  if (v.answer >= v.options.length)
    c.addIssue({
      code: "custom",
      message: "answer must refer to an option",
      path: ["answer"],
    });
  if (new Set(v.options).size !== v.options.length)
    c.addIssue({
      code: "custom",
      message: "options must be unique",
      path: ["options"],
    });
  if (v.kind === "boolean" && v.options.length !== 2)
    c.addIssue({ code: "custom", message: "boolean needs two options" });
});
export const publicQuestionSchema = questionBase.omit({
  answer: true,
  explanation: true,
});
export const minutesSchema = z.object({
  title: z.string().min(1).max(300),
  keyPoints: z.array(conclusionSchema).min(1),
  concepts: z.array(conclusionSchema),
  examples: z.array(conclusionSchema),
  review: z.array(conclusionSchema),
  uncertain: z.array(z.string().max(3000)),
  questions: z
    .array(questionSchema)
    .refine(
      (v) => v.length === 0 || v.length === 5,
      "must contain zero (rule summary) or five questions",
    ),
});
export const jobSchema = z.object({
  jobId: id,
  courseId: id,
  status: jobStatus,
  source: sourceKind,
  inputSource: z.enum(["sample", "manual", "live"]),
  provider: z.string(),
  stage: z.enum(["transcribe", "generate"]),
  attempt: z.int().nonnegative(),
  error: z.string().nullable(),
  segments: z.array(segmentSchema),
  minutes: minutesSchema.nullable(),
  createdAt: z.int(),
  audioAvailable: z.boolean(),
});
export const courseSchema = z.object({
  courseId: id,
  name: z.string(),
  buildingId: id,
  source: sourceKind,
  todayCompleted: z.boolean(),
  bestScore: z.int(),
  gpa: z.number().nullable(),
  minutesReady: z.boolean(),
});
export const battleActor = z.object({
  characterId: id,
  name: z.string(),
  hp: z.int().nonnegative(),
  maxHp: z.int().positive(),
  attack: z.int(),
  defense: z.int(),
  cooldown: z.int().nonnegative(),
  guard: z.boolean(),
  shield: z.int().nonnegative(),
  skillId: id,
});
export const battleEvent = z.object({
  type: z.enum([
    "attack",
    "skill",
    "guard",
    "hit",
    "heal",
    "shield",
    "charge",
    "down",
    "victory",
    "defeat",
  ]),
  actor: z.string(),
  target: z.string(),
  amount: z.number(),
  round: z.int(),
});
export const battleSchema = z.object({
  battleId: id,
  difficulty: z.enum(["tutorial", "standard"]),
  status: z.enum(["active", "won", "lost"]),
  round: z.int().positive(),
  turn: z.int().nonnegative(),
  targetCursor: z.int().nonnegative(),
  actors: z.array(battleActor).length(3),
  dragon: z.object({
    hp: z.int().nonnegative(),
    maxHp: z.int().positive(),
    attack: z.int(),
    defense: z.int(),
  }),
  events: z.array(battleEvent),
  rewarded: z.boolean(),
});
export const drawSchema = z.object({
  characterId: id,
  name: z.string(),
  quality,
  duplicate: z.boolean(),
  fragments: z.int(),
  fragmentGain: z.int().nonnegative().optional(),
  index: z.int(),
});
export const drawResult = z.object({
  operationId,
  poolId: id.optional(),
  balance: z.int().nonnegative(),
  results: z.array(drawSchema),
  pity: z.object({ purple: z.int(), gold: z.int() }),
});
export const animationNames = [
  "idle",
  "walk",
  "attack",
  "skill",
  "hit",
  "guard",
  "down",
  "victory",
] as const;
const frame = z.object({
  x: z.int().nonnegative(),
  y: z.int().nonnegative(),
  width: z.int().positive(),
  height: z.int().positive(),
});
export const assetSchema = z.object({
  assetId: id,
  characterId: id.optional(),
  version: z.string().regex(/^\d+\.\d+\.\d+$/),
  type: z.enum(["sprite", "dragon", "poster", "tile", "audio"]),
  path: z
    .string()
    .min(1)
    .max(250)
    .refine(
      (p) =>
        !p.includes("..") &&
        !p.includes("\\") &&
        !p.startsWith("/") &&
        !p.includes(":") &&
        !p.includes("\0"),
      "relative path only",
    ),
  width: z.int().positive().max(4096).optional(),
  height: z.int().positive().max(4096).optional(),
  frames: z.array(frame).optional(),
  animations: z
    .record(
      z.string(),
      z.object({
        frames: z.array(z.int().nonnegative()).min(1),
        fps: z.number().positive().max(60),
        loop: z.boolean(),
      }),
    )
    .optional(),
  anchor: z
    .object({ x: z.number().nonnegative(), y: z.number().nonnegative() })
    .optional(),
  collision: z
    .object({
      x: z.number().nonnegative(),
      y: z.number().nonnegative(),
      width: z.number().positive(),
      height: z.number().positive(),
    })
    .optional(),
  author: z.string().min(1),
  license: z.string().min(1),
  temporary: z.boolean(),
  sha256: z
    .string()
    .regex(/^[a-f0-9]{64}$/)
    .optional(),
});
export const manifestSchema = z.object({
  schemaVersion: z.literal(1),
  version: z.string().regex(/^\d+\.\d+\.\d+$/),
  assets: z.array(assetSchema).min(1),
});
export type Manifest = z.infer<typeof manifestSchema>;
export type Asset = z.infer<typeof assetSchema>;
export type Save = z.infer<typeof saveSchema>;
export type Character = z.infer<typeof characterSchema>;
export type Question = z.infer<typeof questionSchema>;
export type Minutes = z.infer<typeof minutesSchema>;
export type Segment = z.infer<typeof segmentSchema>;
export type Job = z.infer<typeof jobSchema>;
export type Battle = z.infer<typeof battleSchema>;
export type BattleEvent = z.infer<typeof battleEvent>;
export type EventProgress = z.infer<typeof eventProgress>;
export type DrawResult = z.infer<typeof drawResult>;
const empty = z.object({});
const op = z.object({ operationId });
const credentials = z.object({
  username: z
    .string()
    .min(3)
    .max(32)
    .regex(/^[\p{L}\p{N}_-]+$/u),
  password: z.string().min(10).max(128),
});
const paramsId = (key: string) => z.object({ [key]: id });
export interface Endpoint {
  method: "GET" | "POST" | "PUT" | "DELETE";
  path: string;
  auth: boolean;
  body?: z.ZodType;
  params?: z.ZodType;
  response: z.ZodType;
  multipart?: boolean;
  admin?: boolean;
}
export const contentSchema = z
  .object({
    schemaVersion: z.literal(1),
    map: mapSchema,
    events: z.array(eventDefinitionSchema).min(3).max(200),
    characters: z
      .array(
        z.object({
          characterId: id,
          name: z.string().min(1),
          quality,
          hp: z.int().positive(),
          growth: z.object({
            hp: z.int().nonnegative(),
            attack: z.int().nonnegative(),
            defense: z.int().nonnegative(),
          }),
          attack: z.int().positive(),
          defense: z.int().nonnegative(),
          skillId: id,
          spriteId: id,
          posterId: id,
        }),
      )
      .min(6),
    skills: z.array(
      z.object({
        skillId: id,
        cooldown: z.int().nonnegative(),
        effects: z
          .array(
            z.union([
              z.object({
                type: z.literal("damage"),
                multiplier: z.number().positive(),
              }),
              z.object({
                type: z.literal("shield"),
                amount: z.int().positive(),
              }),
              z.object({ type: z.literal("heal"), amount: z.int().positive() }),
            ]),
          )
          .min(1),
      }),
    ),
    courses: z
      .array(
        z.object({ courseId: id, name: z.string().min(1), buildingId: id }),
      )
      .min(3),
    places: z
      .array(
        z.object({
          placeId: id,
          mapId: id,
          name: z.string().min(1),
          x: z.number().min(0).max(2048),
          y: z.number().min(0).max(1536),
          width: z.number().positive(),
          height: z.number().positive(),
          entranceX: z.number().min(16).max(2032),
          entranceY: z.number().min(16).max(1520),
          kind: z.enum(["course", "gacha", "tunnel", "dialogue", "battle"]),
          courseId: id.optional(),
          eventId: id.optional(),
        }),
      )
      .min(7),
    rules: z.object({
      gacha: z.object({
        poolId: id,
        characterIds: z.array(id).min(1).max(200),
        duplicateFragments: z.int().min(1).max(100),
        price: z.int().positive(),
        probabilities: z
          .object({
            gold: z.number().min(0).max(1),
            purple: z.number().min(0).max(1),
            blue: z.number().min(0).max(1),
          })
          .refine(
            (p) => Math.abs(p.gold + p.purple + p.blue - 1) < 1e-9,
            "probabilities must sum to one",
          ),
        purplePity: z.int().min(2),
        goldPity: z.int().min(2),
      }),
      dragons: z.object({
        tutorial: z.object({
          hp: z.int().positive(),
          attack: z.int().positive(),
          defense: z.int().nonnegative(),
        }),
        standard: z.object({
          hp: z.int().positive(),
          attack: z.int().positive(),
          defense: z.int().nonnegative(),
        }),
      }),
      rewards: z.object({
        courseDailyLimit: z.int().min(0).max(3),
        dragonDailyLimit: z.int().min(0).max(1),
        courseStones: z.int().nonnegative(),
        courseXp: z.int().nonnegative(),
        dragonStones: z.int().nonnegative(),
        dragonXp: z.int().nonnegative(),
        onboardingStones: z.int().nonnegative(),
      }),
    }),
    audio: z.object({
      schoolSong: z.string().nullable(),
      status: z.string(),
      music: z.object({
        campus: z
          .union([
            id,
            z
              .string()
              .regex(/^res:\/\/assets\/audio\/[A-Za-z0-9_/-]+\.(wav|ogg|mp3)$/),
          ])
          .nullable(),
        battle: z
          .union([
            id,
            z
              .string()
              .regex(/^res:\/\/assets\/audio\/[A-Za-z0-9_/-]+\.(wav|ogg|mp3)$/),
          ])
          .nullable(),
        volume: z.number().min(0).max(1),
        temporary: z.boolean(),
      }),
    }),
    temporary: z.boolean(),
  })
  .superRefine((c, ctx) => {
    const unique = (items: string[], name: string) => {
      if (new Set(items).size !== items.length)
        ctx.addIssue({ code: "custom", message: "duplicate " + name });
    };
    unique(
      c.characters.map((v) => v.characterId),
      "characterId",
    );
    unique(
      c.skills.map((v) => v.skillId),
      "skillId",
    );
    unique(
      c.courses.map((v) => v.courseId),
      "courseId",
    );
    unique(
      c.places.map((v) => v.placeId),
      "placeId",
    );
    unique(c.rules.gacha.characterIds, "gacha characterId");
    for (const characterId of c.rules.gacha.characterIds)
      if (
        !c.characters.some((character) => character.characterId === characterId)
      )
        ctx.addIssue({
          code: "custom",
          message: "unknown pool character " + characterId,
        });
    for (const quality of ["blue", "purple", "gold"])
      if (
        !c.characters.some(
          (character) =>
            character.quality === quality &&
            c.rules.gacha.characterIds.includes(character.characterId),
        )
      )
        ctx.addIssue({
          code: "custom",
          message: "empty recruitment quality " + quality,
        });
    const starters = c.characters
      .filter((character) => character.quality === "blue")
      .slice(0, 3);
    if (
      starters.length !== 3 ||
      starters.some(
        (character) =>
          !c.rules.gacha.characterIds.includes(character.characterId),
      )
    )
      ctx.addIssue({
        code: "custom",
        message: "three blue starters must remain recruitable",
      });
    for (const character of c.characters)
      if (!c.skills.some((s) => s.skillId === character.skillId))
        ctx.addIssue({
          code: "custom",
          message: "unknown skill " + character.skillId,
        });
    unique(
      c.events.map((e) => e.eventId),
      "eventId",
    );
    unique(
      c.events.map((e) => e.completionFlag),
      "completionFlag",
    );
    for (const [eventId, kind] of [
      ["tunnel", "audio"],
      ["youth", "dialogue"],
      ["pendulum", "experiment"],
    ])
      if (!c.events.some((e) => e.eventId === eventId && e.kind === kind))
        ctx.addIssue({
          code: "custom",
          message: "missing required event " + eventId,
        });
    const regions = c.map.layers.find((l) => l.kind === "events");
    if (regions?.kind === "events") {
      unique(
        regions.regions.map((r) => r.placeId),
        "event region placeId",
      );
      for (const r of regions.regions)
        if (!c.places.some((p) => p.placeId === r.placeId))
          ctx.addIssue({
            code: "custom",
            message: "unknown region place " + r.placeId,
          });
    }
    for (const place of c.places) {
      if (place.mapId !== c.map.mapId)
        ctx.addIssue({ code: "custom", message: "unknown map " + place.mapId });
      if (place.x + place.width > 2048 || place.y + place.height > 1536)
        ctx.addIssue({
          code: "custom",
          message: "building outside map " + place.placeId,
        });
      if (
        place.courseId &&
        !c.courses.some((v) => v.courseId === place.courseId)
      )
        ctx.addIssue({
          code: "custom",
          message: "unknown course " + place.courseId,
        });
      if (
        place.eventId &&
        !c.events.some(
          (e) =>
            e.eventId === place.eventId && e.trigger.placeId === place.placeId,
        )
      )
        ctx.addIssue({
          code: "custom",
          message: "unknown or mismatched event " + place.eventId,
        });
      if (["dialogue", "tunnel"].includes(place.kind) && !place.eventId)
        ctx.addIssue({
          code: "custom",
          message: "place requires an event " + place.placeId,
        });
      if (
        place.kind === "course" &&
        (!place.courseId ||
          !c.courses.some(
            (course) =>
              course.courseId === place.courseId &&
              course.buildingId === place.placeId,
          ))
      )
        ctx.addIssue({
          code: "custom",
          message: "course place requires matching course " + place.placeId,
        });
      if (place.kind !== "course" && place.courseId)
        ctx.addIssue({
          code: "custom",
          message: "course reference on non-course place " + place.placeId,
        });
      if (place.eventId) {
        const kind = c.events.find(
          (event) => event.eventId === place.eventId,
        )?.kind;
        const supported = {
          course: "experiment",
          tunnel: "audio",
          dialogue: "dialogue",
        }[place.kind as "course" | "tunnel" | "dialogue"];
        if (!supported || kind !== supported)
          ctx.addIssue({
            code: "custom",
            message: "unsupported event entry kind " + place.placeId,
          });
      }
      if (
        !isWorldPositionWalkable(c.map, c.places, {
          x: place.entranceX,
          y: place.entranceY,
        })
      )
        ctx.addIssue({
          code: "custom",
          message: "entrance inside collision " + place.placeId,
        });
      if (
        regions?.kind === "events" &&
        !regions.regions.some(
          (r) =>
            r.placeId === place.placeId &&
            place.entranceX >= r.x &&
            place.entranceX <= r.x + r.width &&
            place.entranceY >= r.y &&
            place.entranceY <= r.y + r.height,
        )
      )
        ctx.addIssue({
          code: "custom",
          message: "missing entrance region " + place.placeId,
        });
    }
    for (const course of c.courses) {
      const building = c.places.find(
        (place) => place.placeId === course.buildingId,
      );
      if (
        !building ||
        building.kind !== "course" ||
        building.courseId !== course.courseId
      )
        ctx.addIssue({
          code: "custom",
          message: "course building mismatch " + course.courseId,
        });
    }
    for (const e of c.events) {
      const place = c.places.find((p) => p.placeId === e.trigger.placeId);
      if (!place || place.eventId !== e.eventId)
        ctx.addIssue({
          code: "custom",
          message: "unreachable event trigger " + e.eventId,
        });
      if (
        regions?.kind === "events" &&
        e.trigger.radius > regions.interactionRadius
      )
        ctx.addIssue({
          code: "custom",
          message: "event radius exceeds interaction range " + e.eventId,
        });
    }
    if (!isWorldPositionWalkable(c.map, c.places, c.map.spawn))
      ctx.addIssue({ code: "custom", message: "spawn inside collision" });
    const cells = new Set<string>(),
      queue: [number, number][] = [
        [Math.floor(c.map.spawn.x / 32), Math.floor(c.map.spawn.y / 32)],
      ];
    for (let i = 0; i < queue.length; i++) {
      const [x, y] = queue[i]!;
      const key = x + "," + y;
      if (
        cells.has(key) ||
        x < 0 ||
        y < 0 ||
        x >= 64 ||
        y >= 48 ||
        !isWorldPositionWalkable(c.map, c.places, {
          x: x * 32 + 16,
          y: y * 32 + 16,
        })
      )
        continue;
      cells.add(key);
      queue.push([x + 1, y], [x - 1, y], [x, y + 1], [x, y - 1]);
    }
    for (const p of c.places)
      if (
        !cells.has(
          Math.floor(p.entranceX / 32) + "," + Math.floor(p.entranceY / 32),
        )
      )
        ctx.addIssue({
          code: "custom",
          message: "unreachable entrance " + p.placeId,
        });
  });
export type GameContent = z.infer<typeof contentSchema>;

export const endpoints = {
  content: {
    method: "GET",
    path: "/v1/content",
    auth: false,
    response: contentSchema,
  },
  health: {
    method: "GET",
    path: "/healthz",
    auth: false,
    response: z.object({
      version: z.string(),
      schemaVersion: z.int(),
      migrationVersion: z.int(),
      queue: z.int(),
      providers: z.object({ asr: z.boolean(), llm: z.boolean() }),
      database: z.string(),
    }),
  },
  register: {
    method: "POST",
    path: "/v1/auth/register",
    auth: false,
    body: credentials,
    response: z.object({
      accessToken: z.string(),
      expiresAt: z.int(),
      userId: z.string(),
    }),
  },
  login: {
    method: "POST",
    path: "/v1/auth/login",
    auth: false,
    body: credentials,
    response: z.object({
      accessToken: z.string(),
      expiresAt: z.int(),
      userId: z.string(),
    }),
  },
  logout: {
    method: "POST",
    path: "/v1/auth/logout",
    auth: true,
    body: empty,
    response: z.object({ ok: z.boolean() }),
  },
  save: { method: "GET", path: "/v1/save", auth: true, response: saveSchema },
  position: {
    method: "PUT",
    path: "/v1/save/position",
    auth: true,
    body: z.object({
      x: z.number().min(0).max(2048),
      y: z.number().min(0).max(1536),
    }),
    response: z.object({ ok: z.boolean() }),
  },
  team: {
    method: "PUT",
    path: "/v1/save/team",
    auth: true,
    body: z.object({ team: z.array(id).length(3) }),
    response: saveSchema,
  },
  star: {
    method: "POST",
    path: "/v1/save/star",
    auth: true,
    body: op.extend({ characterId: id }),
    response: saveSchema,
  },
  operation: {
    method: "GET",
    path: "/v1/operations/:operationId",
    auth: true,
    params: z.object({ operationId }),
    response: z.object({ operationId, kind: z.string(), result: z.json() }),
  },
  courses: {
    method: "GET",
    path: "/v1/study/courses",
    auth: true,
    response: z.object({ date: z.string(), courses: z.array(courseSchema) }),
  },
  paper: {
    method: "GET",
    path: "/v1/study/:courseId/paper",
    auth: true,
    params: paramsId("courseId"),
    response: z.object({
      paperId: id,
      date: z.string(),
      courseId: id,
      questions: z.array(publicQuestionSchema).length(5),
    }),
  },
  answer: {
    method: "POST",
    path: "/v1/study/:courseId/answer",
    auth: true,
    params: paramsId("courseId"),
    body: op.extend({
      paperId: id,
      answers: z.array(z.int().min(0).max(5)).length(5),
    }),
    response: z.object({
      score: z.int(),
      gpa: z.number().nullable(),
      rewarded: z.boolean(),
      onboardingRewarded: z.boolean(),
      balance: z.int(),
      questions: z.array(questionSchema).length(5),
    }),
  },
  mistakes: {
    method: "GET",
    path: "/v1/study/:courseId/mistakes",
    auth: true,
    params: paramsId("courseId"),
    response: z.object({ questions: z.array(questionSchema) }),
  },
  aiText: {
    method: "POST",
    path: "/v1/ai/text",
    auth: true,
    body: op.extend({
      courseId: id,
      transcriptText: z.string().min(20).max(100000),
    }),
    response: jobSchema,
  },
  aiSample: {
    method: "POST",
    path: "/v1/ai/sample",
    auth: true,
    body: op.extend({ courseId: id }),
    response: jobSchema,
  },
  aiUpload: {
    method: "POST",
    path: "/v1/ai/upload",
    auth: true,
    multipart: true,
    response: jobSchema,
  },
  aiJobs: {
    method: "GET",
    path: "/v1/ai/jobs",
    auth: true,
    response: z.object({ jobs: z.array(jobSchema) }),
  },
  aiJob: {
    method: "GET",
    path: "/v1/ai/jobs/:jobId",
    auth: true,
    params: paramsId("jobId"),
    response: jobSchema,
  },
  aiConfirm: {
    method: "POST",
    path: "/v1/ai/jobs/:jobId/confirm",
    auth: true,
    params: paramsId("jobId"),
    body: op.extend({ segments: z.array(segmentSchema).min(1).max(2000) }),
    response: jobSchema,
  },
  aiRetry: {
    method: "POST",
    path: "/v1/ai/jobs/:jobId/retry",
    auth: true,
    params: paramsId("jobId"),
    body: op,
    response: jobSchema,
  },
  aiCancel: {
    method: "POST",
    path: "/v1/ai/jobs/:jobId/cancel",
    auth: true,
    params: paramsId("jobId"),
    body: empty,
    response: jobSchema,
  },
  aiDelete: {
    method: "DELETE",
    path: "/v1/ai/jobs/:jobId",
    auth: true,
    params: paramsId("jobId"),
    response: z.object({ ok: z.boolean() }),
  },
  aiMinutes: {
    method: "PUT",
    path: "/v1/ai/jobs/:jobId/minutes",
    auth: true,
    params: paramsId("jobId"),
    body: z.object({ minutes: minutesSchema }),
    response: jobSchema,
  },
  aiReport: {
    method: "POST",
    path: "/v1/ai/jobs/:jobId/report",
    auth: true,
    params: paramsId("jobId"),
    body: z.object({ questionId: id, reason: z.string().min(1).max(2000) }),
    response: z.object({ ok: z.boolean() }),
  },
  battleStart: {
    method: "POST",
    path: "/v1/battle",
    auth: true,
    body: op.extend({ difficulty: z.enum(["tutorial", "standard"]) }),
    response: battleSchema,
  },
  battleGet: {
    method: "GET",
    path: "/v1/battle/:battleId",
    auth: true,
    params: paramsId("battleId"),
    response: battleSchema,
  },
  battleAction: {
    method: "POST",
    path: "/v1/battle/:battleId/action",
    auth: true,
    params: paramsId("battleId"),
    body: op.extend({ action: z.enum(["attack", "skill", "guard", "auto"]) }),
    response: battleSchema,
  },
  gacha: {
    method: "POST",
    path: "/v1/gacha",
    auth: true,
    body: op.extend({ count: z.union([z.literal(1), z.literal(10)]) }),
    response: drawResult,
  },
  gachaHistory: {
    method: "GET",
    path: "/v1/gacha/history",
    auth: true,
    response: z.object({ history: z.array(drawResult).max(100) }),
  },
  eventGet: {
    method: "GET",
    path: "/v1/events/:eventId",
    auth: true,
    params: paramsId("eventId"),
    response: eventProgress,
  },
  eventAdvance: {
    method: "POST",
    path: "/v1/events/:eventId",
    auth: true,
    params: paramsId("eventId"),
    body: op.extend({
      action: z.enum([
        "start",
        "next",
        "complete",
        "record",
        "answer",
        "pause",
      ]),
      length: z.number().optional(),
      modelTime: z.number().nonnegative().optional(),
      question: z.int().min(0).max(2).optional(),
      answer: z.int().nonnegative().optional(),
    }),
    response: eventProgress,
  },
  assets: {
    method: "GET",
    path: "/v1/assets",
    auth: false,
    response: manifestSchema,
  },
  assetFile: {
    method: "GET",
    path: "/v1/assets/file/:hash",
    auth: false,
    params: z.object({ hash: z.string().regex(/^[a-f0-9]{64}$/) }),
    response: z.string(),
  },
  assetPublish: {
    method: "POST",
    path: "/v1/admin/assets",
    auth: false,
    admin: true,
    body: z.object({
      manifest: manifestSchema,
      previewReceipt: z.string().min(1),
    }),
    response: z.object({ ok: z.boolean(), version: z.string() }),
  },
} satisfies Record<string, Endpoint>;
export type EndpointId = keyof typeof endpoints;
export function jsonSchema(schema: z.ZodType): Record<string, unknown> {
  const { $schema, ...rest } = z.toJSONSchema(schema, {
    unrepresentable: "any",
    io: "input",
  });
  return rest;
}
