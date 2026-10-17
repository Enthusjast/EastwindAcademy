import type { DB } from "./db/client.ts";
import type { Env } from "./env.ts";
import type { Clock } from "./providers/clock.ts";
import type { Rng } from "./providers/rng.ts";
import type { ASRProvider } from "./providers/asr.ts";
import type { LLMProvider } from "./providers/llm.ts";
export interface Context {
  db: DB;
  env: Env;
  clock: Clock;
  rng: Rng;
  asr: ASRProvider;
  llm: LLMProvider;
  content: Content;
}
export interface CharacterDefinition {
  growth?: { hp: number; attack: number; defense: number };
  characterId: string;
  name: string;
  quality: "blue" | "purple" | "gold";
  hp: number;
  attack: number;
  defense: number;
  skillId: string;
  spriteId: string;
  posterId: string;
}
export interface Skill {
  skillId: string;
  cooldown: number;
  effects: (
    | { type: "damage"; multiplier: number }
    | { type: "shield"; amount: number }
    | { type: "heal"; amount: number }
  )[];
}
export interface Course {
  courseId: string;
  name: string;
  buildingId: string;
}
export interface Place {
  placeId: string;
  name: string;
  x: number;
  y: number;
  width: number;
  height: number;
  entranceX: number;
  entranceY: number;
  kind: "course" | "gacha" | "tunnel" | "dialogue" | "battle";
  courseId?: string;
  eventId?: string;
}
export interface Content {
  rules: import("@eastwind/shared").GameContent["rules"];
  characters: CharacterDefinition[];
  skills: Skill[];
  courses: Course[];
  places: Place[];
}
