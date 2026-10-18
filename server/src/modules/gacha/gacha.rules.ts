import type { CharacterDefinition } from "../../context.ts";
import type { Rng } from "../../providers/rng.ts";
export interface Pity {
  purple: number;
  gold: number;
}
export const COST = 100;
export const BASE_PROBABILITIES = {
  gold: 0.02,
  purple: 0.18,
  blue: 0.8,
} as const;
export interface GachaConfig {
  poolId: string;
  characterIds: string[];
  duplicateFragments: number;
  price: number;
  probabilities: { gold: number; purple: number; blue: number };
  purplePity: number;
  goldPity: number;
}
export const DEFAULT_GACHA_CONFIG: GachaConfig = {
  poolId: "permanent",
  characterIds: [
    "notekeeper",
    "swordsman",
    "assistant",
    "researcher",
    "observer",
    "eastwind",
  ],
  duplicateFragments: 1,
  price: COST,
  probabilities: BASE_PROBABILITIES,
  purplePity: 10,
  goldPity: 50,
};
function roll(rng: Rng) {
  const value = rng.next();
  if (!Number.isFinite(value) || value < 0 || value >= 1)
    throw new Error("RNG must provide numbers in [0,1)");
  return value;
}
export function drawOne(
  pity: Pity,
  pool: CharacterDefinition[],
  rng: Rng,
  config: GachaConfig = DEFAULT_GACHA_CONFIG,
): { character: CharacterDefinition; pity: Pity } {
  const value = roll(rng);
  const quality =
    pity.gold >= config.goldPity - 1 || value < config.probabilities.gold
      ? "gold"
      : pity.purple >= config.purplePity - 1 ||
          value < config.probabilities.gold + config.probabilities.purple
        ? "purple"
        : "blue";
  const candidates = pool.filter(
    (c) => c.quality === quality && config.characterIds.includes(c.characterId),
  );
  if (!candidates.length) throw new Error(`Empty ${quality} recruitment pool`);
  const character = candidates[Math.floor(roll(rng) * candidates.length)]!;
  return {
    character,
    pity: {
      purple: quality === "blue" ? pity.purple + 1 : 0,
      gold: quality === "gold" ? 0 : pity.gold + 1,
    },
  };
}
